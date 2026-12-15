import Foundation
import Darwin

public final class CodexCollector: @unchecked Sendable {
    private static let rateLimitTailBytes: UInt64 = 512 * 1024

    private struct FileCacheKey: Equatable {
        let mtime: TimeInterval
        let size: Int64
    }

    private struct CachedDailySession {
        let key: FileCacheKey
        let cutoffStart: TimeInterval
        let byDay: [String: DailyUsageStats]
    }

    public struct CodexRateLimitsSnapshot: Sendable {
        public let capturedAt: Date
        public let planType: String
        public let windows: [QuotaWindow]
    }

    private let codexHomeURL: URL
    private let lock = NSLock()
    private var dailyCache: [String: CachedDailySession] = [:]

    public init(codexHomeURL: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex", isDirectory: true)) {
        self.codexHomeURL = codexHomeURL
    }

    public func collect(now: Date = Date()) -> ProviderSnapshot {
        collectWithDaily(now: now).snapshot
    }

    public func collectWithDaily(now: Date = Date()) -> (snapshot: ProviderSnapshot, dailyByKey: [String: DailyUsageStats]) {
        let sessionsRoot = codexHomeURL.appendingPathComponent("sessions", isDirectory: true)
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        let weekStart = cal.date(byAdding: .day, value: -6, to: todayStart) ?? todayStart
        let cutoffStart = weekStart.timeIntervalSince1970
        let todayKey = Self.dayKey(for: now)

        let recentFiles = enumerateSessionFiles(under: sessionsRoot, minMtime: cutoffStart)

        // 1. Read latest rate_limits by inspecting only the last 512KB tail of newest files (handles multi-GB logs in <2ms).
        var newestLimits: CodexRateLimitsSnapshot?
        for item in recentFiles.prefix(12) {
            if let rl = Self.readLatestRateLimitsFromTail(url: item.url, maxTailBytes: Self.rateLimitTailBytes) {
                newestLimits = rl
                break
            }
        }

        // 2. Stream recent 7-day files line-by-line with file-level caching (skip multi-hundred-MB stale archives from prior days).
        var mergedByDay: [String: DailyUsageStats] = [:]
        let todayStartSec = todayStart.timeIntervalSince1970

        for item in recentFiles {
            if item.mtime < todayStartSec && item.size > 200 * 1024 * 1024 {
                continue
            }
            let key = FileCacheKey(mtime: item.mtime, size: item.size)
            let byDay: [String: DailyUsageStats]
            if let hit = lock.withLock({ dailyCache[item.url.path] }), hit.key == key, hit.cutoffStart == cutoffStart {
                byDay = hit.byDay
            } else {
                byDay = Self.parseSessionFileByDay(
                    url: item.url,
                    cutoffStart: cutoffStart,
                    fallbackDayKey: Self.dayKey(for: Date(timeIntervalSince1970: item.mtime))
                )
                lock.withLock {
                    dailyCache[item.url.path] = CachedDailySession(key: key, cutoffStart: cutoffStart, byDay: byDay)
                }
            }
            for (dk, st) in byDay {
                mergedByDay[dk] = (mergedByDay[dk] ?? .empty).adding(st)
            }
        }

        let todayStats = mergedByDay[todayKey] ?? .empty

        if let limits = newestLimits {
            let projectedWindows = limits.windows.map { w -> QuotaWindow in
                let reset = w.isProjectedReset(at: now)
                return QuotaWindow(
                    id: w.id,
                    label: w.label,
                    remainingPercent: reset ? 100 : w.remainingPercent,
                    resetsAt: w.resetsAt,
                    estimatedReset: reset
                )
            }
            let orderedWindows = projectedWindows.sorted { a, b in
                if a.isWeeklyWindow != b.isWeeklyWindow { return a.isWeeklyWindow }
                return a.id < b.id
            }
            return (
                ProviderSnapshot(
                    kind: .codex,
                    connected: true,
                    accountLabel: "Codex",
                    tierLabel: formatPlan(limits.planType),
                    sourceLabel: "会话",
                    updatedAt: limits.capturedAt,
                    windows: orderedWindows,
                    todayUsage: todayStats,
                    note: ""
                ),
                mergedByDay
            )
        }

        return (
            ProviderSnapshot(
                kind: .codex,
                connected: false,
                accountLabel: "Codex",
                tierLabel: "",
                sourceLabel: "待采集",
                updatedAt: nil,
                windows: [],
                todayUsage: todayStats,
                note: "运行一次 Codex 对话后自动同步额度窗口"
            ),
            mergedByDay
        )
    }

