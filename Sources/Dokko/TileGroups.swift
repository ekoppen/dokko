import SwiftUI
import AppKit

/// A group tile: a click opens a panel with the tiles whose `parent` is this group.
final class TileGroupPopup {
    static let shared = TileGroupPopup()
    static let maxRow = 4           // tile units per row
    static let pad: CGFloat = 12

    private var panel: PopupPanel?
    private var groupID: UUID?
    private var monitors: [Any] = []
    private var lastClosed: (id: UUID, at: Date)?

    func toggle(_ group: TileConfig, from tile: NSRect? = nil) {
        if groupID == group.id, panel != nil { close(); return }
        // The click outside that closed this group must not reopen it right away.
        if let last = lastClosed, last.id == group.id, Date().timeIntervalSince(last.at) < 0.4 { return }
        close()

        let store = TileStore.shared
        let main = ThemeStore.shared.theme
        let theme = store.sideTheme(group.side, main: main)
        let kids = store.children(of: group.id)
        let size = CGFloat(main.iconSize)
        let spacing = CGFloat(theme.spacing)
        let rows = Self.rows(kids)
        let rowWidth = rows.map { r in r.reduce(CGFloat(0)) { $0 + CGFloat($1.span) * (size + spacing) } - spacing }
        let w = max(rowWidth.max() ?? size, size) + Self.pad * 2
        let h = CGFloat(max(rows.count, 1)) * (size + spacing) - spacing + Self.pad * 2 + 22

        let view = TileGroupView(title: group.title, rows: rows, theme: theme, size: size)
        let p = PopupPanel(contentRect: NSRect(x: 0, y: 0, width: w, height: h),
                           styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .popUpMenu
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        p.contentView = NSHostingView(rootView: view)

        var o: NSPoint
        if let tile {
            // Right above the group tile, its tiles in line with it: from the left edge of a left-side
            // tile, from the right edge of a right-side one. Only the padding may go past the screen edge,
            // so tiles at the screen edge stay in line.
            o = NSPoint(x: group.side == .left ? tile.minX - Self.pad : tile.maxX + Self.pad - w, y: tile.maxY + 8)
            if let s = NSScreen.screens.first?.frame {
                o.x = min(max(o.x, s.minX - Self.pad), s.maxX - w + Self.pad)
                o.y = min(o.y, s.maxY - h - 8)
            }
        } else {
            // From a hotkey: at the mouse.
            let m = NSEvent.mouseLocation
            o = NSPoint(x: m.x - w / 2, y: m.y + size * 0.6 + 8)
            if let s = NSScreen.screens.first?.visibleFrame {
                o.x = min(max(o.x, s.minX + 8), s.maxX - w - 8)
                o.y = min(o.y, s.maxY - h - 8)
            }
        }
        p.setFrameOrigin(o)
        p.orderFrontRegardless()
        panel = p
        groupID = group.id

        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown],
                                                     handler: { [weak self] _ in self?.close() }) {
            monitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown],
                                                    handler: { [weak self] e in
            if let self, e.window !== self.panel { self.close() }
            return e
        }) {
            monitors.append(l)
        }
    }

    func close() {
        for m in monitors { NSEvent.removeMonitor(m) }
        monitors = []
        if let id = groupID { lastClosed = (id, Date()) }
        panel?.orderOut(nil)
        panel = nil
        groupID = nil
    }

    /// Splits tiles into rows of at most `maxRow` tile units (a wide tile counts for its span).
    static func rows(_ tiles: [TileConfig]) -> [[TileConfig]] {
        var rows: [[TileConfig]] = []
        var cur: [TileConfig] = []
        var used = 0
        for t in tiles {
            if used + t.span > maxRow, !cur.isEmpty { rows.append(cur); cur = []; used = 0 }
            cur.append(t)
            used += t.span
        }
        if !cur.isEmpty { rows.append(cur) }
        return rows
    }
}

struct TileGroupView: View {
    let title: String
    let rows: [[TileConfig]]
    let theme: DockTheme
    let size: CGFloat

    var body: some View {
        VStack(spacing: CGFloat(theme.spacing)) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(theme.effectivePalette.fg.color.opacity(0.85))
                .frame(height: 22 - CGFloat(theme.spacing))
            if rows.isEmpty {
                Text("Empty group")
                    .font(.system(size: 11))
                    .foregroundColor(theme.effectivePalette.fg.color.opacity(0.6))
                    .frame(height: size)
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: CGFloat(theme.spacing)) {
                    ForEach(row) { t in TileView(tile: t, theme: theme, size: size) }
                }
            }
        }
        .padding(TileGroupPopup.pad)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DockBackground(theme: theme))
    }
}

#if DEBUG
enum TileGroupsSelfTest {
    static func run() {
        func t(_ span: Int) -> TileConfig { var c = TileConfig(); c.span = span; return c }
        assert(TileGroupPopup.rows([]).isEmpty)
        assert(TileGroupPopup.rows((0..<5).map { _ in t(1) }).map(\.count) == [4, 1])
        assert(TileGroupPopup.rows([t(3), t(2), t(1), t(6)]).map(\.count) == [1, 2, 1])
        print("tile groups selftest ok")
    }
}
#endif
