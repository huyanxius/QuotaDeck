import Foundation
import Darwin

public final class ClaudeCollector: @unchecked Sendable {
    private struct FileCacheKey: Equatable {
        let mtime: TimeInterval
        let size: Int64
    }

    private struct CachedProjectFile {
        let key: FileCacheKey
        let cutoffStart: TimeInterval
        let byDay: [String: DailyUsageStats]
    }

    private let claudeDirURL: URL
    private let liveMirrorURL: URL
    private let fileCache: HistoryFileCache

    public init(
        homeURL: URL = FileManager.default.homeDirectoryForCurrentUser,
        liveMirrorURL: URL? = nil,
        fileCache: HistoryFileCache = .shared
    ) {
        self.claudeDirURL = homeURL.appendingPathComponent(".claude", isDirectory: true)
        self.liveMirrorURL = liveMirrorURL
            ?? homeURL.appendingPathComponent(".local/share/quota-deck/claude-live.json")
        self.fileCache = fileCache
    }

    public func collect(now: Date = Date()) -> ProviderSnapshot {
        collectWithUsage(now: now, days: 7).snapshot
    }

    public func collectWithDaily(now: Date = Date()) -> (snapshot: ProviderSnapshot, dailyByKey: [String: DailyUsageStats]) {
        let res = collectWithUsage(now: now, days: 7)
        return (res.snapshot, res.usage.byDay)
    }

    public func collectWithUsage(now: Date = Date(), days: Int = 365) -> (snapshot: ProviderSnapshot, usage: ProviderUsageAggregate) {
        let usage = scanProjectsUsage(days: days, now: now)
        let todayUsage = usage.byDay[Self.dayKey(for: now)] ?? .empty
        if let live = readLiveMirror(now: now) {
            let ordered = live.windows.sorted { a, b in
                if a.isWeeklyWindow != b.isWeeklyWindow { return a.isWeeklyWindow }
                return a.id < b.id
            }
            return (
                ProviderSnapshot(
                    kind: .claude,
                    connected: true,
                    accountLabel: live.model.isEmpty ? "Claude Code" : live.model,
                    tierLabel: "订阅",
                    sourceLabel: "实时",
                    updatedAt: live.updatedAt,
                    windows: ordered,
                    todayUsage: todayUsage,
                    note: ""
                ),
                usage
            )
        }

        return (
            ProviderSnapshot(
                kind: .claude,
                connected: todayUsage.requestCount > 0,
                accountLabel: "Claude Code",
                tierLabel: "",
                sourceLabel: "本地明细",
                updatedAt: todayUsage.requestCount > 0 ? now : nil,
                windows: [],
                todayUsage: todayUsage,
                note: "在 Claude Code 发一条消息后自动同步 5h / 7天官方余量"
            ),
            usage
        )
    }

    private struct LiveMirror {
        let updatedAt: Date?
        let model: String
        let windows: [QuotaWindow]
    }

    private func readLiveMirror(now: Date) -> LiveMirror? {
        guard let data = try? Data(contentsOf: liveMirrorURL),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let updatedAt = parseISO(obj["updatedAt"] as? String)
        let model = (obj["model"] as? String) ?? ""
        var windows: [QuotaWindow] = []

        if let fh = obj["fiveHour"] as? [String: Any], let used = doubleVal(fh["usedPercent"]) {
            let resetAt = parseEpoch(fh["resetsAt"])
            let reset = resetAt.map { $0 <= now } ?? false
            windows.append(QuotaWindow(
                id: "claude-5h",
                label: "5h",
                remainingPercent: reset ? 100 : max(0, min(100, 100.0 - used)),
                resetsAt: resetAt,
                estimatedReset: reset
            ))
        }
        if let sd = obj["sevenDay"] as? [String: Any], let used = doubleVal(sd["usedPercent"]) {
            let resetAt = parseEpoch(sd["resetsAt"])
            let reset = resetAt.map { $0 <= now } ?? false
            windows.append(QuotaWindow(
                id: "claude-7d",
                label: "7天",
                remainingPercent: reset ? 100 : max(0, min(100, 100.0 - used)),
                resetsAt: resetAt,
                estimatedReset: reset
            ))
        }

        guard !windows.isEmpty else { return nil }
        return LiveMirror(updatedAt: updatedAt, model: model, windows: windows)
    }

    public func scanTodayProjectsUsage(now: Date = Date()) -> DailyUsageStats {
        let byDay = scanRecentProjectsUsage(days: 1, now: now)
        return byDay[Self.dayKey(for: now)] ?? .empty
    }

    public func scanRecentProjectsUsage(days: Int = 7, now: Date = Date()) -> [String: DailyUsageStats] {
        scanProjectsUsage(days: days, now: now).byDay
    }