    private static func dayKey(for date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public static func parseSessionFileByDay(
        url: URL,
        cutoffStart: TimeInterval,
        fallbackDayKey: String
    ) -> [String: DailyUsageStats] {
        guard let fp = fopen(url.path, "r") else { return [:] }
        defer { fclose(fp) }

        var currentModel = "gpt-5.4"
        var hasModernRecords = false
        var seenResponseIds = Set<String>()
        var modByDay: [String: DailyUsageStats] = [:]
        var legByDay: [String: DailyUsageStats] = [:]

        var prevTotalIn: Int64 = 0
        var prevTotalCached: Int64 = 0
        var prevTotalOut: Int64 = 0
        var prevTotalReasoning: Int64 = 0

        let iso1 = ISO8601DateFormatter()
        iso1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso2 = ISO8601DateFormatter()
        iso2.formatOptions = [.withInternetDateTime]

        var linePtr: UnsafeMutablePointer<CChar>?
        var cap: Int = 0
        defer { free(linePtr) }

        while true {
            let readLen = getline(&linePtr, &cap, fp)
            if readLen <= 0 { break }
            guard let ptr = linePtr else { break }

            let isRelevant =
                strstr(ptr, "\"token_usage_record\"") != nil ||
                strstr(ptr, "\"token_count\"") != nil ||
                strstr(ptr, "\"turn_context\"") != nil
            if !isRelevant { continue }

            let data = Data(bytesNoCopy: ptr, count: readLen, deallocator: .none)
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let type = obj["type"] as? String else { continue }

            let tsStr = obj["timestamp"] as? String
            let tsDate = tsStr.flatMap { iso1.date(from: $0) ?? iso2.date(from: $0) }
            let inRange = tsDate.map { $0.timeIntervalSince1970 >= cutoffStart } ?? true
            let dk = tsDate.map { dayKey(for: $0) } ?? fallbackDayKey

            if type == "turn_context", let payload = obj["payload"] as? [String: Any],
               let m = payload["model"] as? String, !m.isEmpty {
                currentModel = m
                continue
            }

            if type == "token_usage_record" {
                let payload = (obj["payload"] as? [String: Any]) ?? obj
                guard let usage = payload["usage"] as? [String: Any] else { continue }
                if let rid = payload["response_id"] as? String, !rid.isEmpty {
                    if seenResponseIds.contains(rid) { continue }
                    seenResponseIds.insert(rid)
                }
                hasModernRecords = true
                if !inRange { continue }

                let model = (payload["model"] as? String) ?? currentModel
                let rawIn = int64(usage["input_tokens"])
                let cached = min(rawIn, int64(usage["cached_input_tokens"]))
                let cacheWrite = int64(usage["cache_write_input_tokens"])
                let netIn = max(0, rawIn - cached)
                let rawOut = int64(usage["output_tokens"])
                let reasoning = min(rawOut, int64(usage["reasoning_output_tokens"]))
                let cost = PricingEngine.estimateCostUsd(
                    model: model,
                    netInput: netIn,
                    cachedRead: cached,
                    cacheWrite5m: cacheWrite,
                    cacheWrite1h: 0,
                    totalOutput: rawOut
                )
                let inc = DailyUsageStats(
                    inputTokens: netIn,
                    cachedReadTokens: cached,
                    cacheWrite5mTokens: cacheWrite,
                    outputTokens: rawOut,
                    reasoningTokens: reasoning,
                    estimatedApiCostUsd: cost,
                    requestCount: 1
                )
                modByDay[dk] = (modByDay[dk] ?? .empty).adding(inc)
                continue
            }

            if !hasModernRecords && type == "event_msg",
               let payload = obj["payload"] as? [String: Any],
               (payload["type"] as? String) == "token_count",
               let info = payload["info"] as? [String: Any],
               let total = info["total_token_usage"] as? [String: Any] {
                let tIn = int64(total["input_tokens"])
                let tCached = min(tIn, int64(total["cached_input_tokens"]))
                let tOut = int64(total["output_tokens"])
                let tReason = min(tOut, int64(total["reasoning_output_tokens"]))

                let dInRaw = max(0, tIn - prevTotalIn)
                let dCached = min(dInRaw, max(0, tCached - prevTotalCached))
                let dNetIn = max(0, dInRaw - dCached)
                let dOut = max(0, tOut - prevTotalOut)
                let dReason = min(dOut, max(0, tReason - prevTotalReasoning))

                prevTotalIn = max(prevTotalIn, tIn)
                prevTotalCached = max(prevTotalCached, tCached)
                prevTotalOut = max(prevTotalOut, tOut)
                prevTotalReasoning = max(prevTotalReasoning, tReason)

                if inRange && (dInRaw > 0 || dOut > 0) {
                    let cost = PricingEngine.estimateCostUsd(
                        model: currentModel,
                        netInput: dNetIn,
                        cachedRead: dCached,
                        cacheWrite5m: 0,
                        cacheWrite1h: 0,
                        totalOutput: dOut
                    )
                    let inc = DailyUsageStats(
                        inputTokens: dNetIn,
                        cachedReadTokens: dCached,
                        outputTokens: dOut,
                        reasoningTokens: dReason,
                        estimatedApiCostUsd: cost,
                        requestCount: 1
                    )
                    legByDay[dk] = (legByDay[dk] ?? .empty).adding(inc)
                }
            }
        }

        return hasModernRecords ? modByDay : legByDay
    }

    public static func readLatestRateLimitsFromTail(url: URL, maxTailBytes: UInt64 = 512 * 1024) -> CodexRateLimitsSnapshot? {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? fh.close() }
        let fileSize = (try? fh.seekToEnd()) ?? 0
        guard fileSize > 0 else { return nil }

        let offset = fileSize > maxTailBytes ? fileSize - maxTailBytes : 0
        try? fh.seek(toOffset: offset)
        guard let data = try? fh.readToEnd(), let chunk = String(data: data, encoding: .utf8) else {
            return nil
        }

        let iso1 = ISO8601DateFormatter()
        iso1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso2 = ISO8601DateFormatter()
        iso2.formatOptions = [.withInternetDateTime]

        let lines = chunk.split(whereSeparator: \.isNewline)
        for line in lines.reversed() {
            guard line.contains("\"rate_limits\""),
                  let lineData = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                  (obj["type"] as? String) == "event_msg",
                  let payload = obj["payload"] as? [String: Any],
                  (payload["type"] as? String) == "token_count",
                  let rl = payload["rate_limits"] as? [String: Any] else { continue }

            let windows = parseRateLimitWindows(rl)
            guard !windows.isEmpty else { continue }
            let tsStr = obj["timestamp"] as? String
            let tsDate = tsStr.flatMap { iso1.date(from: $0) ?? iso2.date(from: $0) } ?? Date()
            return CodexRateLimitsSnapshot(
                capturedAt: tsDate,
                planType: (rl["plan_type"] as? String) ?? "",
                windows: windows
            )
        }
        return nil
    }

