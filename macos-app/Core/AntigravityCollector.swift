import Foundation
import SQLite3

public final class AntigravityCollector: @unchecked Sendable {
    private struct FileCacheKey: Equatable {
        let mtime: TimeInterval
        let size: Int64
    }

    private struct DbDailyAggregate {
        let key: FileCacheKey
        let cutoffStart: TimeInterval
        let byDay: [String: DailyUsageStats]
    }

    private let homeURL: URL
    private let telemetryFileURL: URL
    private let fileCache: HistoryFileCache

    public init(
        homeURL: URL = FileManager.default.homeDirectoryForCurrentUser,
        telemetryFileURL: URL? = nil,
        fileCache: HistoryFileCache = .shared
    ) {
        self.homeURL = homeURL
        self.telemetryFileURL = telemetryFileURL
            ?? homeURL.appendingPathComponent(".local/share/quota-deck/agy-telemetry.json")
        self.fileCache = fileCache
    }

    public func collect(now: Date = Date(), days: Int = 7) async -> (snapshot: ProviderSnapshot, accounts: [AgyAccountBrief], healthyBackups: Int, usage: ProviderUsageAggregate) {
        let usage = scanDbUsage(days: days, now: now)
        let todayKey = Self.dayKey(for: now)
        let todayUsage = usage.byDay[todayKey] ?? .empty

        if let exported = readSanitizedPluginTelemetry(now: now) {
            return (
                snapshot: ProviderSnapshot(
                    kind: .antigravity,
                    connected: exported.connected,
                    accountLabel: exported.activeLabel,
                    tierLabel: exported.activeTier,
                    sourceLabel: exported.sourceLabel,
                    updatedAt: exported.updatedAt,
                    windows: exported.activeWindows,
                    todayUsage: todayUsage,
                    note: exported.note
                ),
                accounts: exported.accounts,
                healthyBackups: exported.healthyBackups,
                usage: usage
            )
        }

        // Fallback when sidecar telemetry file is absent: direct local Connect-RPC via daemon/hub_*.json.
        if let live = await fetchDirectHubQuota(now: now) {
            return (
                snapshot: ProviderSnapshot(
                    kind: .antigravity,
                    connected: true,
                    accountLabel: live.accountLabel,
                    tierLabel: live.tierLabel,
                    sourceLabel: "直连",
                    updatedAt: now,
                    windows: live.windows,
                    todayUsage: todayUsage,
                    note: ""
                ),
                accounts: [],
                healthyBackups: 0,
                usage: usage
            )
        }

        return (
            snapshot: ProviderSnapshot(
                kind: .antigravity,
                connected: false,
                accountLabel: "未连接",
                tierLabel: "",
                sourceLabel: "离线",
                updatedAt: nil,
                windows: [],
                todayUsage: todayUsage,
                note: "打开 Antigravity 后自动同步实时额度"
            ),
            accounts: [],
            healthyBackups: 0,
            usage: usage
        )
    }

    // MARK: - 1. Read Sanitized Plugin Telemetry JSON

    private struct ExportedResult {
        let connected: Bool
        let activeLabel: String
        let activeTier: String
        let sourceLabel: String
        let updatedAt: Date?
        let activeWindows: [QuotaWindow]
        let accounts: [AgyAccountBrief]
        let healthyBackups: Int
        let note: String
    }

