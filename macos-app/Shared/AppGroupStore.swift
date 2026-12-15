import Foundation

public enum AppGroupStore {
    public static var appGroupIdentifier: String {
        if let configured = Bundle.main.object(forInfoDictionaryKey: "QuotaDeckAppGroup") as? String,
           !configured.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !configured.contains("$(") {
            return configured
        }
        return "dev.ianliu.quotadeck"
    }

    public static let widgetKind = "dev.ianliu.quotadeck.widget"

    public static var sharedContainerDirectory: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)
    }

    public static var fallbackDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/share/quota-deck", isDirectory: true)
    }

    public static var primaryTelemetryURL: URL {
        let base = sharedContainerDirectory ?? fallbackDirectory
        return base.appendingPathComponent("desktop-telemetry.json")
    }

    public static var mirrorTelemetryURL: URL {
        fallbackDirectory.appendingPathComponent("desktop-telemetry.json")
    }

    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    public static func save(_ telemetry: DesktopTelemetry) {
        guard let data = try? makeEncoder().encode(telemetry) else { return }
        writeAtomically(data, to: primaryTelemetryURL)
        if primaryTelemetryURL.path != mirrorTelemetryURL.path {
            writeAtomically(data, to: mirrorTelemetryURL)
        }
    }

    public static func load() -> DesktopTelemetry? {
        let candidates = [primaryTelemetryURL, mirrorTelemetryURL]
        let decoder = makeDecoder()
        for url in candidates {
            if let data = try? Data(contentsOf: url),
               let decoded = try? decoder.decode(DesktopTelemetry.self, from: data) {
                return decoded
            }
        }
        return nil
    }

    private static func writeAtomically(_ data: Data, to url: URL) {
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let tmp = dir.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        do {
            try data.write(to: tmp, options: [.atomic])
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmp.path)
            if fm.fileExists(atPath: url.path) {
                _ = try fm.replaceItemAt(url, withItemAt: tmp)
            } else {
                try fm.moveItem(at: tmp, to: url)
            }
        } catch {
            try? fm.removeItem(at: tmp)
        }
    }
}
