import AppKit
import SwiftUI
import Combine

/// Manages the floating dock window at the bottom of the screen.
final class DockWindowController {
    static let shared = DockWindowController()

    private var panel: NSPanel?
    private var bag = Set<AnyCancellable>()
    private var systemDockHidden = false
    private var mouseMonitor: Any?
    private var localMonitor: Any?
    private var scrollMonitor: Any?
    private var hoverTimer: Timer?
    private var edgePanels: [TileSide: NSPanel] = [:]
    private var panelHidden = false

    // Smart hide
    private var wantsHidden = false
    private var revealed = false
    private var fullScreenHidden = false
    // Compact laptop mode with a dock that can be brought in (edge or hotkey).
    private var compactHidden = false
    /// Shown by the hotkey: stays until the pointer has been over the dock and leaves, or the hotkey again.
    private var pinned = false

    private let store = ThemeStore.shared
    private let model = DockModel.shared

    var panelFrame: NSRect? { panel?.frame }

    func start() {
        store.objectWillChange
            .merge(with: model.objectWillChange)
            .merge(with: TileStore.shared.objectWillChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.apply() }
            .store(in: &bag)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.reposition() }
            .store(in: &bag)

        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            self?.mouseMoved()
        }
        // While the window accepts mouse events, they arrive via the local monitor.
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            self?.mouseMoved()
            return event
        }

        // Horizontal scrolling when the dock has a fixed width.
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            self?.scrolled(event)
            return event
        }

        apply()
    }

    private func scrolled(_ e: NSEvent) {
        guard let panel, e.window === panel else { return }
        let t = store.layoutTheme
        guard DockLayout.fixedWidth(t) != nil else { return }
        let maxS = DockLayout.maxScroll(t, count: model.items.count)
        guard maxS > 0 else { return }
        let d = abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) ? e.scrollingDeltaX : e.scrollingDeltaY
        let step = d * (e.hasPreciseScrollingDeltas ? 1 : 8)
        let cur = min(max(DockHover.shared.scroll, 0), maxS)
        DockHover.shared.scroll = min(max(cur - step, 0), maxS)
    }

    /// Applies the current settings to the window and the system Dock.
    func apply() {
        if store.dockEnabled && LaptopMode.shared.active && !LaptopMode.shared.canReveal {
            // Compact laptop mode: Dokko stays in charge (macOS Dock hidden), but shows no dock.
            if !systemDockHidden {
                systemDockHidden = true
                SystemDock.hide()
            }
            panel?.orderOut(nil)
            for p in edgePanels.values { p.orderOut(nil) }
        } else if store.dockEnabled {
            let compact = LaptopMode.shared.active
            if compact != compactHidden {
                compactHidden = compact
                revealed = false
                pinned = false
            }
            if panel == nil { createPanel() }
            if !systemDockHidden {
                systemDockHidden = true
                SystemDock.hide()
            }
            panel?.orderFrontRegardless()
            reposition()
            updateVisibility()
        } else {
            wantsHidden = false
            revealed = false
            fullScreenHidden = false
            panel?.alphaValue = 1
            panel?.orderOut(nil)
            for p in edgePanels.values { p.orderOut(nil) }
            if systemDockHidden {
                systemDockHidden = false
                SystemDock.restore()
            }
        }
    }

    /// The compact-mode dock hotkey: show the dock, or hide it again.
    func toggleCompactDock() {
        guard compactHidden else { return }
        revealed.toggle()
        pinned = revealed
        updateVisibility()
    }

    func restoreNow() {
        store.dockEnabled = false
        systemDockHidden = false
        SystemDock.restore()
    }

    // MARK: Smart hide

    func setWantsHidden(_ v: Bool) {
        guard wantsHidden != v else { return }
        wantsHidden = v
        if !v { revealed = false }
        updateVisibility()
    }

    func setFullScreenHidden(_ v: Bool) {
        guard fullScreenHidden != v else { return }
        fullScreenHidden = v
        updateVisibility()
    }

    private func updateVisibility() {
        guard let panel else { return }
        let hide = fullScreenHidden || ((wantsHidden || compactHidden) && !revealed)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = store.theme.fadeDuration
            panel.animator().alphaValue = hide ? 0 : 1
            for p in edgePanels.values { p.animator().alphaValue = hide ? 0 : 1 }
        }
        panelHidden = hide
        refreshHitTest()
    }

    /// The window is larger than the visible dock (room for magnification, labels, shadow).
    /// The window only catches mouse events on the dock itself; above it, everything passes through to the apps below.
    private func refreshHitTest() {
        refreshEdgeHitTest()
        guard let panel else { return }
        let t = store.layoutTheme
        let win = panel.frame
        let dockSize = DockLayout.panelSize(theme: t, count: model.items.count)
        // Work in dock space: a horizontal dock of dockSize, x along the dock, y up from the edge.
        let f = NSRect(origin: .zero, size: dockSize)
        let loc = t.edge.toDock(CGPoint(x: NSEvent.mouseLocation.x - win.minX, y: NSEvent.mouseLocation.y - win.minY),
                                dock: dockSize)
        let hovering = DockHover.shared.mouse != nil

        let icon = CGFloat(t.iconSize)
        let mag = CGFloat(max(t.magnification, 1))
        let baseW = DockLayout.barWidth(t, count: model.items.count)
        let extraX = hovering ? icon * 0.5 + icon * (mag - 1) * 1.5 : 6
        let bottom = max(CGFloat(t.bottomMargin), 0)
        let barTop = bottom + DockLayout.barHeight(t)
        let top = barTop + (hovering ? DockLayout.overshoot(t) : 4)
        let yMin = hovering ? f.minY : f.minY + max(bottom - 4, 0)
        let rect = NSRect(x: f.midX - baseW / 2 - extraX, y: yMin,
                          width: baseW + extraX * 2, height: f.minY + top - yMin)

        // Sides with clickable tiles catch mouse events too.
        var inside = rect.contains(loc)
        if !inside, TileStore.shared.enabled, !t.edge.isVertical {
            let band = NSRect(x: f.minX, y: f.minY + max(bottom - 4, 0),
                              width: f.width, height: barTop - max(bottom - 4, 0) + 4)
            if band.contains(loc) {
                if loc.x < rect.minX, TileStore.shared.hasActions(on: .left) {
                    let w = TileStore.shared.sideWidth(.left, main: t)
                    inside = loc.x >= f.midX - baseW / 2 - TileStore.shared.gap(.left) - w - 4
                } else if loc.x > rect.maxX, TileStore.shared.hasActions(on: .right) {
                    let w = TileStore.shared.sideWidth(.right, main: t)
                    inside = loc.x <= f.midX + baseW / 2 + TileStore.shared.gap(.right) + w + 4
                }
            }
        }

        let ignore = panelHidden || !inside
        if panel.ignoresMouseEvents != ignore { panel.ignoresMouseEvents = ignore }

        // Hover position comes from the event monitors, not from the window's own mouse events:
        // those get lost while the window toggles ignoresMouseEvents and another app is active.
        let point: CGPoint? = ignore ? nil : loc
        if DockHover.shared.mouse != point { DockHover.shared.mouse = point }

        // macOS may not send mouse-moved events to an inactive app's own window,
        // so poll the mouse while it is over the dock.
        // ponytail: 60 Hz poll only while hovering; cheap enough, no tracking-area juggling.
        if point != nil, hoverTimer == nil {
            hoverTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                self?.mouseMoved()
            }
        } else if point == nil {
            hoverTimer?.invalidate()
            hoverTimer = nil
        }
    }

    private func mouseMoved() {
        refreshHitTest()
        guard wantsHidden || compactHidden, let panel, let screen = NSScreen.screens.first else { return }
        let loc = NSEvent.mouseLocation
        let f = panel.frame
        let s = screen.frame
        if pinned {
            if DockHover.shared.mouse != nil { pinned = false }   // been over the dock: leaving hides it again
        } else if !revealed {
            guard !compactHidden || wantsHidden || LaptopMode.shared.revealAtEdge else { return }
            // Mouse pushed against the screen edge the dock sits at.
            let atEdge: Bool
            switch store.theme.edge {
            case .bottom: atEdge = loc.y <= s.minY + 2 && loc.x >= f.minX && loc.x <= f.maxX
            case .left: atEdge = loc.x <= s.minX + 2 && loc.y >= f.minY && loc.y <= f.maxY
            case .right: atEdge = loc.x >= s.maxX - 2 && loc.y >= f.minY && loc.y <= f.maxY
            }
            if atEdge {
                revealed = true
                updateVisibility()
            }
        } else if (store.theme.edge == .bottom && loc.y > f.maxY + 10)
                    || (store.theme.edge == .left && loc.x > f.maxX + 10)
                    || (store.theme.edge == .right && loc.x < f.minX - 10) {
            revealed = false
            updateVisibility()
        }
    }

    // MARK: Window

    private func createPanel() {
        let p = NSPanel(contentRect: .zero,
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        p.isMovableByWindowBackground = false
        p.acceptsMouseMovedEvents = true
        p.contentView = NSHostingView(rootView: DockRoot(store: store, model: model))
        panel = p
    }

    private func reposition() {
        guard let panel, let screen = NSScreen.screens.first else { return }
        let t = store.layoutTheme
        let size = t.edge.windowSize(DockLayout.panelSize(theme: t, count: model.items.count))
        let s = screen.frame
        let below = min(CGFloat(t.bottomMargin), 0)   // negative margin: partly past the screen edge
        let along = CGFloat(t.offsetX)   // vertical docks are centered below the menu bar
        let frame: NSRect
        switch t.edge {
        case .bottom:
            frame = NSRect(x: s.midX - size.width / 2 + along, y: s.minY + below, width: size.width, height: size.height)
        case .left:
            frame = NSRect(x: s.minX + below, y: screen.visibleFrame.midY - size.height / 2 - along, width: size.width, height: size.height)
        case .right:
            frame = NSRect(x: s.maxX - size.width - below, y: screen.visibleFrame.midY - size.height / 2 - along,
                           width: size.width, height: size.height)
        }
        panel.setFrame(frame, display: true)
        syncEdgePanels()
    }

    // MARK: Tiles at the screen edge

    private func makeEdgePanel(_ side: TileSide) -> NSPanel {
        let p = NSPanel(contentRect: .zero,
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        p.isMovableByWindowBackground = false
        p.ignoresMouseEvents = true
        p.alphaValue = panelHidden ? 0 : 1
        p.contentView = NSHostingView(rootView: EdgeTilesView(side: side))
        return p
    }

    /// Creates, moves or hides the windows for tiles at the screen edge.
    private func syncEdgePanels() {
        guard let screen = NSScreen.screens.first else { return }
        let t = store.theme
        for side in TileSide.allCases {
            let w = TileStore.shared.sideWidth(side, main: t, edge: true)
            // Compact mode: they come and go with the dock (alpha in updateVisibility); without a way to
            // bring the dock in, apply() keeps them out.
            guard store.dockEnabled, w > 0 else {
                edgePanels[side]?.orderOut(nil)
                continue
            }
            let p = edgePanels[side] ?? makeEdgePanel(side)
            edgePanels[side] = p
            let size = EdgeLayout.panelSize(side, t, barWidth: w)
            let x = side == .left ? screen.frame.minX : screen.frame.maxX - size.width
            p.setFrame(NSRect(x: x, y: screen.frame.minY + min(CGFloat(t.bottomMargin), 0),
                              width: size.width, height: size.height), display: true)
            p.orderFrontRegardless()
        }
    }

    /// Edge tiles only catch mouse events over a tile with an action.
    private func refreshEdgeHitTest() {
        guard !edgePanels.isEmpty, let screen = NSScreen.screens.first else { return }
        let t = store.theme
        let loc = NSEvent.mouseLocation
        for (side, p) in edgePanels {
            let w = TileStore.shared.sideWidth(side, main: t, edge: true)
            let r = EdgeLayout.barRect(side, theme: t, barWidth: w, screen: screen).insetBy(dx: -4, dy: -4)
            let ignore = panelHidden || !TileStore.shared.hasActions(on: side, edge: true) || !r.contains(loc)
            if p.ignoresMouseEvents != ignore { p.ignoresMouseEvents = ignore }
        }
    }
}