    private func readSanitizedPluginTelemetry(now: Date) -> ExportedResult? {
        guard let data = try? Data(contentsOf: telemetryFileURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawAccounts = json["accounts"] as? [[String: Any]] else {
            return nil
        }

        let updatedAt = parseISO(json["updatedAt"] as? String)
        let lsConnected = (json["lsConnected"] as? Bool) ?? false
        let poolSummary = json["poolSummary"] as? [String: Any]
        let healthyBackups = (poolSummary?["healthyBackupCount"] as? Int) ?? 0

        var briefs: [AgyAccountBrief] = []
        var activeWindows: [QuotaWindow] = []
        var activeLabel = "Antigravity"
        var activeTier = ""
        var sourceLabel = lsConnected ? "实时" : "快照"

        for acc in rawAccounts {
            let id = (acc["id"] as? String) ?? UUID().uuidString
            let label = (acc["label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let maskedEmail = (acc["maskedEmail"] as? String) ?? ""
            let tierName = (acc["tierName"] as? String) ?? ""
            let isActive = (acc["isActive"] as? Bool) ?? false
            let source = (acc["source"] as? String) ?? "none"
            let groups = (acc["groups"] as? [[String: Any]]) ?? []

            let parsed = extractWindows(from: groups, isLive: source == "live", now: now)

            if isActive {
                activeLabel = label.isEmpty ? (maskedEmail.isEmpty ? "Antigravity" : maskedEmail) : label
                activeTier = shortenTier(tierName)
                sourceLabel = source == "live" ? "实时" : "快照"
                activeWindows = parsed.windows
            }

            briefs.append(AgyAccountBrief(
                id: id,
                label: label.isEmpty ? maskedEmail : label,
                maskedEmail: maskedEmail,
                tierName: shortenTier(tierName),
                isActive: isActive,
                source: source,
                gemini5hPercent: parsed.gemini5h,
                gemini5hResetAt: parsed.gemini5hResetAt,
                gemini5hEstimatedReset: parsed.gemini5hEstimatedReset,
                geminiWeeklyPercent: parsed.geminiWeekly,
                geminiWeeklyResetAt: parsed.geminiWeeklyResetAt,
                geminiWeeklyEstimatedReset: parsed.geminiWeeklyEstimatedReset,
                thirdParty5hPercent: parsed.thirdParty5h,
                thirdPartyWeeklyPercent: parsed.thirdPartyWeekly,
                thirdPartyWeeklyResetAt: parsed.thirdPartyWeeklyResetAt
            ))
        }

        return ExportedResult(
            connected: lsConnected,
            activeLabel: activeLabel,
            activeTier: activeTier,
            sourceLabel: sourceLabel,
            updatedAt: updatedAt,
            activeWindows: activeWindows,
            accounts: briefs,
            healthyBackups: healthyBackups,
            note: briefs.isEmpty ? "在 Quota Deck 插件中保存账号即可显示多账号池" : ""
        )
    }

    private struct ParsedGroupWindows {
        let windows: [QuotaWindow]
        let gemini5h: Double?
        let gemini5hResetAt: Date?
        let gemini5hEstimatedReset: Bool
        let geminiWeekly: Double?
        let geminiWeeklyResetAt: Date?
        let geminiWeeklyEstimatedReset: Bool
        let thirdParty5h: Double?
        let thirdPartyWeekly: Double?
        let thirdPartyWeeklyResetAt: Date?
    }

    private func extractWindows(
        from groups: [[String: Any]],
        isLive: Bool,
        now: Date
    ) -> ParsedGroupWindows {
        var windows: [QuotaWindow] = []
        var gemini5h: Double?
        var gemini5hResetAt: Date?
        var gemini5hEst = false
        var geminiWeekly: Double?
        var geminiWeeklyResetAt: Date?
        var geminiWeeklyEst = false
        var thirdParty5h: Double?
        var thirdPartyWeekly: Double?
        var thirdPartyWeeklyResetAt: Date?

        for grp in groups {
            let displayName = (grp["displayName"] as? String) ?? ""
            let isGemini = displayName.localizedCaseInsensitiveContains("gemini")
            let prefix = isGemini ? "Gemini" : "3P"
            let buckets = (grp["buckets"] as? [[String: Any]]) ?? []

            for b in buckets {
                if (b["disabled"] as? Bool) == true { continue }
                guard let frac = b["remainingFraction"] as? Double else { continue }
                let win = ((b["window"] as? String) ?? "").lowercased()
                let bid = ((b["bucketId"] as? String) ?? "").lowercased()
                let resetAt = parseISO(b["resetTime"] as? String)
                let flagReset = (b["estimatedReset"] as? Bool) ?? false
                let projectedReset = flagReset || (!isLive && (resetAt.map { $0 <= now } ?? false))
                let pct = projectedReset ? 100.0 : min(100, max(0, frac * 100.0))

                let is5h = win == "5h" || bid.contains("5h")
                let isWeekly = win == "weekly" || bid.contains("weekly")
                let winLabel = isWeekly ? "\(prefix) 周" : (is5h ? "\(prefix) 5h" : prefix)

                if isGemini && is5h {
                    gemini5h = pct
                    gemini5hResetAt = resetAt
                    gemini5hEst = projectedReset
                } else if isGemini && isWeekly {
                    geminiWeekly = pct
                    geminiWeeklyResetAt = resetAt
                    geminiWeeklyEst = projectedReset
                } else if !isGemini && is5h {
                    thirdParty5h = pct
                } else if !isGemini && isWeekly {
                    thirdPartyWeekly = pct
                    thirdPartyWeeklyResetAt = resetAt
                }

                windows.append(QuotaWindow(
                    id: bid.isEmpty ? "\(prefix)-\(win)" : bid,
                    label: winLabel,
                    remainingPercent: pct,
                    resetsAt: resetAt,
                    estimatedReset: projectedReset
                ))
            }
        }

        // Prioritize Weekly before 5h so Weekly reset time is always front and center.
        let ordered = windows.sorted { a, b in
            windowPriority(a.id) < windowPriority(b.id)
        }
        return ParsedGroupWindows(
            windows: ordered,
            gemini5h: gemini5h,
            gemini5hResetAt: gemini5hResetAt,
            gemini5hEstimatedReset: gemini5hEst,
            geminiWeekly: geminiWeekly,
            geminiWeeklyResetAt: geminiWeeklyResetAt,
            geminiWeeklyEstimatedReset: geminiWeeklyEst,
            thirdParty5h: thirdParty5h,
            thirdPartyWeekly: thirdPartyWeekly,
            thirdPartyWeeklyResetAt: thirdPartyWeeklyResetAt
        )
    }

    private func windowPriority(_ id: String) -> Int {
        switch id {
        case "gemini-weekly": return 0
        case "gemini-5h": return 1
        case "3p-weekly": return 2
        case "3p-5h": return 3
        default: return 10
        }
    }

    // MARK: - 2. Direct Local Hub RPC Fallback (daemon/hub_*.json)

    private struct HubLiveResult {
        let accountLabel: String
        let tierLabel: String
        let windows: [QuotaWindow]
    }

    private func fetchDirectHubQuota(now: Date) async -> HubLiveResult? {
        let daemonDir = homeURL.appendingPathComponent(".gemini/antigravity/daemon", isDirectory: true)
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: daemonDir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }

        let hubFiles = entries
            .filter { $0.lastPathComponent.hasPrefix("hub_") && $0.pathExtension == "json" }
            .sorted { a, b in
                let ma = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let mb = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return ma > mb
            }

        for file in hubFiles.prefix(5) {
            guard let data = try? Data(contentsOf: file),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let pid = obj["pid"] as? Int32,
                  kill(pid, 0) == 0,
                  let csrf = obj["csrfToken"] as? String, !csrf.isEmpty,
                  let httpPort = (obj["httpPort"] as? Int) ?? (obj["port"] as? Int), httpPort > 0 else {
                continue
            }

            guard let quotaJson = await callHubRPC(port: httpPort, csrf: csrf, method: "RetrieveUserQuotaSummary") else {
                continue
            }
            let src = (quotaJson["response"] as? [String: Any]) ?? quotaJson
            let groups = (src["groups"] as? [[String: Any]]) ?? []
            let parsed = extractWindows(from: groups, isLive: true, now: now)
            if parsed.windows.isEmpty { continue }

            var accountLabel = "Antigravity"
            var tierLabel = ""
            if let userJson = await callHubRPC(port: httpPort, csrf: csrf, method: "GetUserStatus"),
               let us = userJson["userStatus"] as? [String: Any] {
                if let email = us["email"] as? String, !email.isEmpty {
                    accountLabel = maskEmail(email)
                }
                if let tier = (us["userTier"] as? [String: Any])?["name"] as? String {
                    tierLabel = shortenTier(tier)
                }
            }
            return HubLiveResult(accountLabel: accountLabel, tierLabel: tierLabel, windows: parsed.windows)
        }
        return nil
    }

    private func callHubRPC(port: Int, csrf: String, method: String) async -> [String: Any]? {
        guard let url = URL(string: "http://127.0.0.1:\(port)/exa.language_server_pb.LanguageServerService/\(method)") else {
            return nil
        }
        var req = URLRequest(url: url, timeoutInterval: 2.0)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
        req.setValue(csrf, forHTTPHeaderField: "x-codeium-csrf-token")
        req.httpBody = Data("{}".utf8)
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return obj
    }

    // MARK: - 3. Incremental Read-Only SQLite Scan (IDE + CLI conversations/*.db)

    public func scanTodayDbUsage(now: Date = Date()) -> DailyUsageStats {
        let byDay = scanRecentDbUsage(days: 1, now: now)
        return byDay[Self.dayKey(for: now)] ?? .empty
    }

    public func scanRecentDbUsage(days: Int = 7, now: Date = Date()) -> [String: DailyUsageStats] {
        scanDbUsage(days: days, now: now).byDay
    }

    public func scanDbUsage(days: Int = 365, now: Date = Date()) -> ProviderUsageAggregate {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        let startDate = cal.date(byAdding: .day, value: -(max(1, days) - 1), to: todayStart) ?? todayStart
        let cutoffStart = startDate.timeIntervalSince1970
        let todayKey = Self.dayKey(for: now)
        let dirs = [
            homeURL.appendingPathComponent(".gemini/antigravity/conversations", isDirectory: true),
            homeURL.appendingPathComponent(".gemini/antigravity-cli/conversations", isDirectory: true),
        ]

        var merged = ProviderUsageAggregate.empty

        for dir in dirs {
            guard let files = try? FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for url in files where url.pathExtension == "db" {
                guard let rv = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
                      let mtime = rv.contentModificationDate?.timeIntervalSince1970,
                      mtime >= cutoffStart else {
                    continue
                }
                let size = Int64(rv.fileSize ?? 0)
                let cachePath = "agy:\(url.path)"

                let entry: HistoryFileCache.CachedEntry
                if let hit = fileCache.lookup(path: cachePath, mtime: mtime, size: size) {
                    entry = hit
                } else {
                    entry = parseConversationDbEntry(
                        at: url,
                        mtime: mtime,
                        size: size,
                        fallbackDate: Date(timeIntervalSince1970: mtime),
                        recentHourlyCutoffKey: Self.dayKey(for: cal.date(byAdding: .day, value: -2, to: todayStart) ?? todayStart)
                    )
                    fileCache.store(path: cachePath, entry: entry)
                }

                merged.merge(entry, todayKey: todayKey)
            }
        }

        return merged
    }

    private static func sqliteImmutableURI(for url: URL) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "?#")
        let encoded = url.path.addingPercentEncoding(withAllowedCharacters: allowed) ?? url.path
        return "file:\(encoded)?immutable=1"
    }

