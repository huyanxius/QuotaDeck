import Foundation

public enum ProviderKind: String, Codable, CaseIterable, Sendable {
    case antigravity
    case codex
    case claude

    public var displayName: String {
        switch self {
        case .antigravity: return "Antigravity"
        case .codex: return "Codex"
        case .claude: return "Claude Code"
        }
    }

    public var shortName: String {
        switch self {
        case .antigravity: return "AGY"
        case .codex: return "Codex"
        case .claude: return "Claude"
        }
    }
}

public struct QuotaWindow: Codable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let remainingPercent: Double
    public let resetsAt: Date?
    public let estimatedReset: Bool

    public init(
        id: String,
        label: String,
        remainingPercent: Double,
        resetsAt: Date?,
        estimatedReset: Bool = false
    ) {
        self.id = id
        self.label = label
        self.remainingPercent = min(100, max(0, remainingPercent))
        self.resetsAt = resetsAt
        self.estimatedReset = estimatedReset
    }

    public var isWeeklyWindow: Bool {
        let lowId = id.lowercased()
        let lowLabel = label.lowercased()
        return lowId.contains("week") || lowId.contains("7d") || lowLabel.contains("周") || lowLabel.contains("7天")
    }

    public var windowDurationSeconds: TimeInterval {
        if isWeeklyWindow { return 7 * 86_400 }
        let lowId = id.lowercased()
        let lowLabel = label.lowercased()
        if lowId.contains("5h") || lowLabel.contains("5h") { return 5 * 3600 }
        return 7 * 86_400
    }

    public func projectedRemainingPercent(at now: Date = Date()) -> Double {
        if let resetsAt, resetsAt <= now {
            return 100
        }
        return remainingPercent
    }

    public func isProjectedReset(at now: Date = Date()) -> Bool {
        if estimatedReset { return true }
        if let resetsAt, resetsAt <= now { return true }
        return false
    }

    public func elapsedFraction(at now: Date = Date()) -> Double? {
        if isProjectedReset(at: now) { return 1.0 }
        guard let resetsAt else { return nil }
        let remain = resetsAt.timeIntervalSince(now)
        if remain <= 0 { return 1.0 }
        let dur = windowDurationSeconds
        return min(1.0, max(0.0, 1.0 - remain / dur))
    }
}

public struct DailyUsageStats: Codable, Hashable, Sendable {
    public let inputTokens: Int64
    public let cachedReadTokens: Int64
    public let cacheWrite5mTokens: Int64
    public let cacheWrite1hTokens: Int64
    public let outputTokens: Int64
    public let reasoningTokens: Int64
    public let estimatedApiCostUsd: Double
    public let requestCount: Int

    public init(
        inputTokens: Int64 = 0,
        cachedReadTokens: Int64 = 0,
        cacheWrite5mTokens: Int64 = 0,
        cacheWrite1hTokens: Int64 = 0,
        outputTokens: Int64 = 0,
        reasoningTokens: Int64 = 0,
        estimatedApiCostUsd: Double = 0,
        requestCount: Int = 0
    ) {
        self.inputTokens = inputTokens
        self.cachedReadTokens = cachedReadTokens
        self.cacheWrite5mTokens = cacheWrite5mTokens
        self.cacheWrite1hTokens = cacheWrite1hTokens
        self.outputTokens = outputTokens
        self.reasoningTokens = reasoningTokens
        self.estimatedApiCostUsd = estimatedApiCostUsd
        self.requestCount = requestCount
    }

    public var totalTokens: Int64 {
        inputTokens + cachedReadTokens + cacheWrite5mTokens + cacheWrite1hTokens + outputTokens
    }

    public static let empty = DailyUsageStats()

    public func adding(_ other: DailyUsageStats) -> DailyUsageStats {
        DailyUsageStats(
            inputTokens: inputTokens + other.inputTokens,
            cachedReadTokens: cachedReadTokens + other.cachedReadTokens,
            cacheWrite5mTokens: cacheWrite5mTokens + other.cacheWrite5mTokens,
            cacheWrite1hTokens: cacheWrite1hTokens + other.cacheWrite1hTokens,
            outputTokens: outputTokens + other.outputTokens,
            reasoningTokens: reasoningTokens + other.reasoningTokens,
            estimatedApiCostUsd: estimatedApiCostUsd + other.estimatedApiCostUsd,
            requestCount: requestCount + other.requestCount
        )
    }
}