    public func scanProjectsUsage(days: Int = 365, now: Date = Date()) -> ProviderUsageAggregate {
        let projectsDir = claudeDirURL.appendingPathComponent("projects", isDirectory: true)
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        let startDate = cal.date(byAdding: .day, value: -(max(1, days) - 1), to: todayStart) ?? todayStart
        let cutoffStart = startDate.timeIntervalSince1970
        let todayKey = Self.dayKey(for: now)
        let recentHourlyCutoffKey = Self.dayKey(for: cal.date(byAdding: .day, value: -2, to: todayStart) ?? todayStart)

        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: projectsDir,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return .empty }

        var merged = ProviderUsageAggregate.empty

        for case let fileURL as URL in enumerator {
            guard fileURL.pathExtension == "jsonl" else { continue }
            guard let rv = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
                  let mtime = rv.contentModificationDate?.timeIntervalSince1970,
                  mtime >= cutoffStart else { continue }
            let size = Int64(rv.fileSize ?? 0)
            let cachePath = "claude:\(fileURL.path)"

            let entry: HistoryFileCache.CachedEntry
            if let hit = fileCache.lookup(path: cachePath, mtime: mtime, size: size) {
                entry = hit
            } else {
                entry = Self.parseProjectJsonlEntry(
                    url: fileURL,
                    mtime: mtime,
                    size: size,
                    fallbackDate: Date(timeIntervalSince1970: mtime),
                    recentHourlyCutoffKey: recentHourlyCutoffKey
                )
                fileCache.store(path: cachePath, entry: entry)
            }

            merged.merge(entry, todayKey: todayKey)
        }

