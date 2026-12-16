import SwiftUI
import UniformTypeIdentifiers
import AppKit

/// Blur background (like the real Dock).
struct VisualEffectBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

// MARK: Mouse tracking

/// Mouse position inside the dock window (nil = outside).
final class DockHover: ObservableObject {
    static let shared = DockHover()
    @Published var mouse: CGPoint?
    /// Horizontal scroll offset of the dock when it has a fixed width.
    @Published var scroll: CGFloat = 0
}

// MARK: Layout

enum DockLayout {
    static let dotArea: CGFloat = 8
    /// Room beside a vertical dock for the name label (labels are wider than tall).
    static let labelRoomVertical: CGFloat = 220

    /// Height of the dock bar alone (without room for magnification/shadow).
    static func barHeight(_ t: DockTheme) -> CGFloat {
        CGFloat(t.iconSize) + dotArea + CGFloat(t.paddingTop + t.paddingBottom)
    }

    /// Width of the bar without magnification.
    static func barWidth(_ t: DockTheme, count: Int) -> CGFloat {
        barWidth(t, scales: [CGFloat](repeating: 1, count: max(count, 1)))
    }

    /// Fixed width of the bar, or nil if the width follows the content.
    static func fixedWidth(_ t: DockTheme) -> CGFloat? {
        t.fixedWidth >= 100 ? CGFloat(t.fixedWidth) : nil
    }

    /// Width of just the icons and gaps (without padding).
    static func contentWidth(_ t: DockTheme, scales: [CGFloat]) -> CGFloat {
        let icon = CGFloat(t.iconSize)
        return scales.reduce(0) { $0 + icon * $1 } + max(CGFloat(scales.count) - 1, 0) * CGFloat(t.spacing)
    }

    /// Visible width for icons when the width is fixed.
    static func viewport(_ t: DockTheme) -> CGFloat? {
        fixedWidth(t).map { max($0 - CGFloat(t.paddingLeft + t.paddingRight), 1) }
    }

    /// How far the content can scroll at most.
    static func maxScroll(_ t: DockTheme, count: Int) -> CGFloat {
        guard let vp = viewport(t) else { return 0 }
        let rest = [CGFloat](repeating: 1, count: max(count, 1))
        return max(0, contentWidth(t, scales: rest) - vp)
    }

    /// x of the first icon (left edge) in window coordinates, taking scrolling into account.
    static func contentStart(_ t: DockTheme, scales: [CGFloat], panelWidth W: CGFloat, scroll: CGFloat,
                             mouseX: CGFloat? = nil) -> CGFloat {
        if let f = fixedWidth(t), let vp = viewport(t) {
            let left = (W - f) / 2 + CGFloat(t.paddingLeft)
            let content = contentWidth(t, scales: scales)
            if content <= vp { return left + (vp - content) / 2 }
            let s = min(max(scroll, 0), maxScroll(t, count: scales.count))
            let start = left - s
            guard let mx = mouseX else { return start }
            // Scrolling row: keep the point under the mouse in place. Growth left of the mouse
            // pushes the row left, growth to the right pushes it right (like the real Dock).
            let icon = CGFloat(t.iconSize), gap = CGFloat(t.spacing)
            var extraLeft: CGFloat = 0
            for (i, sc) in scales.enumerated() {
                let a = start + CGFloat(i) * (icon + gap)
                extraLeft += (sc - 1) * icon * min(max((mx - a) / icon, 0), 1)
            }
            return start - extraLeft
        }
        return (W - barWidth(t, scales: scales)) / 2 + CGFloat(t.paddingLeft)
    }

    /// Width of the bar for the given icon scales.
    static func barWidth(_ t: DockTheme, scales: [CGFloat]) -> CGFloat {
        if let f = fixedWidth(t) { return f }
        let icon = CGFloat(t.iconSize)
        let n = CGFloat(scales.count)
        return scales.reduce(0) { $0 + icon * $1 }
            + max(n - 1, 0) * CGFloat(t.spacing)
            + CGFloat(t.paddingLeft + t.paddingRight)
    }