public struct DailyTrendPoint: Codable, Hashable, Identifiable, Sendable {
    public let dayKey: String // yyyy-MM-dd
    public let label: String  // M/d
    public let agyTokens: Int64
    public let codexTokens: Int64
    public let claudeTokens: Int64
    public let agyCostUsd: Double
    public let codexCostUsd: Double
    public let claudeCostUsd: Double

    public var id: String { dayKey }
    public var totalTokens: Int64 { agyTokens + codexTokens + claudeTokens }
    public var totalCostUsd: Double { agyCostUsd + codexCostUsd + claudeCostUsd }

    public init(
        dayKey: String,
        label: String,
        agyTokens: Int64 = 0,
        codexTokens: Int64 = 0,
        claudeTokens: Int64 = 0,
        agyCostUsd: Double = 0,
        codexCostUsd: Double = 0,
        claudeCostUsd: Double = 0
    ) {
        self.dayKey = dayKey
        self.label = label
        self.agyTokens = agyTokens
        self.codexTokens = codexTokens
        self.claudeTokens = claudeTokens
        self.agyCostUsd = agyCostUsd
        self.codexCostUsd = codexCostUsd
        self.claudeCostUsd = claudeCostUsd
    }
}

public struct WindowInsight: Hashable, Sendable {
    public let provider: ProviderKind
    public let window: QuotaWindow
    public let remainingPercent: Double
    public let paceAheadPercent: Double
    public let projectedDepletionSeconds: TimeInterval?

    public init(
        provider: ProviderKind,
        window: QuotaWindow,
        remainingPercent: Double,
        paceAheadPercent: Double,
        projectedDepletionSeconds: TimeInterval?
    ) {
        self.provider = provider
        self.window = window
        self.remainingPercent = remainingPercent
        self.paceAheadPercent = paceAheadPercent
        self.projectedDepletionSeconds = projectedDepletionSeconds
    }
}

public struct AgyAccountBrief: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let label: String
    public let maskedEmail: String
    public let tierName: String
    public let isActive: Bool
    public let source: String
    public let gemini5hPercent: Double?
    public let gemini5hResetAt: Date?
    public let gemini5hEstimatedReset: Bool
    public let geminiWeeklyPercent: Double?
    public let geminiWeeklyResetAt: Date?
    public let geminiWeeklyEstimatedReset: Bool
    public let thirdParty5hPercent: Double?
    public let thirdPartyWeeklyPercent: Double?
    public let thirdPartyWeeklyResetAt: Date?

    public init(
        id: String,
        label: String,
        maskedEmail: String,
        tierName: String,
        isActive: Bool,
        source: String,
        gemini5hPercent: Double?,
        gemini5hResetAt: Date?,
        gemini5hEstimatedReset: Bool,
        geminiWeeklyPercent: Double?,
        geminiWeeklyResetAt: Date?,
        geminiWeeklyEstimatedReset: Bool,
        thirdParty5hPercent: Double?,
        thirdPartyWeeklyPercent: Double?,
        thirdPartyWeeklyResetAt: Date?
    ) {
        self.id = id
        self.label = label
        self.maskedEmail = maskedEmail
        self.tierName = tierName
        self.isActive = isActive
        self.source = source
        self.gemini5hPercent = gemini5hPercent
        self.gemini5hResetAt = gemini5hResetAt
        self.gemini5hEstimatedReset = gemini5hEstimatedReset
        self.geminiWeeklyPercent = geminiWeeklyPercent
        self.geminiWeeklyResetAt = geminiWeeklyResetAt
        self.geminiWeeklyEstimatedReset = geminiWeeklyEstimatedReset
        self.thirdParty5hPercent = thirdParty5hPercent
        self.thirdPartyWeeklyPercent = thirdPartyWeeklyPercent
        self.thirdPartyWeeklyResetAt = thirdPartyWeeklyResetAt
    }
}