        return merged
    }

    private static func dayKey(for date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private struct MessageUsageEntry {
        var dayKey: String
        var hour: Int
        var model: String
        var input: Int64
        var cacheRead: Int64
        var cacheWrite5m: Int64
        var cacheWrite1h: Int64
        var output: Int64
        var thinking: Int64
    }

    public static func parseProjectJsonl(url: URL, dayStart: TimeInterval) -> DailyUsageStats {
        let byDay = parseProjectJsonlByDay(
            url: url,
            cutoffStart: dayStart,
            fallbackDayKey: dayKey(for: Date(timeIntervalSince1970: dayStart))
        )
        var merged = DailyUsageStats.empty
        for st in byDay.values {
            merged = merged.adding(st)
        }
        return merged
    }

    public static func parseProjectJsonlByDay(
        url: URL,
        cutoffStart: TimeInterval,
        fallbackDayKey: String
    ) -> [String: DailyUsageStats] {
        parseProjectJsonlEntry(
            url: url,
            mtime: 0,
            size: 0,
            fallbackDate: Date(),
            recentHourlyCutoffKey: "9999-99-99",
            cutoffStart: cutoffStart,
            fallbackDayKeyOverride: fallbackDayKey
        ).byDay
    }

    public static func parseProjectJsonlEntry(
        url: URL,
        mtime: TimeInterval,
        size: Int64,
        fallbackDate: Date,
        recentHourlyCutoffKey: String,
        cutoffStart: TimeInterval = 0,
        fallbackDayKeyOverride: String? = nil
    ) -> HistoryFileCache.CachedEntry {
        guard let fp = fopen(url.path, "r") else {
            return HistoryFileCache.CachedEntry(mtime: mtime, size: size, byDay: [:])
        }
        defer { fclose(fp) }

        let cal = Calendar.current
        let fallbackDayKey = fallbackDayKeyOverride ?? dayKey(for: fallbackDate)
        let fallbackHour = cal.component(.hour, from: fallbackDate)

        let iso1 = ISO8601DateFormatter()
        iso1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso2 = ISO8601DateFormatter()
        iso2.formatOptions = [.withInternetDateTime]

        // Deduplicate streaming assistant chunks by message.id (keeping maximum observed counters).
        var dedupByMsgId: [String: MessageUsageEntry] = [:]
        var anonCounter = 0

        var linePtr: UnsafeMutablePointer<CChar>?
        var cap: Int = 0
        defer { free(linePtr) }

        while true {
            let readLen = getline(&linePtr, &cap, fp)
            if readLen <= 0 { break }
            guard let ptr = linePtr else { break }
            if strstr(ptr, "\"assistant\"") == nil || strstr(ptr, "\"usage\"") == nil { continue }

            let data = Data(bytesNoCopy: ptr, count: readLen, deallocator: .none)
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (obj["type"] as? String) == "assistant",
                  let msg = obj["message"] as? [String: Any],
                  let usage = msg["usage"] as? [String: Any] else { continue }

            var msgDayKey = fallbackDayKey
            var msgHour = fallbackHour
            if let tsStr = obj["timestamp"] as? String,
               let tsDate = iso1.date(from: tsStr) ?? iso2.date(from: tsStr) {
                if cutoffStart > 0 && tsDate.timeIntervalSince1970 < cutoffStart { continue }
                msgDayKey = dayKey(for: tsDate)
                msgHour = cal.component(.hour, from: tsDate)
            }

            let model = (msg["model"] as? String) ?? ""
            if model.isEmpty || model == "<synthetic>" { continue }
            let lowerModel = model.lowercased()
            if !(lowerModel.contains("claude") || lowerModel.contains("opus") || lowerModel.contains("sonnet") || lowerModel.contains("haiku")) {
                continue
            }

            let rawIn = int64(usage["input_tokens"])
            let cacheRead = int64(usage["cache_read_input_tokens"])
            let totalCacheCreation = int64(usage["cache_creation_input_tokens"])
            var cw1h: Int64 = 0
            var cw5m: Int64 = 0
            if let cc = usage["cache_creation"] as? [String: Any] {
                cw1h = int64(cc["ephemeral_1h_input_tokens"])
                cw5m = int64(cc["ephemeral_5m_input_tokens"])
            }
            if cw1h == 0 && cw5m == 0 && totalCacheCreation > 0 {
                cw5m = totalCacheCreation
            } else if cw1h + cw5m < totalCacheCreation {
                cw5m += (totalCacheCreation - cw1h - cw5m)
            }

            let out = int64(usage["output_tokens"])
            var thinking: Int64 = 0
            if let details = usage["output_tokens_details"] as? [String: Any] {
                thinking = int64(details["thinking_tokens"])
            }

            let key: String
            if let mid = msg["id"] as? String, !mid.isEmpty {
                key = mid
            } else {
                anonCounter += 1
                key = "anon-\(anonCounter)"
            }

            if var existing = dedupByMsgId[key] {
                existing.input = max(existing.input, rawIn)
                existing.cacheRead = max(existing.cacheRead, cacheRead)
                existing.cacheWrite5m = max(existing.cacheWrite5m, cw5m)
                existing.cacheWrite1h = max(existing.cacheWrite1h, cw1h)
                existing.output = max(existing.output, out)
                existing.thinking = max(existing.thinking, thinking)
                dedupByMsgId[key] = existing
            } else {
                dedupByMsgId[key] = MessageUsageEntry(
                    dayKey: msgDayKey,
                    hour: msgHour,
                    model: model,
                    input: rawIn,
                    cacheRead: cacheRead,
                    cacheWrite5m: cw5m,
                    cacheWrite1h: cw1h,
                    output: out,
                    thinking: thinking
                )
            }
        }

        var buckets: [String: DailyUsageStats] = [:]
        var models: [String: DailyUsageStats] = [:]
        var hourly: [String: [Int: DailyUsageStats]] = [:]
        for entry in dedupByMsgId.values {
            let cost = PricingEngine.estimateCostUsd(
                model: entry.model,
                netInput: entry.input,
                cachedRead: entry.cacheRead,
                cacheWrite5m: entry.cacheWrite5m,
                cacheWrite1h: entry.cacheWrite1h,
                totalOutput: entry.output
            )
            let inc = DailyUsageStats(
                inputTokens: entry.input,
                cachedReadTokens: entry.cacheRead,
                cacheWrite5mTokens: entry.cacheWrite5m,
                cacheWrite1hTokens: entry.cacheWrite1h,
                outputTokens: entry.output,
                reasoningTokens: entry.thinking,
                estimatedApiCostUsd: cost,
                requestCount: 1
            )
            buckets[entry.dayKey] = (buckets[entry.dayKey] ?? .empty).adding(inc)
            models[entry.model] = (models[entry.model] ?? .empty).adding(inc)
            if entry.dayKey >= recentHourlyCutoffKey {
                var dh = hourly[entry.dayKey] ?? [:]
                dh[entry.hour] = (dh[entry.hour] ?? .empty).adding(inc)
                hourly[entry.dayKey] = dh
            }
        }
        return HistoryFileCache.CachedEntry(
            mtime: mtime,
            size: size,
            byDay: buckets,
            byModel: models,
            hourlyByDay: hourly
        )
    }

    private static func int64(_ val: Any?) -> Int64 {
        if let n = val as? NSNumber { return n.int64Value }
        if let s = val as? String, let v = Int64(s) { return v }
        return 0
    }

    private func doubleVal(_ val: Any?) -> Double? {
        if let n = val as? NSNumber { return n.doubleValue }
        if let s = val as? String { return Double(s) }
        return nil
    }

    private func parseEpoch(_ val: Any?) -> Date? {
        guard let num = doubleVal(val), num > 0 else { return nil }
        let sec = num > 10_000_000_000 ? num / 1000.0 : num
        return Date(timeIntervalSince1970: sec)
    }

    private func parseISO(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let f1 = ISO8601DateFormatter()
        f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f1.date(from: raw) { return d }
        let f2 = ISO8601DateFormatter()
        f2.formatOptions = [.withInternetDateTime]
        return f2.date(from: raw)
    }
}
