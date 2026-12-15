import Foundation

public struct ProviderUsageAggregate: Sendable {
    public var byDay: [String: DailyUsageStats]
    public var byModel: [String: DailyUsageStats]
    public var todayByHour: [Int: DailyUsageStats]

    public init(
        byDay: [String: DailyUsageStats] = [:],
        byModel: [String: DailyUsageStats] = [:],
        todayByHour: [Int: DailyUsageStats] = [:]
    ) {
        self.byDay = byDay
        self.byModel = byModel
        self.todayByHour = todayByHour
    }

    public static let empty = ProviderUsageAggregate()

    public mutating func merge(_ entry: HistoryFileCache.CachedEntry, todayKey: String) {
        for (dk, st) in entry.byDay {
            byDay[dk] = (byDay[dk] ?? .empty).adding(st)
        }
        for (mk, st) in entry.byModel {
            byModel[mk] = (byModel[mk] ?? .empty).adding(st)
        }
        if let hours = entry.hourlyByDay[todayKey] {
            for (h, st) in hours {
                todayByHour[h] = (todayByHour[h] ?? .empty).adding(st)
            }
        }
    }
}

/// Persistent disk cache of per-file daily, model, and today-hourly aggregates keyed by (mtime, size).
/// Avoids re-scanning gigabytes of historical Codex / Claude / Antigravity logs across app launches.
public final class HistoryFileCache: @unchecked Sendable {
    public struct CachedEntry: Codable, Sendable {
        public let mtime: TimeInterval
        public let size: Int64
        public let byDay: [String: DailyUsageStats]
        public let byModel: [String: DailyUsageStats]
        public let hourlyByDay: [String: [Int: DailyUsageStats]]

        public init(
            mtime: TimeInterval,
            size: Int64,
            byDay: [String: DailyUsageStats],
            byModel: [String: DailyUsageStats] = [:],
            hourlyByDay: [String: [Int: DailyUsageStats]] = [:]
        ) {
            self.mtime = mtime
            self.size = size
            self.byDay = byDay
            self.byModel = byModel
            self.hourlyByDay = hourlyByDay
        }
    }

    private struct StoreFile: Codable {
        var version: Int = 3
        var entries: [String: CachedEntry] = [:]
    }

    public static let shared = HistoryFileCache()

    private let fileURL: URL
    private let lock = NSLock()
    private var entries: [String: CachedEntry] = [:]
    private var dirty = false

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let dir = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".local/share/quota-deck", isDirectory: true)
            self.fileURL = dir.appendingPathComponent("history-cache-v3.json")
        }
        loadFromDisk()
    }

    public func lookup(path: String, mtime: TimeInterval, size: Int64) -> CachedEntry? {
        lock.withLock {
            guard let hit = entries[path],
                  abs(hit.mtime - mtime) < 0.001,
                  hit.size == size else {
                return nil
            }
            return hit
        }
    }

    public func store(path: String, entry: CachedEntry) {
        lock.withLock {
            entries[path] = entry
            dirty = true
        }
    }

    public func flushIfNeeded() {
        let snapshot: [String: CachedEntry]? = lock.withLock {
            guard dirty else { return nil }
            dirty = false
            return entries
        }
        guard let snapshot else { return }
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            let data = try encoder.encode(StoreFile(version: 3, entries: snapshot))
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Non-fatal: cache simply rebuilds next time.
        }
    }

    private func loadFromDisk() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(StoreFile.self, from: data),
              decoded.version == 3 else {
            return
        }
        lock.withLock {
            entries = decoded.entries
        }
    }
}
