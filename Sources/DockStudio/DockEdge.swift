import SwiftUI
import AppKit

// MARK: Dock at the bottom, left or right edge
//
// The dock is always laid out as a horizontal dock ("dock space": x along the dock, y up from
// the screen edge). A vertical dock is that same view turned 90°, with icons and labels turned
// back. Everything else (magnification, background shape, scrolling) just works in dock space.

enum DockEdge: String, Codable, CaseIterable, Identifiable {
    case bottom, left, right

    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var isVertical: Bool { self != .bottom }

    /// Turn of the dock view: the bottom of the dock faces the screen edge.
    var degrees: Double {
        switch self {
        case .bottom: return 0
        case .left: return 90     // clockwise: bottom -> left, x runs top to bottom
        case .right: return -90   // counterclockwise: bottom -> right, x runs bottom to top
        }
    }

    /// Window size for a dock-space size.
    func windowSize(_ s: CGSize) -> CGSize { isVertical ? CGSize(width: s.height, height: s.width) : s }

    /// Window point (origin bottom-left) -> dock-space point (x along the dock, y up from the edge).
    func toDock(_ p: CGPoint, dock s: CGSize) -> CGPoint {
        switch self {
        case .bottom: return p
        case .left: return CGPoint(x: s.width - p.y, y: p.x)
        case .right: return CGPoint(x: p.y, y: s.height - p.x)
        }
    }

    /// Dock-space point -> window point (origin bottom-left).
    func toWindow(_ d: CGPoint, dock s: CGSize) -> CGPoint {
        switch self {
        case .bottom: return d
        case .left: return CGPoint(x: d.y, y: s.width - d.x)
        case .right: return CGPoint(x: s.height - d.y, y: d.x)
        }
    }
}

/// Root view of the dock window: the dock, turned for a vertical edge.
struct DockRoot: View {
    @ObservedObject var store: ThemeStore
    @ObservedObject var model: DockModel

    var body: some View {
        let t = store.layoutTheme
        let size = DockLayout.panelSize(theme: t, count: model.items.count)
        let win = t.edge.windowSize(size)
        DockView(store: store, model: model)
            .frame(width: size.width, height: size.height)
            .rotationEffect(.degrees(t.edge.degrees))
            .frame(width: win.width, height: win.height)
    }
}

extension DockLayout {
    /// The theme as the dock is laid out: a vertical dock stays between the menu bar and the
    /// bottom of the screen. Too long? The icons shrink (like the real Dock); a fixed length is capped.
    static func fitted(_ t: DockTheme, count: Int) -> DockTheme {
        guard t.edge.isVertical, let screen = NSScreen.screens.first?.visibleFrame else { return t }
        var t = t
        let room = screen.height - 16
        if t.fixedWidth > 0 {
            t.fixedWidth = min(t.fixedWidth, Double(room))
            return t
        }
        let n = CGFloat(max(count, 1))
        let natural = barWidth(t, count: count)
        guard natural > room else { return t }
        let fixed = CGFloat(t.paddingLeft + t.paddingRight) + (n - 1) * CGFloat(t.spacing)
        t.iconSize = max(Double((room - fixed) / n), 16)
        return t
    }
}

extension ThemeStore {
    /// The selected theme, fitted to the screen (use for dock layout).
    var layoutTheme: DockTheme { DockLayout.fitted(theme, count: DockModel.shared.items.count) }
}
