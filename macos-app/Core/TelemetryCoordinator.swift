import Foundation
import WidgetKit

@MainActor
public final class TelemetryCoordinator: ObservableObject {
    @Published public private(set) var telemetry: DesktopTelemetry
    @Published public private(set) var isRefreshing = false

    private let agyCollector: AntigravityCollector
    private let codexCollector: CodexCollector
    private let claudeCollector: ClaudeCollector
    private var timer: Timer?

    public init(
        agyCollector: AntigravityCollector = AntigravityCollector(),
        codexCollector: CodexCollector = CodexCollector(),
        claudeCollector: ClaudeCollector = ClaudeCollector()
    ) {
        self.agyCollector = agyCollector
        self.codexCollector = codexCollector
        self.claudeCollector = claudeCollector
        self.telemetry = AppGroupStore.load() ?? .placeholder
    }

    public func startPeriodicRefresh(intervalSeconds: TimeInterval = 60) {
        stopPeriodicRefresh()
        Task { await refresh() }
        timer = Timer.scheduledTimer(withTimeInterval: intervalSeconds, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refresh()
            }
        }
    }

    public func stopPeriodicRefresh() {
        timer?.invalidate()
        timer = nil
    }

    public func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let now = Date()
        let agy = self.agyCollector
        let codex = self.codexCollector
        let claude = self.claudeCollector

        async let agyTask = agy.collect(now: now)
        async let codexTask = Task.detached(priority: .utility) { codex.collectWithDaily(now: now) }.value
        async let claudeTask = Task.detached(priority: .utility) { claude.collectWithDaily(now: now) }.value

        let (agyResult, codexResult, claudeResult) = await (agyTask, codexTask, claudeTask)

        let trend = DesktopTelemetry.buildDailyTrend(
            now: now,
            days: 7,
            agyByDay: agyResult.dailyByKey,
            codexByDay: codexResult.dailyByKey,
            claudeByDay: claudeResult.dailyByKey
        )

        let next = DesktopTelemetry(
            version: 2,
            updatedAt: now,
            antigravity: agyResult.snapshot,
            codex: codexResult.snapshot,
            claude: claudeResult.snapshot,
            agyAccounts: agyResult.accounts,
            agyHealthyBackupCount: agyResult.healthyBackups,
            dailyTrend: trend
        )

        self.telemetry = next
        AppGroupStore.save(next)
        WidgetCenter.shared.reloadTimelines(ofKind: AppGroupStore.widgetKind)
    }
}
