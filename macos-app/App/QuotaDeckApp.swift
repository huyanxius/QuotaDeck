import AppKit
import SwiftUI

enum MenuBarDisplayMode: String, CaseIterable {
    case cost
    case percent
    case ringOnly

    var title: String {
        switch self {
        case .cost: return "费用"
        case .percent: return "余量"
        case .ringOnly: return "仅圆环"
        }
    }

    var next: MenuBarDisplayMode {
        switch self {
        case .cost: return .percent
        case .percent: return .ringOnly
        case .ringOnly: return .cost
        }
    }
}

@main
struct QuotaDeckApp: App {
    @StateObject private var coordinator: TelemetryCoordinator
    @AppStorage("quotadeck.menubar.mode") private var displayModeRaw = MenuBarDisplayMode.cost.rawValue

    init() {
        NSApplication.shared.setActivationPolicy(.accessory)
        let coord = TelemetryCoordinator()
        _coordinator = StateObject(wrappedValue: coord)
        Task { @MainActor in
            coord.startPeriodicRefresh(intervalSeconds: 60)
        }
    }

    private var displayMode: MenuBarDisplayMode {
        MenuBarDisplayMode(rawValue: displayModeRaw) ?? .cost
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarDashboardView(
                coordinator: coordinator,
                displayMode: Binding(
                    get: { displayMode },
                    set: { displayModeRaw = $0.rawValue }
                )
            )
            .frame(width: 392)
        } label: {
            MenuBarLabelView(telemetry: coordinator.telemetry, mode: displayMode)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarLabelView: View {
    let telemetry: DesktopTelemetry
    let mode: MenuBarDisplayMode

    private var lowestRemainingPercent: Double {
        let vals = telemetry.allProviders.compactMap { $0.primaryWindow?.projectedRemainingPercent() }
        return vals.min() ?? 100
    }

    private var labelText: String? {
        switch mode {
        case .ringOnly:
            return nil
        case .percent:
            return "\(Int(round(lowestRemainingPercent)))%"
        case .cost:
            let usd = telemetry.totalTodayEstimatedUsd
            if usd >= 0.01 {
                return DeckFormat.usd(usd)
            }
            return "\(Int(round(lowestRemainingPercent)))%"
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            Image(nsImage: Self.renderRingTemplate(percent: lowestRemainingPercent))
                .renderingMode(.template)
            if let text = labelText {
                Text(text)
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
            }
        }
    }

    private static func renderRingTemplate(percent: Double) -> NSImage {
        let size = NSSize(width: 15, height: 15)
        let img = NSImage(size: size, flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let radius: CGFloat = 5.6
            let lineWidth: CGFloat = 1.9

            // Faint full track ring
            NSColor.labelColor.withAlphaComponent(0.26).setStroke()
            let track = NSBezierPath()
            track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
            track.lineWidth = lineWidth
            track.stroke()

            // Clockwise remaining arc from 12 o'clock (90 deg in non-flipped coords)
            let clamped = min(100, max(0, percent))
            if clamped > 0 {
                NSColor.labelColor.setStroke()
                let arc = NSBezierPath()
                let sweep = CGFloat(clamped / 100.0) * 360.0
                arc.appendArc(
                    withCenter: center,
                    radius: radius,
                    startAngle: 90,
                    endAngle: 90 - sweep,
                    clockwise: true
                )
                arc.lineWidth = lineWidth
                arc.lineCapStyle = .round
                arc.stroke()
            }
            return true
        }
        img.isTemplate = true
        return img
    }
}
