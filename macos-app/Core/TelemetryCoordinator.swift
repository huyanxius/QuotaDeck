import Foundation
import WidgetKit

@MainActor
public final class TelemetryCoordinator: ObservableObject {
    @Published public private(set) var telemetry: DesktopTelemetry
    @Published public private(set) var isRefreshing = false
    @Published public private(set) var isIndexingHistory = false

    private let agyCollector: AntigravityCollector
    private let codexCollector: CodexCollector
    private let claudeCollector: ClaudeCollector
    private var timer: Timer?
    private var hasCompletedFullHistory = false
    private var historyBackfillTask: Task<Void, Never>?

    public init(
        agyCollector: AntigravityCollector = AntigravityCollector(),
        codexCollector: CodexCollector = CodexCollector(),
        claudeCollector: ClaudeCollector = ClaudeCollector()
    ) {
        self.agyCollector = agyCollector
        self.codexCollector = codexCollector
        self.claudeCollector = claudeCollector
        let loaded = AppGroupStore.load() ?? .placeholder
        self.telemetry = loaded
        self.hasCompletedFullHistory = loaded.dailyHistory.count > 10
    }

    public func startPeriodicRefresh(intervalSeconds: TimeInterval = 60) {
        stopPeriodicRefresh()
        Task {
            await refresh()
            scheduleFullHistoryBackfillIfNeeded()
        }
        timer = Timer.scheduledTimer(withTimeInterval: intervalSeconds, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refresh()
            }
        }
    }

    public func stopPeriodicRefresh() {
        timer?.invalidate()
        timer = nil
        historyBackfillTask?.cancel()
        historyBackfillTask = nil
    }

    public func refresh(fullHistory: Bool = false) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let scanDays = (fullHistory || hasCompletedFullHistory) ? 365 : 7
        let next = await collectSnapshot(days: scanDays)
        self.telemetry = next
        if scanDays >= 365 {
            hasCompletedFullHistory = true
        }
        AppGroupStore.save(next)
        WidgetCenter.shared.reloadTimelines(ofKind: AppGroupStore.widgetKind)
    }

    public func scheduleFullHistoryBackfillIfNeeded() {
        guard !hasCompletedFullHistory, historyBackfillTask == nil else { return }
        isIndexingHistory = true
        historyBackfillTask = Task { [weak self] in
            guard let self else { return }
            let full = await self.collectSnapshot(days: 365)
            guard !Task.isCancelled else { return }
            self.telemetry = full
            self.hasCompletedFullHistory = true
            self.isIndexingHistory = false
            self.historyBackfillTask = nil
            AppGroupStore.save(full)
            WidgetCenter.shared.reloadTimelines(ofKind: AppGroupStore.widgetKind)
        }
    }

    private func collectSnapshot(days: Int) async -> DesktopTelemetry {
        let now = Date()
        let agy = self.agyCollector
        let codex = self.codexCollector
        let claude = self.claudeCollector

        async let agyTask = agy.collect(now: now, days: days)
        async let codexTask = Task.detached(priority: .utility) { codex.collectWithUsage(now: now, days: days) }.value
        async let claudeTask = Task.detached(priority: .utility) { claude.collectWithUsage(now: now, days: days) }.value

        let (agyResult, codexResult, claudeResult) = await (agyTask, codexTask, claudeTask)

        await Task.detached(priority: .utility) {
            HistoryFileCache.shared.flushIfNeeded()
        }.value

        let trend = DesktopTelemetry.buildDailyTrend(
            now: now,
            days: 7,
            agyByDay: agyResult.usage.byDay,
            codexByDay: codexResult.usage.byDay,
            claudeByDay: claudeResult.usage.byDay
        )

        let fullHistory = DesktopTelemetry.buildFullDailyHistory(
            now: now,
            agyByDay: agyResult.usage.byDay,
            codexByDay: codexResult.usage.byDay,
            claudeByDay: claudeResult.usage.byDay
        )

        let hourly = DesktopTelemetry.buildTodayHourly(
            agyByHour: agyResult.usage.todayByHour,
            codexByHour: codexResult.usage.todayByHour,
            claudeByHour: claudeResult.usage.todayByHour
        )

        let models = Self.mergeTopModels(
            agy: agyResult.usage.byModel,
            codex: codexResult.usage.byModel,
            claude: claudeResult.usage.byModel
        )

        // Preserve richer history if a fast 7-day refresh ran before full history finished
        let effectiveHistory = (days < 365 && telemetry.dailyHistory.count > fullHistory.count)
            ? Self.mergeDailyHistory(existing: telemetry.dailyHistory, recent: fullHistory)
            : fullHistory
        let effectiveModels = (days < 365 && telemetry.topModels.count > models.count)
            ? telemetry.topModels
            : models

        return DesktopTelemetry(
            version: 3,
            updatedAt: now,
            antigravity: agyResult.snapshot,
            codex: codexResult.snapshot,
            claude: claudeResult.snapshot,
            agyAccounts: agyResult.accounts,
            agyHealthyBackupCount: agyResult.healthyBackups,
            dailyTrend: trend,
            dailyHistory: effectiveHistory,
            todayHourly: hourly,
            topModels: effectiveModels
        )
    }

    private static func mergeDailyHistory(existing: [DailyTrendPoint], recent: [DailyTrendPoint]) -> [DailyTrendPoint] {
        var map = Dictionary(uniqueKeysWithValues: existing.map { ($0.dayKey, $0) })
        for pt in recent {
            map[pt.dayKey] = pt
        }
        return map.values.sorted { $0.dayKey < $1.dayKey }
    }

    private static func mergeTopModels(
        agy: [String: DailyUsageStats],
        codex: [String: DailyUsageStats],
        claude: [String: DailyUsageStats]
    ) -> [ModelUsageSummary] {
        var all: [ModelUsageSummary] = []
        for (m, st) in agy where st.totalTokens > 0 || st.estimatedApiCostUsd > 0 {
            all.append(ModelUsageSummary(provider: .antigravity, model: m, totalTokens: st.totalTokens, estimatedApiCostUsd: st.estimatedApiCostUsd, requestCount: st.requestCount))
        }
        for (m, st) in codex where st.totalTokens > 0 || st.estimatedApiCostUsd > 0 {
            all.append(ModelUsageSummary(provider: .codex, model: m, totalTokens: st.totalTokens, estimatedApiCostUsd: st.estimatedApiCostUsd, requestCount: st.requestCount))
        }
        for (m, st) in claude where st.totalTokens > 0 || st.estimatedApiCostUsd > 0 {
            all.append(ModelUsageSummary(provider: .claude, model: m, totalTokens: st.totalTokens, estimatedApiCostUsd: st.estimatedApiCostUsd, requestCount: st.requestCount))
        }
        return all.sorted {
            if abs($0.estimatedApiCostUsd - $1.estimatedApiCostUsd) > 0.01 {
                return $0.estimatedApiCostUsd > $1.estimatedApiCostUsd
            }
            return $0.totalTokens > $1.totalTokens
        }.prefix(16).map { $0 }
    }
}