public struct ProviderSnapshot: Codable, Hashable, Sendable {
    public let kind: ProviderKind
    public let connected: Bool
    public let accountLabel: String
    public let tierLabel: String
    public let sourceLabel: String
    public let updatedAt: Date?
    public let windows: [QuotaWindow]
    public let todayUsage: DailyUsageStats
    public let note: String

    public init(
        kind: ProviderKind,
        connected: Bool,
        accountLabel: String,
        tierLabel: String,
        sourceLabel: String,
        updatedAt: Date?,
        windows: [QuotaWindow],
        todayUsage: DailyUsageStats = .empty,
        note: String = ""
    ) {
        self.kind = kind
        self.connected = connected
        self.accountLabel = accountLabel
        self.tierLabel = tierLabel
        self.sourceLabel = sourceLabel
        self.updatedAt = updatedAt
        self.windows = windows
        self.todayUsage = todayUsage
        self.note = note
    }

    public var primaryWindow: QuotaWindow? {
        windows.first(where: { $0.isWeeklyWindow }) ?? windows.first
    }

    public var secondaryWindow: QuotaWindow? {
        guard let primary = primaryWindow else { return nil }
        return windows.first(where: { $0.id != primary.id })
    }
}

public struct DesktopTelemetry: Codable, Hashable, Sendable {
    public let version: Int
    public let updatedAt: Date
    public let antigravity: ProviderSnapshot
    public let codex: ProviderSnapshot
    public let claude: ProviderSnapshot
    public let agyAccounts: [AgyAccountBrief]
    public let agyHealthyBackupCount: Int
    public let dailyTrend: [DailyTrendPoint]

    public init(
        version: Int = 2,
        updatedAt: Date = Date(),
        antigravity: ProviderSnapshot,
        codex: ProviderSnapshot,
        claude: ProviderSnapshot,
        agyAccounts: [AgyAccountBrief] = [],
        agyHealthyBackupCount: Int = 0,
        dailyTrend: [DailyTrendPoint] = []
    ) {
        self.version = version
        self.updatedAt = updatedAt
        self.antigravity = antigravity
        self.codex = codex
        self.claude = claude
        self.agyAccounts = agyAccounts
        self.agyHealthyBackupCount = agyHealthyBackupCount
        self.dailyTrend = dailyTrend
    }

    enum CodingKeys: String, CodingKey {
        case version, updatedAt, antigravity, codex, claude, agyAccounts, agyHealthyBackupCount, dailyTrend
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        antigravity = try c.decode(ProviderSnapshot.self, forKey: .antigravity)
        codex = try c.decode(ProviderSnapshot.self, forKey: .codex)
        claude = try c.decode(ProviderSnapshot.self, forKey: .claude)
        agyAccounts = try c.decodeIfPresent([AgyAccountBrief].self, forKey: .agyAccounts) ?? []
        agyHealthyBackupCount = try c.decodeIfPresent(Int.self, forKey: .agyHealthyBackupCount) ?? 0
        dailyTrend = try c.decodeIfPresent([DailyTrendPoint].self, forKey: .dailyTrend) ?? []
    }

    public var allProviders: [ProviderSnapshot] {
        [antigravity, codex, claude]
    }

    public func snapshot(for kind: ProviderKind) -> ProviderSnapshot {
        switch kind {
        case .antigravity: return antigravity
        case .codex: return codex
        case .claude: return claude
        }
    }

    public var totalTodayEstimatedUsd: Double {
        antigravity.todayUsage.estimatedApiCostUsd
            + codex.todayUsage.estimatedApiCostUsd
            + claude.todayUsage.estimatedApiCostUsd
    }

    public var totalTodayTokens: Int64 {
        antigravity.todayUsage.totalTokens
            + codex.todayUsage.totalTokens
            + claude.todayUsage.totalTokens
    }