    public static func parseSessionFile(
        url: URL,
        dayStart: TimeInterval,
        collectDaily: Bool
    ) -> (stats: DailyUsageStats, rateLimits: CodexRateLimitsSnapshot?) {
        guard let fp = fopen(url.path, "r") else { return (.empty, nil) }
        defer { fclose(fp) }

        var latestRateLimits: CodexRateLimitsSnapshot?
        var currentModel = "gpt-5.4"
        var hasModernRecords = false
        var seenResponseIds = Set<String>()

        var modIn: Int64 = 0
        var modCached: Int64 = 0
        var modCacheWrite: Int64 = 0
        var modOut: Int64 = 0
        var modReasoning: Int64 = 0
        var modCost = 0.0
        var modReqs = 0

        var legIn: Int64 = 0
        var legCached: Int64 = 0
        var legOut: Int64 = 0
        var legReasoning: Int64 = 0
        var legCost = 0.0
        var legReqs = 0
        var prevTotalIn: Int64 = 0
        var prevTotalCached: Int64 = 0
        var prevTotalOut: Int64 = 0
        var prevTotalReasoning: Int64 = 0

        let iso1 = ISO8601DateFormatter()
        iso1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso2 = ISO8601DateFormatter()
        iso2.formatOptions = [.withInternetDateTime]

        var linePtr: UnsafeMutablePointer<CChar>?
        var cap: Int = 0
        defer { free(linePtr) }

        while true {
            let readLen = getline(&linePtr, &cap, fp)
            if readLen <= 0 { break }
            guard let ptr = linePtr else { break }

            // Fast byte-level prefilter skips huge tool-output / base64 lines without allocating Swift Strings or parsing JSON.
            let isRelevant =
                strstr(ptr, "\"token_usage_record\"") != nil ||
                strstr(ptr, "\"token_count\"") != nil ||
                strstr(ptr, "\"turn_context\"") != nil
            if !isRelevant { continue }

            let data = Data(bytesNoCopy: ptr, count: readLen, deallocator: .none)
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let type = obj["type"] as? String else { continue }

            let tsStr = obj["timestamp"] as? String
            let tsDate = tsStr.flatMap { iso1.date(from: $0) ?? iso2.date(from: $0) }
            let inToday = tsDate.map { $0.timeIntervalSince1970 >= dayStart } ?? true

            if type == "turn_context", let payload = obj["payload"] as? [String: Any],
               let m = payload["model"] as? String, !m.isEmpty {
                currentModel = m
                continue
            }

            if collectDaily && type == "token_usage_record" {
                let payload = (obj["payload"] as? [String: Any]) ?? obj
                guard let usage = payload["usage"] as? [String: Any] else { continue }
                if let rid = payload["response_id"] as? String, !rid.isEmpty {
                    if seenResponseIds.contains(rid) { continue }
                    seenResponseIds.insert(rid)
                }
                hasModernRecords = true
                if !inToday { continue }

                let model = (payload["model"] as? String) ?? currentModel
                let rawIn = int64(usage["input_tokens"])
                let cached = min(rawIn, int64(usage["cached_input_tokens"]))
                let cacheWrite = int64(usage["cache_write_input_tokens"])
                let netIn = max(0, rawIn - cached)
                let rawOut = int64(usage["output_tokens"])
                let reasoning = min(rawOut, int64(usage["reasoning_output_tokens"]))

                modIn += netIn
                modCached += cached
                modCacheWrite += cacheWrite
                modOut += rawOut
                modReasoning += reasoning
                modCost += PricingEngine.estimateCostUsd(
                    model: model,
                    netInput: netIn,
                    cachedRead: cached,
                    cacheWrite5m: cacheWrite,
                    cacheWrite1h: 0,
                    totalOutput: rawOut
                )
                modReqs += 1
                continue
            }

            if type == "event_msg", let payload = obj["payload"] as? [String: Any],
               (payload["type"] as? String) == "token_count" {
                if let rl = payload["rate_limits"] as? [String: Any] {
                    let planType = (rl["plan_type"] as? String) ?? ""
                    let windows = parseRateLimitWindows(rl)
                    if !windows.isEmpty {
                        let stamp = tsDate ?? Date(timeIntervalSince1970: 0)
                        if latestRateLimits == nil || stamp >= latestRateLimits!.capturedAt {
                            latestRateLimits = CodexRateLimitsSnapshot(
                                capturedAt: stamp,
                                planType: planType,
                                windows: windows
                            )
                        }
                    }
                }

                if collectDaily && !hasModernRecords,
                   let info = payload["info"] as? [String: Any],
                   let total = info["total_token_usage"] as? [String: Any] {
                    let tIn = int64(total["input_tokens"])
                    let tCached = min(tIn, int64(total["cached_input_tokens"]))
                    let tOut = int64(total["output_tokens"])
                    let tReason = min(tOut, int64(total["reasoning_output_tokens"]))

                    let dInRaw = max(0, tIn - prevTotalIn)
                    let dCached = min(dInRaw, max(0, tCached - prevTotalCached))
                    let dNetIn = max(0, dInRaw - dCached)
                    let dOut = max(0, tOut - prevTotalOut)
                    let dReason = min(dOut, max(0, tReason - prevTotalReasoning))

                    prevTotalIn = max(prevTotalIn, tIn)
                    prevTotalCached = max(prevTotalCached, tCached)
                    prevTotalOut = max(prevTotalOut, tOut)
                    prevTotalReasoning = max(prevTotalReasoning, tReason)

                    if inToday && (dInRaw > 0 || dOut > 0) {
                        legIn += dNetIn
                        legCached += dCached
                        legOut += dOut
                        legReasoning += dReason
                        legCost += PricingEngine.estimateCostUsd(
                            model: currentModel,
                            netInput: dNetIn,
                            cachedRead: dCached,
                            cacheWrite5m: 0,
                            cacheWrite1h: 0,
                            totalOutput: dOut
                        )
                        legReqs += 1
                    }
                }
            }
        }

        let stats: DailyUsageStats
        if hasModernRecords {
            stats = DailyUsageStats(
                inputTokens: modIn,
                cachedReadTokens: modCached,
                cacheWrite5mTokens: modCacheWrite,
                outputTokens: modOut,
                reasoningTokens: modReasoning,
                estimatedApiCostUsd: modCost,
                requestCount: modReqs
            )
        } else {
            stats = DailyUsageStats(
                inputTokens: legIn,
                cachedReadTokens: legCached,
                outputTokens: legOut,
                reasoningTokens: legReasoning,
                estimatedApiCostUsd: legCost,
                requestCount: legReqs
            )
        }

        return (stats, latestRateLimits)
    }

