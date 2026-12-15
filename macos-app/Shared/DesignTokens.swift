import AppKit
import CoreText
import SwiftUI

public enum DeckFont {
    private static let registeredOnce: Void = {
        let candidates: [URL?] = [
            Bundle.main.url(forResource: "GoogleSans-Latin", withExtension: "ttf"),
            Bundle.main.resourceURL?.appendingPathComponent("GoogleSans-Latin.ttf"),
        ]
        for url in candidates.compactMap({ $0 }) {
            if FileManager.default.fileExists(atPath: url.path) {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
                break
            }
        }
    }()

    public static func ensureRegistered() {
        _ = registeredOnce
    }

    private static let wghtAxisTag: CFNumber = NSNumber(value: 0x77676874) // 'wght'

    public static func sans(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        ensureRegistered()
        if let base = NSFont(name: "GoogleSans18pt-Regular", size: size) {
            let axisVal: Double = {
                switch weight {
                case .bold, .heavy, .black: return 700.0
                case .semibold: return 600.0
                case .medium: return 500.0
                default: return 400.0
                }
            }()
            if axisVal == 400.0 {
                return Font(base)
            }
            let baseDesc = CTFontCopyFontDescriptor(base)
            let varDesc = CTFontDescriptorCreateCopyWithVariation(baseDesc, wghtAxisTag, CGFloat(axisVal))
            let varied = CTFontCreateWithFontDescriptor(varDesc, size, nil)
            return Font(varied as NSFont)
        }
        return .system(size: size, weight: weight, design: .default)
    }

    public static func display(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        ensureRegistered()
        return .system(size: size, weight: weight, design: .rounded)
    }
}

public enum DeckPalette {
    // Authentic Google Material 3 / Gemini New Modernism tonal palette:
    // Pure white (#FFFFFF) + soft blue-grey tonal elevation (#F0F4F9) in light mode;
    // Gemini matte obsidian (#131314) + tonal slate (#1E1F20) in dark mode. Zero muddy borders.
    public static let canvas = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.075, green: 0.075, blue: 0.078, alpha: 1) // #131314
            : NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1)       // #FFFFFF
    })

    public static let surface = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.118, green: 0.122, blue: 0.125, alpha: 1) // #1E1F20
            : NSColor(srgbRed: 0.941, green: 0.957, blue: 0.976, alpha: 1) // #F0F4F9
    })

    public static let surfaceElevated = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.165, green: 0.173, blue: 0.184, alpha: 1) // #2A2C2F
            : NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1)       // #FFFFFF
    })

    public static let accentContainer = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.118, green: 0.212, blue: 0.365, alpha: 1) // #1E365D
            : NSColor(srgbRed: 0.827, green: 0.890, blue: 0.992, alpha: 1) // #D3E3FD
    })

    public static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.541, green: 0.706, blue: 0.973, alpha: 1) // #8AB4F8
            : NSColor(srgbRed: 0.102, green: 0.451, blue: 0.910, alpha: 1) // #1A73E8
    })

    public static let warn = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.992, green: 0.839, blue: 0.388, alpha: 1) // #FDD663
            : NSColor(srgbRed: 0.890, green: 0.455, blue: 0.000, alpha: 1) // #E37400
    })

    public static let danger = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.949, green: 0.545, blue: 0.510, alpha: 1) // #F28B82
            : NSColor(srgbRed: 0.851, green: 0.188, blue: 0.145, alpha: 1) // #D93025
    })

    public static let healthyDot = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.506, green: 0.788, blue: 0.584, alpha: 1) // #81C995
            : NSColor(srgbRed: 0.118, green: 0.557, blue: 0.243, alpha: 1) // #1E8E3E
    })

    public static let track = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1.0, alpha: 0.13)
            : NSColor(srgbRed: 0.122, green: 0.122, blue: 0.122, alpha: 0.11)
    })

    public static let hairline = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1.0, alpha: 0.08)
            : NSColor(srgbRed: 0.122, green: 0.122, blue: 0.122, alpha: 0.08)
    })

    public static let ink = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.890, green: 0.890, blue: 0.890, alpha: 1) // #E3E3E3
            : NSColor(srgbRed: 0.122, green: 0.122, blue: 0.122, alpha: 1) // #1F1F1F
    })

    public static let inkSecondary = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.769, green: 0.780, blue: 0.773, alpha: 1) // #C4C7C5
            : NSColor(srgbRed: 0.267, green: 0.278, blue: 0.275, alpha: 1) // #444746
    })

    public static let inkMuted = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.557, green: 0.569, blue: 0.561, alpha: 1) // #8E918F
            : NSColor(srgbRed: 0.455, green: 0.467, blue: 0.459, alpha: 1) // #747775
    })

    public static let seriesCodex = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.686, green: 0.718, blue: 0.761, alpha: 1) // #AFB7C2
            : NSColor(srgbRed: 0.235, green: 0.251, blue: 0.263, alpha: 1) // #3C4043
    })

    public static let seriesClaude = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.910, green: 0.584, blue: 0.471, alpha: 1) // #E89578
            : NSColor(srgbRed: 0.851, green: 0.467, blue: 0.341, alpha: 1) // #D97757
    })

    public static func barColor(for remainingPercent: Double) -> Color {
        if remainingPercent <= 15 { return danger }
        if remainingPercent <= 40 { return warn }
        return accent
    }
}

