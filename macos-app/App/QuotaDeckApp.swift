import AppKit
import Combine
import SwiftUI

enum MenuBarDisplayMode: String, CaseIterable {
    case ringOnly
    case percent
    case cost

    var title: String {
        switch self {
        case .ringOnly: return "双环"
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
        }
    }
    @Published var isMenuBarCrowdedBehindNotch = false

    private static let displayModeKey = "quotadeck.menubar.mode.v3"

    private init() {
        let saved = UserDefaults.standard.string(forKey: Self.displayModeKey)
        self.displayMode = saved.flatMap(MenuBarDisplayMode.init(rawValue:)) ?? .ringOnly
        self.coordinator = TelemetryCoordinator()
        self.coordinator.startPeriodicRefresh(intervalSeconds: 30)
    }
}

@MainActor
final class QuotaDeckAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var dashboardWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var cancellables = Set<AnyCancellable>()
    private var eventMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        DeckFont.ensureRegistered()
        NSApp.setActivationPolicy(.accessory)
        setupStatusBarItem()
        bindStatusBarUpdates()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showDashboardWindow()
        return true
    }

    func windowWillClose(_ notification: Notification) {
        DispatchQueue.main.async {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    // MARK: - Native AppKit NSStatusItem + NSPopover (reliable across macOS 14–26 Tahoe)

    private func setupStatusBarItem() {
        // Persist a sensible default menu bar position (beside Battery/WiFi) on first run so notched
        // MacBooks don't immediately hide the brand-new status item behind the camera notch.
        let defaults = UserDefaults.standard
        let bundleId = Bundle.main.bundleIdentifier ?? "dev.ianliu.quotadeck"
        let persisted = defaults.persistentDomain(forName: bundleId) ?? [:]
        if persisted["NSStatusItem Preferred Position Item-0"] == nil {
            defaults.set(295.0, forKey: "NSStatusItem Preferred Position Item-0")
            defaults.set(true, forKey: "NSStatusItem Visible Item-0")
            defaults.synchronize()
        }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "Item-0"
        item.isVisible = true
        if let button = item.button {
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(toggleStatusPopover(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "Quota Deck · 左键打开看板，右键打开独立窗口"
        }
        statusItem = item

        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.contentSize = NSSize(width: 436, height: 610)
        pop.contentViewController = NSHostingController(
            rootView: PopoverDashboardHostView(
                model: QuotaDeckAppModel.shared,
                onOpenStandaloneWindow: { [weak self] in
                    self?.popover?.performClose(nil)
                    self?.showDashboardWindow()
                }
            )
        )
        popover = pop

        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            if self?.popover?.isShown == true {
                self?.popover?.performClose(nil)
            }
        }

        updateStatusButton()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.refreshNotchVisibility()
        }
    }

    private func bindStatusBarUpdates() {
        let model = QuotaDeckAppModel.shared
        model.$displayMode
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateStatusButton()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                    self?.refreshNotchVisibility()
                }
            }
            .store(in: &cancellables)

        model.coordinator.$telemetry
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateStatusButton()
            }
            .store(in: &cancellables)
    }

    @objc private func toggleStatusPopover(_ sender: Any?) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            popover?.performClose(nil)
            showDashboardWindow()
            return
        }
        guard let pop = popover, let button = statusItem?.button else {
            showDashboardWindow()
            return
        }
        if pop.isShown {
            pop.performClose(sender)
        } else {
            DeckFont.ensureRegistered()
            pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func updateStatusButton() {
        guard let button = statusItem?.button else { return }
        let model = QuotaDeckAppModel.shared
        let telemetry = model.coordinator.telemetry
        let focus = telemetry.antigravity.primaryWindow != nil
            ? telemetry.antigravity
            : (telemetry.allProviders.first(where: { $0.primaryWindow != nil }) ?? telemetry.antigravity)

        let weeklyPct = focus.primaryWindow?.projectedRemainingPercent() ?? 100
        let fiveHourPct = focus.secondaryWindow?.projectedRemainingPercent()

        button.image = Self.dualRingTemplateIcon(weeklyPercent: weeklyPct, fiveHourPercent: fiveHourPct)

        switch model.displayMode {
        case .ringOnly:
            button.title = ""
            button.attributedTitle = NSAttributedString(string: "")
            button.imagePosition = .imageOnly
        case .percent:
            let text = " \(Int(round(weeklyPct)))%"
            button.attributedTitle = NSAttributedString(
                string: text,
                attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium),
                ]
            )
            button.imagePosition = .imageLeading
        case .cost:
            let text = " \(DeckFormat.usd(telemetry.totalTodayEstimatedUsd))"
            button.attributedTitle = NSAttributedString(
                string: text,
                attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium),
                ]
            )
            button.imagePosition = .imageLeading
        }
    }

    func refreshNotchVisibility() {
        let model = QuotaDeckAppModel.shared
        guard let button = statusItem?.button,
              let itemWindow = button.window,
              let screen = itemWindow.screen ?? NSScreen.main,
              let rightArea = screen.auxiliaryTopRightArea else {
            NSLog("QuotaDeck statusItem window unavailable")
            model.isMenuBarCrowdedBehindNotch = false
            return
        }
        let frame = itemWindow.frame
        let crowded = !itemWindow.isVisible || frame.width < 2 || frame.minX < (rightArea.minX - 4)
        NSLog(
            "QuotaDeck statusItem frame=(%.1f, %.1f, %.1f, %.1f) visible=%@ auxRight=(%.1f..%.1f) crowded=%@",
            frame.minX, frame.minY, frame.width, frame.height,
            itemWindow.isVisible ? "true" : "false",
            rightArea.minX, rightArea.maxX,
            crowded ? "true" : "false"
        )
        model.isMenuBarCrowdedBehindNotch = crowded
    }

    /// Crisp 2x Retina template NSImage (drawn in pure black alpha mask as required by AppKit template images).
    private static func dualRingTemplateIcon(weeklyPercent: Double, fiveHourPercent: Double?) -> NSImage {
        let ptSize: CGFloat = 18
        let pxSize = 36
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pxSize,
            pixelsHigh: pxSize,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        rep.size = NSSize(width: ptSize, height: ptSize)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let center = NSPoint(x: ptSize / 2, y: ptSize / 2)
        let outerR: CGFloat = 6.9
        let innerR: CGFloat = 3.85

        // Outer Weekly track & arc
        let outerTrack = NSBezierPath()
        outerTrack.lineWidth = 1.9
        outerTrack.appendArc(withCenter: center, radius: outerR, startAngle: 0, endAngle: 360)
        NSColor.black.withAlphaComponent(0.28).setStroke()
        outerTrack.stroke()

        let clampedOuter = max(0.05, min(1.0, weeklyPercent / 100.0))
        let outerArc = NSBezierPath()
        outerArc.lineWidth = 2.1
        outerArc.lineCapStyle = .round
        outerArc.appendArc(
            withCenter: center,
            radius: outerR,
            startAngle: 90,
            endAngle: 90 - CGFloat(clampedOuter) * 360,
            clockwise: true
        )
        NSColor.black.setStroke()
        outerArc.stroke()

        // Inner 5h track & arc
        let innerTrack = NSBezierPath()
        innerTrack.lineWidth = 1.45
        innerTrack.appendArc(withCenter: center, radius: innerR, startAngle: 0, endAngle: 360)
        NSColor.black.withAlphaComponent(0.22).setStroke()
        innerTrack.stroke()

        if let five = fiveHourPercent {
            let clampedInner = max(0.05, min(1.0, five / 100.0))
            let innerArc = NSBezierPath()
            innerArc.lineWidth = 1.6
            innerArc.lineCapStyle = .round
            innerArc.appendArc(
                withCenter: center,
                radius: innerR,
                startAngle: 90,
                endAngle: 90 - CGFloat(clampedInner) * 360,
                clockwise: true
            )
            NSColor.black.setStroke()
            innerArc.stroke()
        } else {
            let dot = NSBezierPath(ovalIn: NSRect(x: center.x - 1.35, y: center.y - 1.35, width: 2.7, height: 2.7))
            NSColor.black.setFill()
            dot.fill()
        }
        NSGraphicsContext.restoreGraphicsState()

        let img = NSImage(size: NSSize(width: ptSize, height: ptSize))
        img.addRepresentation(rep)
        img.isTemplate = true
        return img
    }

    // MARK: - Standalone Cockpit Window

    func showDashboardWindow() {
        let model = QuotaDeckAppModel.shared
        refreshNotchVisibility()
        NSApp.setActivationPolicy(.regular)

        if let win = dashboardWindow {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let rootView = StandaloneDashboardHostView(model: model)
        let hosting = NSHostingController(rootView: rootView)
        let win = NSWindow(contentViewController: hosting)
        win.title = "Quota Deck"
        win.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.backgroundColor = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(srgbRed: 0.075, green: 0.075, blue: 0.078, alpha: 1)
                : NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1)
        }
        win.isMovableByWindowBackground = true
        win.isReleasedWhenClosed = false
        win.minSize = NSSize(width: 460, height: 680)
        win.maxSize = NSSize(width: 760, height: 920)
        win.setContentSize(NSSize(width: 548, height: 748))
        win.delegate = self
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        dashboardWindow = win
    }
}

private struct PopoverDashboardHostView: View {
    @ObservedObject var model: QuotaDeckAppModel
    var onOpenStandaloneWindow: () -> Void

    var body: some View {
        MenuBarDashboardView(
            coordinator: model.coordinator,
            displayMode: $model.displayMode,
            isStandaloneWindow: false,
            isNotchCrowded: model.isMenuBarCrowdedBehindNotch,
            onOpenStandaloneWindow: onOpenStandaloneWindow
        )
        .frame(width: 436)
        .onAppear { DeckFont.ensureRegistered() }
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
        .frame(minWidth: 460, idealWidth: 548, minHeight: 680, idealHeight: 748)
        .onAppear {
            DeckFont.ensureRegistered()
        }
    }
}

@main
struct QuotaDeckApp: App {
    @NSApplicationDelegateAdaptor(QuotaDeckAppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}