    /// How far the background reaches above the bar (extra height and upward offset).
    static func backgroundRise(_ t: DockTheme) -> CGFloat {
        max(CGFloat(t.bgExtraHeight + t.bgOffsetY), 0)
    }

    /// How far an icon can stick out above the bar (magnification).
    static func overshoot(_ t: DockTheme) -> CGFloat {
        CGFloat(t.iconSize) * CGFloat(max(t.magnification - 1, 0))
    }

    /// Size of the whole dock window (incl. room for magnification, bouncing, labels and shadow).
    static func panelSize(theme t: DockTheme, count: Int) -> CGSize {
        let n = CGFloat(max(count, 1))
        let icon = CGFloat(t.iconSize)
        let extra = overshoot(t)
        let barW = barWidth(t, count: count)
        let width = barW + extra * min(n, CGFloat(t.magnificationRange) * 2.5 + 1)
            + CGFloat(t.shadowRadius) * 2 + 40
            + (t.edge.isVertical ? 0 : 2 * TileStore.shared.sideExtent(main: t))   // ponytail: no tiles next to a vertical dock
            + max(CGFloat(t.bgExtraWidth), 0) + 2 * abs(CGFloat(t.bgOffsetX))
        let height = barHeight(t) + max(extra + icon * 0.35, backgroundRise(t)) + max(CGFloat(t.bottomMargin), 0)
            + CGFloat(t.shadowRadius) + 12 + (t.showLabels ? (t.edge.isVertical ? labelRoomVertical : 34) : 0)
        return CGSize(width: width, height: height)
    }

    /// Center x of each icon (the bar is centered in the window).
    static func centers(_ t: DockTheme, scales: [CGFloat], panelWidth: CGFloat, scroll: CGFloat = 0,
                        mouseX: CGFloat? = nil) -> [CGFloat] {
        let icon = CGFloat(t.iconSize)
        var x = contentStart(t, scales: scales, panelWidth: panelWidth, scroll: scroll, mouseX: mouseX)
        var out: [CGFloat] = []
        for s in scales {
            let w = icon * s
            out.append(x + w / 2)
            x += w + CGFloat(t.spacing)
        }
        return out
    }

    struct HoverResult {
        var scales: [CGFloat]
        var weights: [CGFloat]   // 0...1: how close the mouse is to each icon
        var active: Bool         // mouse is over the dock
    }

    /// Scale and weight per icon based on the mouse position (soft bell curve, like the real Dock).
    static func hover(theme t: DockTheme, count n: Int, panelWidth W: CGFloat, mouse: CGPoint?, scroll: CGFloat = 0) -> HoverResult {
        var s = [CGFloat](repeating: 1, count: n)
        var w = [CGFloat](repeating: 0, count: n)
        let inactive = HoverResult(scales: s, weights: w, active: false)
        guard n > 0, let m = mouse else { return inactive }

        let icon = CGFloat(t.iconSize)
        let mag = CGFloat(max(t.magnification, 1))
        let range = max(icon * CGFloat(t.magnificationRange), 1)
        let top = max(CGFloat(t.bottomMargin), 0) + barHeight(t) + icon * (mag - 1)

        let baseW = barWidth(t, scales: s)
        let margin = icon * 0.5 + icon * (mag - 1) * 1.5
        let left = (W - baseW) / 2 - margin
        let right = (W + baseW) / 2 + margin
        guard m.y <= top, m.x >= left, m.x <= right else { return inactive }

        // A few iterations: the bar gets wider, so the icons shift.
        for _ in 0..<3 {
            let cs = centers(t, scales: s, panelWidth: W, scroll: scroll, mouseX: m.x)
            w = cs.map { c in
                let d = Double((m.x - c) / range)
                return CGFloat(exp(-d * d))
            }
            s = w.map { 1 + (mag - 1) * $0 }
        }
        return HoverResult(scales: s, weights: w, active: true)
    }

