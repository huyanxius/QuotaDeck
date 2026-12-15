import AppKit
import SwiftUI

enum MenuBarDisplayMode: String, CaseIterable {
    case ringOnly
    case percent
    case cost

    var title: String {
        switch self {
        case .ringOnly: return "仅圆环"
        case .percent: return "余量"
        case .cost: return "费用"
        }
    }

    var next: MenuBarDisplayMode {
        switch self {
        case .ringOnly: return .percent
        case .percent: return .cost
        case .cost: return .ringOnly
        }
    }
}

@MainActor
final class QuotaDeckAppModel: ObservableObject {
    static let shared = QuotaDeckAppModel()

    let coordinator: TelemetryCoordinator
    @Published var displayMode: MenuBarDisplayMode {
        didSet {
            UserDefaults.standard.set(displayMode.rawValue, forKey: Self.displayModeKey)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                self?.refreshNotchVisibility()
            }
        }
    }
    @Published var isMenuBarCrowdedBehindNotch = false

    private static let displayModeKey = "quotadeck.menubar.mode.v2"

    private init() {
        let saved = UserDefaults.standard.string(forKey: Self.displayModeKey)
        self.displayMode = saved.flatMap(MenuBarDisplayMode.init(rawValue:)) ?? .ringOnly
        self.coordinator = TelemetryCoordinator()
        self.coordinator.startPeriodicRefresh(intervalSeconds: 60)
    }

    func refreshNotchVisibility() {
        guard let screen = NSScreen.main, let rightArea = screen.auxiliaryTopRightArea else {
            isMenuBarCrowdedBehindNotch = false
            return
        }
        let statusWindows = NSApp.windows.filter {
            NSStringFromClass(type(of: $0)).contains("StatusBar")
        }
        guard let itemWindow = statusWindows.first else {
            isMenuBarCrowdedBehindNotch = false
            return
        }
        isMenuBarCrowdedBehindNotch = !itemWindow.isVisible || itemWindow.frame.minX < (rightArea.minX - 4)
    }
}

@MainActor
final class QuotaDeckAppDelegate: NSObject, NSApplicationDelegate {
    private var dashboardWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if !CommandLine.arguments.contains("--background") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.showDashboardWindow()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showDashboardWindow()
        return true
    }

    func showDashboardWindow() {
        let model = QuotaDeckAppModel.shared
        model.refreshNotchVisibility()

        if let win = dashboardWindow {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let rootView = StandaloneDashboardHostView(model: model)
        let hosting = NSHostingController(rootView: rootView)
        let win = NSWindow(contentViewController: hosting)
        win.title = "Quota Deck"
        win.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.backgroundColor = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(srgbRed: 0.075, green: 0.075, blue: 0.078, alpha: 1)
                : NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1)
        }
        win.isMovableByWindowBackground = true
        win.isReleasedWhenClosed = false
        win.setContentSize(NSSize(width: 424, height: 724))
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        dashboardWindow = win
    }
}

private struct StandaloneDashboardHostView: View {
    @ObservedObject var model: QuotaDeckAppModel

    var body: some View {
        MenuBarDashboardView(
            coordinator: model.coordinator,
            displayMode: $model.displayMode,
            isStandaloneWindow: true,
            isNotchCrowded: model.isMenuBarCrowdedBehindNotch,
            onOpenStandaloneWindow: nil
        )
        .frame(width: 424)
        .onAppear {
            DeckFont.ensureRegistered()
            model.refreshNotchVisibility()
        }
    }
}

@main
struct QuotaDeckApp: App {
    @NSApplicationDelegateAdaptor(QuotaDeckAppDelegate.self) private var appDelegate
    @StateObject private var model = QuotaDeckAppModel.shared

    var body: some Scene {
        MenuBarExtra {
            MenuBarDashboardView(
                coordinator: model.coordinator,
                displayMode: $model.displayMode,
                isStandaloneWindow: false,
                isNotchCrowded: model.isMenuBarCrowdedBehindNotch,
                onOpenStandaloneWindow: {
                    appDelegate.showDashboardWindow()
                }
            )
            .frame(width: 416)
            .onAppear { DeckFont.ensureRegistered() }
        } label: {
            MenuBarLabelView(telemetry: model.coordinator.telemetry, mode: model.displayMode)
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
        HStack(spacing: 4) {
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

            NSColor.labelColor.withAlphaComponent(0.28).setStroke()
            let track = NSBezierPath()
            track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
            track.lineWidth = lineWidth
            track.stroke()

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