    public func computeWindowInsights(at now: Date = Date()) -> [WindowInsight] {
        var insights: [WindowInsight] = []
        for snap in allProviders {
            for w in snap.windows {
                let rem = w.projectedRemainingPercent(at: now)
                let used = max(0, 100 - rem)
                var paceAhead = 0.0
                var depletionSec: TimeInterval?

                if let elapsed = w.elapsedFraction(at: now), elapsed > 0.02, !w.isProjectedReset(at: now) {
                    let expectedUsed = elapsed * 100.0
                    paceAhead = used - expectedUsed
                    if used >= 2.0, rem > 0 {
                        let elapsedSec = elapsed * w.windowDurationSeconds
                        let burnPerSec = used / max(60, elapsedSec)
                        if burnPerSec > 0 {
                            depletionSec = rem / burnPerSec
                        }
                    }
                }
                insights.append(WindowInsight(
                    provider: snap.kind,
                    window: w,
                    remainingPercent: rem,
                    paceAheadPercent: paceAhead,
                    projectedDepletionSeconds: depletionSec
                ))
            }
        }
        return insights
    }

    public func tightestWindow(at now: Date = Date()) -> WindowInsight? {
        computeWindowInsights(at: now).min { a, b in
            if abs(a.remainingPercent - b.remainingPercent) > 0.5 {
                return a.remainingPercent < b.remainingPercent
            }
            return a.window.isWeeklyWindow && !b.window.isWeeklyWindow
        }
    }

    public func fastestBurnWindow(at now: Date = Date()) -> WindowInsight? {
        computeWindowInsights(at: now)
            .filter { $0.paceAheadPercent > 2.0 && $0.remainingPercent < 98 }
            .max { $0.paceAheadPercent < $1.paceAheadPercent }
    }

    public static func buildDailyTrend(
        now: Date,
        days: Int,
        agyByDay: [String: DailyUsageStats],
        codexByDay: [String: DailyUsageStats],
        claudeByDay: [String: DailyUsageStats]
    ) -> [DailyTrendPoint] {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        var out: [DailyTrendPoint] = []
        for offset in stride(from: -(max(1, days) - 1), through: 0, by: 1) {
            guard let date = cal.date(byAdding: .day, value: offset, to: todayStart) else { continue }
            let comps = cal.dateComponents([.year, .month, .day], from: date)
            let key = String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
            let label = offset == 0 ? "今天" : "\(comps.month ?? 0)/\(comps.day ?? 0)"
            let a = agyByDay[key] ?? .empty
            let c = codexByDay[key] ?? .empty
            let cl = claudeByDay[key] ?? .empty
            out.append(DailyTrendPoint(
                dayKey: key,
                label: label,
                agyTokens: a.totalTokens,
                codexTokens: c.totalTokens,
                claudeTokens: cl.totalTokens,
                agyCostUsd: a.estimatedApiCostUsd,
                codexCostUsd: c.estimatedApiCostUsd,
                claudeCostUsd: cl.estimatedApiCostUsd
            ))
        }
        return out
    }

    public static let placeholder = DesktopTelemetry(
        updatedAt: Date(),
        antigravity: ProviderSnapshot(
            kind: .antigravity,
            connected: true,
            accountLabel: "Work Ultra",
            tierLabel: "Ultra",
            sourceLabel: "实时",
            updatedAt: Date(),
            windows: [
                QuotaWindow(id: "gemini-weekly", label: "周", remainingPercent: 96, resetsAt: Date().addingTimeInterval(5.8 * 86400)),
                QuotaWindow(id: "gemini-5h", label: "5h", remainingPercent: 98, resetsAt: Date().addingTimeInterval(3 * 3600)),
            ]
        ),
        codex: ProviderSnapshot(
            kind: .codex,
            connected: true,
            accountLabel: "Codex",
            tierLabel: "Pro",
            sourceLabel: "会话",
            updatedAt: Date(),
            windows: [
                QuotaWindow(id: "codex-weekly", label: "7天", remainingPercent: 78, resetsAt: Date().addingTimeInterval(3.2 * 86400)),
            ]
        ),
        claude: ProviderSnapshot(
            kind: .claude,
            connected: true,
            accountLabel: "Claude Code",
            tierLabel: "Max",
            sourceLabel: "实时",
            updatedAt: Date(),
            windows: [
                QuotaWindow(id: "claude-7d", label: "7天", remainingPercent: 65, resetsAt: Date().addingTimeInterval(4.1 * 86400)),
                QuotaWindow(id: "claude-5h", label: "5h", remainingPercent: 82, resetsAt: Date().addingTimeInterval(2 * 3600)),
            ]
        ),
        agyAccounts: [],
        agyHealthyBackupCount: 5,
        dailyTrend: []
    )
}