    /// Which icon is under the mouse (for the label)?
    static func hoveredIndex(theme t: DockTheme, scales: [CGFloat], panelWidth: CGFloat, mouse: CGPoint?, scroll: CGFloat = 0) -> Int? {
        guard let m = mouse, !scales.isEmpty else { return nil }
        let icon = CGFloat(t.iconSize)
        let top = max(CGFloat(t.bottomMargin), 0) + barHeight(t) + overshoot(t)
        guard m.y <= top else { return nil }
        let cs = centers(t, scales: scales, panelWidth: panelWidth, scroll: scroll, mouseX: m.x)
        for (i, c) in cs.enumerated() {
            let w = icon * scales[i]
            if abs(m.x - c) <= (w + CGFloat(t.spacing)) / 2 { return i }
        }
        return nil
    }
}

// MARK: Views

/// Skew, 3D tilt and rotation of the dock background (the icons are not affected).
struct BackgroundShapeEffect: ViewModifier {
    let theme: DockTheme
    let height: CGFloat

    func body(content: Content) -> some View {
        let shear = CGFloat(tan(theme.bgSkew * .pi / 180))
        content
            // Shear around the vertical center, so top and bottom move in opposite directions.
            .transformEffect(CGAffineTransform(a: 1, b: 0, c: shear, d: 1, tx: -shear * height / 2, ty: 0))
            .rotation3DEffect(.degrees(theme.bgTilt), axis: (x: 1, y: 0, z: 0),
                              anchor: .bottom, perspective: 0.6)
            .rotationEffect(.degrees(theme.bgRotation))
    }
}

struct DockBackground: View {
    let theme: DockTheme

    var body: some View {
        let shape = theme.makeShape()
        ZStack {
            if theme.useBlur { VisualEffectBlur() }
            if theme.useGradient {
                LinearGradient(colors: [theme.colorA.color, theme.colorB.color],
                               startPoint: .top, endPoint: .bottom)
            } else {
                theme.colorA.color
            }
        }
        .clipShape(shape)
        .overlay(shape.stroke(theme.borderColor.color, lineWidth: theme.borderWidth))
        .shadow(color: .black.opacity(0.35), radius: theme.shadowRadius, y: 4)
    }
}

/// Places the name label above the icon, or beside it on a vertical dock (turned back upright,
/// in a fixed-width box with the text on the dock side).
struct VerticalLabel: ViewModifier {
    let turn: Double
    private let box: CGFloat = DockLayout.labelRoomVertical - 20
    private let height: CGFloat = 24

    func body(content: Content) -> some View {
        if turn == 0 {
            content.offset(y: -30)
        } else {
            content
                .frame(width: box, height: height, alignment: turn > 0 ? .leading : .trailing)
                .rotationEffect(.degrees(-turn))
                .offset(y: -(10 + box / 2 + height / 2))
        }
    }
}

struct DockIconView: View {
    let item: DockItem
    let theme: DockTheme
    let scale: CGFloat
    let weight: CGFloat
    let dimActive: Bool
    let isBouncing: Bool
    let showLabel: Bool
    var turn: Double = 0   // degrees the dock is turned; icons and labels turn back
    let onTap: () -> Void

