import SwiftUI

public enum DeckPalette {
    // Pure white / matte black studio palette aligned with the Antigravity sidecar UI.
    public static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.376, green: 0.647, blue: 0.980, alpha: 1) // #60A5FA
            : NSColor(srgbRed: 0.145, green: 0.388, blue: 0.922, alpha: 1) // #2563EB
    })

    public static let warn = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.984, green: 0.749, blue: 0.141, alpha: 1) // #FBBF24
            : NSColor(srgbRed: 0.706, green: 0.325, blue: 0.035, alpha: 1) // #B45309
    })

    public static let danger = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.973, green: 0.443, blue: 0.443, alpha: 1) // #F87171
            : NSColor(srgbRed: 0.863, green: 0.149, blue: 0.149, alpha: 1) // #DC2626
    })

    public static let healthyDot = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.290, green: 0.871, blue: 0.502, alpha: 1)
            : NSColor(srgbRed: 0.086, green: 0.639, blue: 0.290, alpha: 1)
    })

    public static let surface = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.075, green: 0.082, blue: 0.098, alpha: 1) // #131519
            : NSColor(srgbRed: 0.965, green: 0.969, blue: 0.976, alpha: 1) // #F6F7F9
    })

    public static let canvas = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.043, green: 0.047, blue: 0.055, alpha: 1) // #0B0C0E
            : NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1)
    })

    public static let track = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1.0, alpha: 0.14)
            : NSColor(white: 0.07, alpha: 0.13)
    })

    public static let hairline = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1.0, alpha: 0.08)
            : NSColor(white: 0.07, alpha: 0.08)
    })

    public static let ink = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.925, green: 0.922, blue: 0.906, alpha: 1) // #ECEBE7
            : NSColor(srgbRed: 0.078, green: 0.078, blue: 0.078, alpha: 1) // #141414
    })

    public static let inkSecondary = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.925, green: 0.922, blue: 0.906, alpha: 0.56)
            : NSColor(srgbRed: 0.078, green: 0.078, blue: 0.078, alpha: 0.56)
    })

    public static let inkMuted = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.925, green: 0.922, blue: 0.906, alpha: 0.34)
            : NSColor(srgbRed: 0.078, green: 0.078, blue: 0.078, alpha: 0.36)
    })

    public static let seriesCodex = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.61, green: 0.65, blue: 0.72, alpha: 1)
            : NSColor(srgbRed: 0.32, green: 0.36, blue: 0.44, alpha: 1)
    })

    public static let seriesClaude = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.93, green: 0.58, blue: 0.30, alpha: 1)
            : NSColor(srgbRed: 0.80, green: 0.43, blue: 0.14, alpha: 1)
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
        size: CGFloat = 18,
        lineWidth: CGFloat = 2.2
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

public struct DialQuotaRing: View {
    public let remainingPercent: Double?
    public let secondaryPercent: Double?
    public let estimated: Bool
    public let size: CGFloat

    public init(
        remainingPercent: Double?,
        secondaryPercent: Double? = nil,
        estimated: Bool = false,
        size: CGFloat = 54
    ) {
        self.remainingPercent = remainingPercent
        self.secondaryPercent = secondaryPercent
        self.estimated = estimated
        self.size = size
    }

    public var body: some View {
        ZStack {
            Circle()
                .stroke(DeckPalette.track, lineWidth: 4.0)

            if let pct = remainingPercent, pct > 0 {
                Circle()
                    .trim(from: 0, to: min(1, max(0, pct / 100)))
                    .stroke(
                        DeckPalette.barColor(for: pct),
                        style: StrokeStyle(lineWidth: 4.0, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
            }

            if let sec = secondaryPercent {
                let inset = size * 0.16
                Circle()
                    .stroke(DeckPalette.hairline, lineWidth: 1.6)
                    .padding(inset)
                if sec > 0 {
                    Circle()
                        .trim(from: 0, to: min(1, max(0, sec / 100)))
                        .stroke(
                            sec <= 15 ? DeckPalette.danger : DeckPalette.inkSecondary,
                            style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .padding(inset)
                }
            }

            if let pct = remainingPercent {
                Text(DeckFormat.percent(pct, estimated: estimated))
                    .font(.system(size: size * 0.24, weight: .semibold).monospacedDigit())
                    .foregroundStyle(DeckPalette.ink)
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)
            } else {
                Text("--")
                    .font(.system(size: size * 0.24, weight: .medium))
                    .foregroundStyle(DeckPalette.inkMuted)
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
        HStack(spacing: 2) {
            ForEach(0..<7, id: \.self) { idx in
                let fillFrac: Double = {
                    guard let elapsedDays else { return 0 }
                    return min(1, max(0, elapsedDays - Double(idx)))
                }()
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(DeckPalette.track)
                    if fillFrac > 0.08 {
                        RoundedRectangle(cornerRadius: 1, style: .continuous)
                            .fill((isSoon || isReady) ? DeckPalette.accent : DeckPalette.inkSecondary)
                            .frame(height: max(2, CGFloat(fillFrac) * 8.0))
                    }
                }
                .frame(width: 3.5, height: 8)
            }
        }
        .frame(height: 10)
    }
}

public struct QuotaProgressBar: View {
    public let remainingPercent: Double
    public let height: CGFloat

    public init(remainingPercent: Double, height: CGFloat = 4) {
        self.remainingPercent = remainingPercent
        self.height = height
    }

    public var body: some View {
        GeometryReader { geo in
            let fraction = CGFloat(min(1, max(0, remainingPercent / 100.0)))
            ZStack(alignment: .leading) {
                Capsule().fill(DeckPalette.track)
                Capsule()
                    .fill(DeckPalette.barColor(for: remainingPercent))
                    .frame(width: max(fraction > 0 ? height : 0, geo.size.width * fraction))
            }
        }
        .frame(height: height)
    }
}
