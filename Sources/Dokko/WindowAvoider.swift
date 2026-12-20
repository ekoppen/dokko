import AppKit
import ApplicationServices

enum WindowMode: String, Codable, CaseIterable, Identifiable {
    case none, reserve, smartHide

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "Overlap"
        case .reserve: return "Make room"
        case .smartHide: return "Hide when covered"
        }
    }
}

/// Watches other apps' windows via the Accessibility API.
/// - reserve: windows are shrunk/moved up so they stay clear of the dock.
/// - smartHide: reports whether a window overlaps the dock.
final class WindowAvoider {
    static let shared = WindowAvoider()

    private var timer: Timer?
    private let queue = DispatchQueue(label: "dokko.windowavoider", qos: .utility)
    private var busy = false
    private static var didPrompt = false

    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        // Dokko is ad-hoc signed: after an update or macOS upgrade the old Accessibility entry no longer
        // matches, the switch looks on but does nothing, and macOS won't prompt again while it exists.
        // Remove that stale entry first so the prompt (and a fresh entry in the list) appears.
        if !AXIsProcessTrusted(), let id = Bundle.main.bundleIdentifier {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            p.arguments = ["reset", "Accessibility", id]
            try? p.run()
            p.waitUntilExit()
        }
        let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }

    static func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func start() {
        guard timer == nil else { return }
        // Check right away on a Space switch (e.g. to a full-screen app).
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.tick() }
        timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    // MARK: Tick (main thread)

    private func tick() {
        let store = ThemeStore.shared
        let controller = DockWindowController.shared
        let mode = store.windowMode

        guard store.dockEnabled, !LaptopMode.shared.active else {
            controller.setWantsHidden(false)
            controller.setFullScreenHidden(false)
            return
        }
        // Full-screen detection without Accessibility: a window covering the whole screen.
        let coverFull = NSScreen.screens.first.map { Self.fullScreenWindowCovers($0) } ?? false
        if !AXIsProcessTrusted() {
            controller.setFullScreenHidden(coverFull)
            if !Self.didPrompt {
                Self.didPrompt = true
                Self.requestTrust()
            }
            return
        }
        // Don't interfere while the user drags or resizes a window.
        guard !busy, NSEvent.pressedMouseButtons & 1 == 0,
              let screen = NSScreen.screens.first else {
            controller.setFullScreenHidden(coverFull)
            return
        }

        let t = store.layoutTheme
        let count = DockModel.shared.items.count
        let barH = DockLayout.barHeight(t) + DockLayout.backgroundRise(t)   // windows stay clear of the background too
        let barW = DockLayout.barWidth(t, count: count)
        let H = screen.frame.height
        let W = screen.frame.width

        let dockTopAppKit = screen.frame.minY + CGFloat(t.bottomMargin) + barH
        let limitY = H - (dockTopAppKit + 6)                 // AX coordinates (y down)
        let menuTop = H - screen.visibleFrame.maxY
        // Tile docks next to the main dock count too.
        let sideL = TileStore.shared.sideWidth(.left, main: t)
        let sideR = TileStore.shared.sideWidth(.right, main: t)
        let extL = sideL > 0 ? sideL + TileStore.shared.gap(.left) : 0
        let extR = sideR > 0 ? sideR + TileStore.shared.gap(.right) : 0
        var barRect = CGRect(x: screen.frame.midX - barW / 2 + CGFloat(t.offsetX) - extL,
                             y: H - dockTopAppKit,
                             width: barW + extL + extR, height: barH)
        // Vertical dock: the strip along the left or right edge (AX coordinates, y down).
        let edge = t.edge
        let thick = CGFloat(t.bottomMargin) + barH
        if edge.isVertical {
            barRect = CGRect(x: edge == .left ? 0 : W - thick, y: H / 2 + CGFloat(t.offsetX) - barW / 2,
                             width: thick, height: barW)
        }
        let limitX = edge == .left ? thick + 6 : W - thick - 6
        let screenRect = CGRect(x: 0, y: 0, width: W, height: H)

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let pids = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != ownPID }
            .map { $0.processIdentifier }

        busy = true
        queue.async { [weak self] in
            guard let self else { return }
            var overlap = false
            if mode != .none {
                for pid in pids {
                    if self.process(pid: pid, mode: mode, limitY: limitY, menuTop: menuTop,
                                    barRect: barRect, screenRect: screenRect, edge: edge, limitX: limitX) {
                        overlap = true
                    }
                }
            }
            var fullscreen = false
            if let frontPID, frontPID != ownPID {
                fullscreen = self.focusedWindowIsFullScreen(pid: frontPID)
            }
            DispatchQueue.main.async {
                self.busy = false
                controller.setWantsHidden(mode == .smartHide && overlap)
                controller.setFullScreenHidden(fullscreen || coverFull)
            }
        }
    }

    // MARK: Per app (background thread)

    /// Returns true if a window of this app overlaps the dock.
    private func process(pid: pid_t, mode: WindowMode, limitY: CGFloat, menuTop: CGFloat,
                         barRect: CGRect, screenRect: CGRect, edge: DockEdge, limitX: CGFloat) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        guard let winsRef = copy(app, kAXWindowsAttribute),
              let windows = winsRef as? [AXUIElement] else { return false }

        var overlapping = false

        for w in windows {
            AXUIElementSetMessagingTimeout(w, 0.15)
            guard (copy(w, kAXSubroleAttribute) as? String) == (kAXStandardWindowSubrole as String),
                  !(bool(w, kAXMinimizedAttribute)),
                  !(bool(w, "AXFullScreen")),
                  let pos = cgPoint(copy(w, kAXPositionAttribute)),
                  let size = cgSize(copy(w, kAXSizeAttribute)) else { continue }

            let frame = CGRect(origin: pos, size: size)
            guard screenRect.contains(CGPoint(x: frame.midX, y: frame.midY)) else { continue }

            if frame.intersects(barRect) { overlapping = true }

            if mode == .reserve, edge.isVertical {
                keepClear(w, frame: frame, edge: edge, limitX: limitX, screenWidth: screenRect.width)
                continue
            }

            guard mode == .reserve, frame.maxY > limitY + 1 else { continue }

            let avail = limitY - menuTop
            var settable: DarwinBoolean = false
            AXUIElementIsAttributeSettable(w, kAXSizeAttribute as CFString, &settable)

            if size.height > avail, settable.boolValue {
                var newSize = CGSize(width: size.width, height: avail)
                if let v = AXValueCreate(.cgSize, &newSize) {
                    AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, v)
                }
                var newPos = CGPoint(x: pos.x, y: menuTop)
                if let v = AXValueCreate(.cgPoint, &newPos) {
                    AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, v)
                }
            } else {
                var newPos = CGPoint(x: pos.x, y: max(menuTop, limitY - size.height))
                if let v = AXValueCreate(.cgPoint, &newPos) {
                    AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, v)
                }
            }
        }
        return overlapping
    }

    /// Vertical dock: moves (or narrows) a window so it stays clear of the left or right strip.
    private func keepClear(_ w: AXUIElement, frame: CGRect, edge: DockEdge, limitX: CGFloat, screenWidth: CGFloat) {
        let avail = edge == .left ? screenWidth - limitX : limitX
        let tooWide = frame.width > avail
        if edge == .left ? frame.minX >= limitX - 1 : frame.maxX <= limitX + 1 { return }
        if tooWide {
            var settable: DarwinBoolean = false
            AXUIElementIsAttributeSettable(w, kAXSizeAttribute as CFString, &settable)
            if settable.boolValue {
                var newSize = CGSize(width: avail, height: frame.height)
                if let v = AXValueCreate(.cgSize, &newSize) {
                    AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, v)
                }
            }
        }
        let width = min(frame.width, avail)
        var newPos = CGPoint(x: edge == .left ? limitX : limitX - width, y: frame.minY)
        if let v = AXValueCreate(.cgPoint, &newPos) {
            AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, v)
        }
    }

    /// True if a visible window of another app covers the whole screen (including the menu bar):
    /// full-screen apps, games and video players. Works without Accessibility.
    private static func fullScreenWindowCovers(_ screen: NSScreen) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return false }
        let own = ProcessInfo.processInfo.processIdentifier
        let W = screen.frame.width, H = screen.frame.height
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  (w[kCGWindowOwnerPID as String] as? Int32) != own,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.5,
                  let dict = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: dict) else { continue }
            if r.minX <= 1, r.minY <= 1, r.width >= W - 1, r.height >= H - 40 { return true }
        }
        return false
    }

    /// Is this app's focused window in full screen?
    private func focusedWindowIsFullScreen(pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        guard let f = copy(app, kAXFocusedWindowAttribute),
              CFGetTypeID(f) == AXUIElementGetTypeID() else { return false }
        return bool(f as! AXUIElement, "AXFullScreen")
    }

    // MARK: AX helpers

    private func copy(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
        var r: CFTypeRef?
        return AXUIElementCopyAttributeValue(el, name as CFString, &r) == .success ? r : nil
    }

    private func bool(_ el: AXUIElement, _ name: String) -> Bool {
        (copy(el, name) as? Bool) ?? false
    }

    private func cgPoint(_ v: CFTypeRef?) -> CGPoint? {
        guard let v, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero
        return AXValueGetValue(v as! AXValue, .cgPoint, &p) ? p : nil
    }

    private func cgSize(_ v: CFTypeRef?) -> CGSize? {
        guard let v, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var s = CGSize.zero
        return AXValueGetValue(v as! AXValue, .cgSize, &s) ? s : nil
    }
}