    private static func dayKey(for date: Date) -> String {
        let cal = Calendar.current
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private func parseConversationDbEntry(
        at url: URL,
        mtime: TimeInterval,
        size: Int64,
        fallbackDate: Date,
        recentHourlyCutoffKey: String
    ) -> HistoryFileCache.CachedEntry {
        // WAL-mode SQLite files without an existing -wal/-shm sibling fail SQLITE_OPEN_READONLY;
        // fall back to URI ?immutable=1 so we read the committed snapshot cleanly with zero stderr noise.
        let hasWalSibling = FileManager.default.fileExists(atPath: url.path + "-wal")
        let roAttempt = (url.path, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX)
        let immutableAttempt = (Self.sqliteImmutableURI(for: url), SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX)
        let attempts: [(String, Int32)] = hasWalSibling
            ? [roAttempt, immutableAttempt]
            : [immutableAttempt, roAttempt]

        var db: OpaquePointer?
        var stmt: OpaquePointer?
        let sql = "SELECT data FROM gen_metadata"

        for (target, flags) in attempts {
            var candidateDb: OpaquePointer?
            guard sqlite3_open_v2(target, &candidateDb, flags, nil) == SQLITE_OK, let opened = candidateDb else {
                if let candidateDb { sqlite3_close(candidateDb) }
                continue
            }
            sqlite3_busy_timeout(opened, 150)
            var candidateStmt: OpaquePointer?
            if sqlite3_prepare_v2(opened, sql, -1, &candidateStmt, nil) == SQLITE_OK, let prepared = candidateStmt {
                db = opened
                stmt = prepared
                break
            }
            if let candidateStmt { sqlite3_finalize(candidateStmt) }
            sqlite3_close(opened)
        }

        guard let db, let stmt else {
            return HistoryFileCache.CachedEntry(mtime: mtime, size: size, byDay: [:])
        }
        defer {
            sqlite3_finalize(stmt)
            sqlite3_close(db)
        }

        let cal = Calendar.current
        let fallbackDayKey = Self.dayKey(for: fallbackDate)
        let fallbackHour = cal.component(.hour, from: fallbackDate)

        var seenResponseIds = Set<String>()
        var buckets: [String: DailyUsageStats] = [:]
        var models: [String: DailyUsageStats] = [:]
        var hourly: [String: [Int: DailyUsageStats]] = [:]

        while sqlite3_step(stmt) == SQLITE_ROW {
            autoreleasepool {
                guard let ptr = sqlite3_column_blob(stmt, 0) else { return }
                let len = Int(sqlite3_column_bytes(stmt, 0))
                guard len > 0 else { return }
                let blob = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: ptr), count: len, deallocator: .none)
                guard let rec = Self.parseGenMetadataProto(blob) else { return }
                if !rec.responseId.isEmpty {
                    if seenResponseIds.contains(rec.responseId) { return }
                    seenResponseIds.insert(rec.responseId)
                }
                let recDate = rec.timestampSec > 0 ? Date(timeIntervalSince1970: Double(rec.timestampSec)) : fallbackDate
                let dayKey = rec.timestampSec > 0 ? Self.dayKey(for: recDate) : fallbackDayKey
                let hour = rec.timestampSec > 0 ? cal.component(.hour, from: recDate) : fallbackHour

                let effectiveOut = rec.totalOutput > 0 ? rec.totalOutput : (rec.textOutput + rec.reasoningOutput)
                let modelKey = rec.model.isEmpty ? "gemini-pro" : rec.model
                let cost = PricingEngine.estimateCostUsd(
                    model: modelKey,
                    netInput: rec.newInput,
                    cachedRead: rec.cacheRead,
                    cacheWrite5m: 0,
                    cacheWrite1h: 0,
                    totalOutput: effectiveOut
                )
                let inc = DailyUsageStats(
                    inputTokens: rec.newInput,
                    cachedReadTokens: rec.cacheRead,
                    outputTokens: effectiveOut,
                    reasoningTokens: rec.reasoningOutput,
                    estimatedApiCostUsd: cost,
                    requestCount: 1
                )
                buckets[dayKey] = (buckets[dayKey] ?? .empty).adding(inc)
                models[modelKey] = (models[modelKey] ?? .empty).adding(inc)
                if dayKey >= recentHourlyCutoffKey {
                    var dayHours = hourly[dayKey] ?? [:]
                    dayHours[hour] = (dayHours[hour] ?? .empty).adding(inc)
                    hourly[dayKey] = dayHours
                }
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

    // MARK: - Minimal Wire-Format Protobuf Reader for Antigravity gen_metadata

    public struct GenMetadataRecord: Equatable, Sendable {
        public let model: String
        public let timestampSec: Int64
        public let newInput: Int64
        public let totalOutput: Int64
        public let cacheRead: Int64
        public let textOutput: Int64
        public let reasoningOutput: Int64
        public let responseId: String
    }

    public static func parseGenMetadataProto(_ data: Data) -> GenMetadataRecord? {
        var chatModelSlice: Data?
        iterateProtoFields(data) { fieldNum, wireType, value in
            if fieldNum == 1 && wireType == 2, case .bytes(let b) = value {
                chatModelSlice = b
            }
        }
        guard let chat = chatModelSlice else { return nil }

        var model = "gemini"
        var tsSec: Int64 = 0
        var newInput: Int64 = 0
        var totalOut: Int64 = 0
        var cacheRead: Int64 = 0
        var textOut: Int64 = 0
        var reasoningOut: Int64 = 0
        var responseId = ""
        var hasUsage = false

        iterateProtoFields(chat) { fieldNum, wireType, value in
            if fieldNum == 19 && wireType == 2, case .bytes(let b) = value,
               let s = String(data: b, encoding: .utf8), !s.isEmpty {
                model = s
            } else if fieldNum == 9 && wireType == 2, case .bytes(let metaBytes) = value {
                iterateProtoFields(metaBytes) { mf, mw, mv in
                    if mf == 4 && mw == 2, case .bytes(let tsBytes) = mv {
                        iterateProtoFields(tsBytes) { tf, tw, tv in
                            if tf == 1 && tw == 0, case .varint(let v) = tv {
                                tsSec = Int64(bitPattern: v)
                            }
                        }
                    }
                }
            } else if fieldNum == 4 && wireType == 2, case .bytes(let usageBytes) = value {
                hasUsage = true
                iterateProtoFields(usageBytes) { uf, uw, uv in
                    switch (uf, uw, uv) {
                    case (2, 0, .varint(let v)): newInput = Int64(bitPattern: v)
                    case (3, 0, .varint(let v)): totalOut = Int64(bitPattern: v)
                    case (5, 0, .varint(let v)): cacheRead = Int64(bitPattern: v)
                    case (9, 0, .varint(let v)): textOut = Int64(bitPattern: v)
                    case (10, 0, .varint(let v)): reasoningOut = Int64(bitPattern: v)
                    case (11, 2, .bytes(let b)):
                        if let s = String(data: b, encoding: .utf8) { responseId = s }
                    default: break
                    }
                }
            }
        }

        guard hasUsage else { return nil }
        return GenMetadataRecord(
            model: model,
            timestampSec: tsSec,
            newInput: max(0, newInput),
            totalOutput: max(0, totalOut),
            cacheRead: max(0, cacheRead),
            textOutput: max(0, textOut),
            reasoningOutput: max(0, reasoningOut),
            responseId: responseId
        )
    }

    private enum ProtoValue {
        case varint(UInt64)
        case bytes(Data)
        case fixed
    }

    private static func iterateProtoFields(_ data: Data, _ handler: (Int, Int, ProtoValue) -> Void) {
        var idx = data.startIndex
        let end = data.endIndex
        while idx < end {
            guard let tag = readVarint(data, idx: &idx) else { break }
            let fieldNum = Int(tag >> 3)
            let wireType = Int(tag & 0x7)
            if fieldNum <= 0 { break }
            switch wireType {
            case 0:
                guard let v = readVarint(data, idx: &idx) else { return }
                handler(fieldNum, 0, .varint(v))
            case 1:
                guard idx + 8 <= end else { return }
                idx += 8
                handler(fieldNum, 1, .fixed)
            case 2:
                guard let lenU = readVarint(data, idx: &idx) else { return }
                let len = Int(lenU)
                guard len >= 0 && idx + len <= end else { return }
                let slice = data[idx..<(idx + len)]
                idx += len
                handler(fieldNum, 2, .bytes(Data(slice)))
            case 5:
                guard idx + 4 <= end else { return }
                idx += 4
                handler(fieldNum, 5, .fixed)
            default:
                return
            }
        }
    }

    private static func readVarint(_ data: Data, idx: inout Data.Index) -> UInt64? {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while idx < data.endIndex && shift < 64 {
            let b = data[idx]
            idx += 1
            result |= UInt64(b & 0x7F) << shift
            if (b & 0x80) == 0 { return result }
            shift += 7
        }
        return nil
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

    private func shortenTier(_ tier: String) -> String {
        if tier.localizedCaseInsensitiveContains("ultra") { return "Ultra" }
        if tier.localizedCaseInsensitiveContains("pro") { return "Pro" }
        return tier.replacingOccurrences(of: "Google AI ", with: "")
    }

    private func maskEmail(_ email: String) -> String {
        let parts = email.split(separator: "@", maxSplits: 1)
        guard parts.count == 2 else { return email }
        let local = String(parts[0])
        let prefix = local.count <= 2 ? String(local.prefix(1)) : String(local.prefix(2))
        return "\(prefix)***@\(parts[1])"
    }
}