    private struct SessionFileItem {
        let url: URL
        let mtime: TimeInterval
        let size: Int64
    }

    private func enumerateSessionFiles(under root: URL, minMtime: TimeInterval) -> [SessionFileItem] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var items: [SessionFileItem] = []
        for case let fileURL as URL in enumerator {
            guard fileURL.pathExtension == "jsonl",
                  fileURL.lastPathComponent.hasPrefix("rollout-") else { continue }
            guard let rv = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
                  let mtime = rv.contentModificationDate?.timeIntervalSince1970,
                  mtime >= minMtime else { continue }
            items.append(SessionFileItem(url: fileURL, mtime: mtime, size: Int64(rv.fileSize ?? 0)))
        }
        return items.sorted { $0.mtime > $1.mtime }
    }

    private static func parseRateLimitWindows(_ rl: [String: Any]) -> [QuotaWindow] {
        var out: [QuotaWindow] = []
        for (key, fallbackLabel) in [("primary", "主窗口"), ("secondary", "周窗口")] {
            guard let bucket = rl[key] as? [String: Any],
                  let usedPct = doubleVal(bucket["used_percent"]) else { continue }
            let mins = Int(int64(bucket["window_minutes"]))
            let label = formatWindowLabel(minutes: mins, fallback: fallbackLabel)
            let resetsAt = parseEpochDate(bucket["resets_at"])
            out.append(QuotaWindow(
                id: "codex-\(key)",
                label: label,
                remainingPercent: max(0, min(100, 100.0 - usedPct)),
                resetsAt: resetsAt
            ))
        }
        return out
    }

    private static func formatWindowLabel(minutes: Int, fallback: String) -> String {
        if minutes <= 0 { return fallback }
        if minutes == 10080 { return "7天" }
        if minutes == 300 { return "5h" }
        if minutes % 1440 == 0 { return "\(minutes / 1440)天" }
        if minutes % 60 == 0 { return "\(minutes / 60)h" }
        return "\(minutes)m"
    }

    private func formatPlan(_ plan: String) -> String {
        let p = plan.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if p.isEmpty { return "" }
        if p == "prolite" { return "Pro Lite" }
        if p == "plus" { return "Plus" }
        if p == "pro" { return "Pro" }
        if p == "team" { return "Team" }
        return plan
    }

    private static func int64(_ val: Any?) -> Int64 {
        if let n = val as? NSNumber { return n.int64Value }
        if let s = val as? String, let v = Int64(s) { return v }
        return 0
    }

    private static func doubleVal(_ val: Any?) -> Double? {
        if let n = val as? NSNumber { return n.doubleValue }
        if let s = val as? String { return Double(s) }
        return nil
    }

    private static func parseEpochDate(_ val: Any?) -> Date? {
        guard let num = doubleVal(val), num > 0 else { return nil }
        let sec = num > 10_000_000_000 ? num / 1000.0 : num
        return Date(timeIntervalSince1970: sec)
    }
}