    var body: some View {
        let size = CGFloat(theme.iconSize) * scale

        VStack(spacing: 0) {
            TimelineView(.animation(paused: !isBouncing)) { ctx in
                iconBody(size)
                    .rotationEffect(.degrees(-turn))
                    .shadow(color: .black.opacity(0.45), radius: CGFloat(theme.iconShadow),
                            y: CGFloat(theme.iconShadow) / 3)
                    .offset(y: bounceOffset(ctx.date))
            }
            .frame(width: size, height: size)
            .background { glowView(size) }
            .overlay(alignment: .topTrailing) { BadgeOverlay(item: item, size: size) }

            Circle()
                .fill(theme.indicatorColor.color)
                .frame(width: 4, height: 4)
                .opacity(item.isRunning ? 1 : 0)
                .frame(height: DockLayout.dotArea)
        }
        .frame(width: size)
        .opacity(dimOpacity)
        .saturation(dimSaturation)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .overlay(alignment: .top) {
            if showLabel {
                Text(item.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.black.opacity(0.75)))
                    .modifier(VerticalLabel(turn: turn))
                    .allowsHitTesting(false)
            }
        }
    }

    /// 0 = other icons not dimmed, 1 = fully dimmed
    private var dimFactor: CGFloat {
        guard theme.dimOthers, dimActive else { return 0 }
        return CGFloat(theme.dimAmount) * (1 - weight)
    }

    private var dimOpacity: Double { Double(1 - dimFactor) }

    private var dimSaturation: Double {
        theme.dimDesaturate ? Double(1 - dimFactor) : 1
    }

    @ViewBuilder
    private func glowView(_ size: CGFloat) -> some View {
        if theme.glowEnabled && weight > 0.01 {
            let d = size * CGFloat(theme.glowSize) * 1.5
            Circle()
                .fill(RadialGradient(
                    colors: [theme.glowColor.color, theme.glowColor.color.opacity(0)],
                    center: .center, startRadius: 0, endRadius: d / 2))
                .frame(width: d, height: d)
                .opacity(Double(weight) * theme.glowIntensity)
                .allowsHitTesting(false)
        }
    }

    private func bounceOffset(_ date: Date) -> CGFloat {
        guard isBouncing else { return 0 }
        let t = date.timeIntervalSinceReferenceDate * 7
        return -CGFloat(abs(sin(t))) * CGFloat(theme.iconSize) * 0.35
    }

    @ViewBuilder
    private func iconBody(_ size: CGFloat) -> some View {
        let inset = CGFloat(theme.iconInset) * scale
        let shape = theme.iconShape.makeShape(size: size)
        let content = ZStack {
            if theme.iconBackgroundEnabled {
                shape.fill(theme.iconBackgroundColor.color)
            }
            DockIconImage(item: item, theme: theme, size: size - inset * 2)
                .padding(inset)
        }
        .frame(width: size, height: size)

        if theme.iconShape == .original {
            content
        } else {
            content.clipShape(shape)
        }
    }
}

struct DockView: View {
    @ObservedObject var store: ThemeStore
    @ObservedObject var model: DockModel
    @ObservedObject var hover = DockHover.shared
    @ObservedObject var tileStore = TileStore.shared
    @State private var dropTarget: String?

    private func targetBinding(_ item: DockItem) -> Binding<Bool> {
        Binding(get: { dropTarget == item.id },
                set: { on in
                    if on { dropTarget = item.groupID != nil ? item.id : nil }
                    else if dropTarget == item.id { dropTarget = nil }
                })
    }

    private func tapped(_ item: DockItem, index: Int, panelWidth: CGFloat) {
        guard item.groupID != nil else { model.open(item); return }
        let t = store.layoutTheme
        let rest = [CGFloat](repeating: 1, count: model.items.count)
        let cs = DockLayout.centers(t, scales: rest, panelWidth: panelWidth, scroll: hover.scroll)
        guard index < cs.count, let f = DockWindowController.shared.panelFrame else { return }
        let size = DockLayout.panelSize(theme: t, count: model.items.count)
        let p = t.edge.toWindow(CGPoint(x: cs[index], y: max(CGFloat(t.bottomMargin), 0) + DockLayout.barHeight(t) + 10),
                                dock: size)
        GroupPopup.shared.toggle(item, anchor: NSPoint(x: f.minX + p.x, y: f.minY + p.y), edge: t.edge)
    }