public enum DeckFormat {
    public static func percent(_ value: Double, estimated: Bool = false) -> String {
        let clamped = Int(round(min(100, max(0, value))))
        return estimated ? "~\(clamped)%" : "\(clamped)%"
    }

    public static func countdown(until date: Date?, now: Date = Date()) -> String {
        guard let date else { return "--" }
        return duration(date.timeIntervalSince(now))
    }

    public static func duration(_ seconds: TimeInterval) -> String {
        let sec = Int(seconds)
        if sec <= 0 { return "已重置" }
        let days = sec / 86400
        let hours = (sec % 86400) / 3600
        let mins = (sec % 3600) / 60
        if days > 0 { return "\(days)天\(hours)时" }
        if hours > 0 { return "\(hours)时\(mins)分" }
        return "\(max(1, mins))分"
    }

    public static func exactResetTime(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "" }
        let cal = Calendar.current
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        let hhmm = f.string(from: date)
        if cal.isDate(date, inSameDayAs: now) {
            return "今天 \(hhmm)"
        }
        if let tomorrow = cal.date(byAdding: .day, value: 1, to: now),
           cal.isDate(date, inSameDayAs: tomorrow) {
            return "明天 \(hhmm)"
        }
        let md = DateFormatter()
        md.dateFormat = "M/d HH:mm"
        return md.string(from: date)
    }

    public static func resetSummary(
        date: Date?,
        estimatedReset: Bool,
        remainingPercent: Double?,
        now: Date = Date(),
        includeCountdown: Bool = true
    ) -> String {
        if estimatedReset { return "已重置" }
        guard let date else {
            if let pct = remainingPercent, pct >= 99.5 { return "满额" }
            return "--"
        }
        if date <= now { return "即将重置" }
        if includeCountdown {
            return countdown(until: date, now: now)
        }
        return exactResetTime(date, now: now)
    }

    public static func elapsedDays(
        resetsAt: Date?,
        estimatedReset: Bool,
        now: Date = Date(),
        windowSeconds: TimeInterval = 7 * 86_400
    ) -> Double? {
        if estimatedReset { return 7.0 }
        guard let resetsAt else { return nil }
        let remain = resetsAt.timeIntervalSince(now)
        if remain <= 0 { return 7.0 }
        let elapsedFrac = min(1.0, max(0.0, 1.0 - remain / windowSeconds))
        return elapsedFrac * 7.0
    }

    public static func compactTokens(_ count: Int64) -> String {
        if count >= 1_000_000_000 {
            return String(format: "%.1fB", Double(count) / 1_000_000_000.0)
        }
        if count >= 1_000_000 {
            return String(format: "%.1fM", Double(count) / 1_000_000.0)
        }
        if count >= 1_000 {
            return String(format: "%.1fk", Double(count) / 1_000.0)
        }
        return "\(count)"
    }

    public static func usd(_ value: Double) -> String {
        if value < 0.01 && value > 0 {
            return String(format: "$%.3f", value)
        }
        return String(format: "$%.2f", value)
    }
}

public struct MiniQuotaRing: View {
    public let remainingPercent: Double?
    public let isActive: Bool
    public let size: CGFloat
    public let lineWidth: CGFloat

    public init(
        remainingPercent: Double?,
        isActive: Bool = false,
        size: CGFloat = 20,
        lineWidth: CGFloat = 2.4
    ) {
        self.remainingPercent = remainingPercent
        self.isActive = isActive
        self.size = size
        self.lineWidth = lineWidth
    }

    public var body: some View {
        ZStack {
            Circle()
                .stroke(DeckPalette.track, lineWidth: lineWidth)

            if let pct = remainingPercent, pct > 0 {
                let frac = min(1.0, max(0.0, pct / 100.0))
                Circle()
                    .trim(from: 0, to: frac)
                    .stroke(
                        DeckPalette.barColor(for: pct),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
            }

            if isActive {
                Circle()
                    .fill(DeckPalette.ink)
                    .frame(width: max(4, size * 0.24), height: max(4, size * 0.24))
            }
        }
        .frame(width: size, height: size)
    }
}

public struct ResetPipsBar: View {
    public let elapsedDays: Double?
    public let isSoon: Bool
    public let isReady: Bool

    public init(elapsedDays: Double?, isSoon: Bool = false, isReady: Bool = false) {
        self.elapsedDays = elapsedDays
        self.isSoon = isSoon
        self.isReady = isReady
    }

    public var body: some View {
        HStack(spacing: 2.2) {
            ForEach(0..<7, id: \.self) { idx in
                let fillFrac: Double = {
                    guard let elapsedDays else { return 0 }
                    return min(1, max(0, elapsedDays - Double(idx)))
                }()
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 1.1, style: .continuous)
                        .fill(DeckPalette.track)
                    if fillFrac > 0.08 {
                        RoundedRectangle(cornerRadius: 1.1, style: .continuous)
                            .fill((isSoon || isReady) ? DeckPalette.accent : DeckPalette.inkSecondary)
                            .frame(height: max(2.2, CGFloat(fillFrac) * 9.0))
                    }
                }
                .frame(width: 3.6, height: 9)
            }
        }
        .frame(height: 11)
    }
}