    var body: some View {
        let t = store.layoutTheme
        // On the right the dock runs bottom to top: reverse so the first app is at the top.
        let items = t.edge == .right ? Array(model.items.reversed()) : model.items
        let size = DockLayout.panelSize(theme: t, count: items.count)
        let sc = hover.scroll
        let hv = DockLayout.hover(theme: t, count: items.count,
                                  panelWidth: size.width, mouse: hover.mouse, scroll: sc)
        let scales = hv.scales
        let hovered = DockLayout.hoveredIndex(theme: t, scales: scales,
                                              panelWidth: size.width, mouse: hover.mouse, scroll: sc)
        let barW = DockLayout.barWidth(t, scales: scales)

        let row = HStack(alignment: .bottom, spacing: CGFloat(t.spacing)) {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    DockIconView(
                        item: item,
                        theme: t,
                        scale: i < scales.count ? scales[i] : 1,
                        weight: i < hv.weights.count ? hv.weights[i] : 0,
                        dimActive: hv.active,
                        isBouncing: model.bouncing.contains(item.id),
                        showLabel: t.showLabels && hovered == i,
                        turn: t.edge.degrees
                    ) { tapped(item, index: i, panelWidth: size.width) }
                    .contextMenu { ItemContextMenu(item: item) }
                    .scaleEffect(dropTarget == item.id ? 1.18 : 1, anchor: .bottom)
                    .onDrag {
                        DragOut.watch { DragOut.remove(item) }
                        DragOut.draggingID = item.id
                        return NSItemProvider(object: item.id as NSString)
                    }
                    .onDrop(of: [UTType.plainText, UTType.fileURL],
                            delegate: DockItemDrop(item: item, model: model, target: targetBinding(item)))
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.bottom, CGFloat(t.paddingBottom))
            .offset(x: DockLayout.contentStart(t, scales: scales, panelWidth: size.width, scroll: sc,
                                               mouseX: hover.mouse?.x)
                    - (size.width - DockLayout.contentWidth(t, scales: scales)) / 2)

        ZStack(alignment: .bottom) {
            if t.showBackground {
                let bgH = max(DockLayout.barHeight(t) + CGFloat(t.bgExtraHeight), 4)
                DockBackground(theme: t)
                    .frame(width: max(barW + CGFloat(t.bgExtraWidth), 10), height: bgH)
                    .modifier(BackgroundShapeEffect(theme: t, height: bgH))
                    .offset(x: CGFloat(t.bgOffsetX), y: -CGFloat(t.bgOffsetY))
            } else {
                Color.clear
                    .frame(width: barW, height: DockLayout.barHeight(t))
            }

            ForEach(TileSide.allCases, id: \.self) { side in
                let w = t.edge.isVertical ? 0 : tileStore.sideWidth(side, main: t)
                if w > 0 {
                    TilesBar(side: side, mainTheme: t, width: w)
                        .frame(width: w, height: DockLayout.barHeight(t))
                        .offset(x: (side == .left ? -1 : 1) * (barW / 2 + tileStore.gap(side) + w / 2))
                }
            }

            if let vp = DockLayout.viewport(t),
               DockLayout.contentWidth(t, scales: scales) > vp {
                // Fixed width: icons scroll inside the bar; clipped horizontally only.
                ZStack(alignment: .bottom) { row }
                    .frame(width: size.width,
                           height: size.height - max(CGFloat(t.bottomMargin), 0),
                           alignment: .bottom)
                    .mask {
                        Rectangle()
                            .frame(width: vp, height: size.height)
                            .offset(x: CGFloat(t.paddingLeft - t.paddingRight) / 2)
                    }
            } else {
                row
            }
        }
        .padding(.bottom, max(CGFloat(t.bottomMargin), 0))
        .frame(width: size.width, height: size.height, alignment: .bottom)
        .animation(.spring(response: max(t.animResponse, 0.01), dampingFraction: t.animDamping),
                   value: hover.mouse)
    }
}

/// Dropping on a dock icon: another dock icon takes its place (live, while dragging);
/// an app dropped on a group goes into the group.
struct DockItemDrop: DropDelegate {
    let item: DockItem
    let model: DockModel
    let target: Binding<Bool>

    /// True when the drop adds to this group instead of reordering.
    private var intoGroup: Bool {
        guard item.groupID != nil else { return false }
        return !(DragOut.draggingID?.hasPrefix("group:") ?? false)
    }

    func dropEntered(info: DropInfo) {
        if intoGroup { target.wrappedValue = true; return }
        guard let id = DragOut.draggingID, id != item.id else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { model.move(id, onto: item.id) }
    }

    func dropExited(info: DropInfo) { target.wrappedValue = false }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        target.wrappedValue = false
        if intoGroup, let gid = item.groupID {
            return DockDrop.handle(info.itemProviders(for: [UTType.plainText, UTType.fileURL]), into: gid)
        }
        return DragOut.draggingID != nil   // reordering already happened in dropEntered
    }
}
