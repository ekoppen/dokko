import SwiftUI

/// Places the elements of a custom tab on a grid of small cells, so an element can sit anywhere,
/// with empty space around it. Elements without a saved place fill the first free spot, reading order.
enum WidgetGrid {
    struct Spot: Equatable { var x: Int; var y: Int; var w: Int; var h: Int }
    struct Cell: Hashable { let x: Int; let y: Int }

    static func cells(_ s: Spot) -> [Cell] {
        (s.y..<s.y + s.h).flatMap { y in (s.x..<s.x + s.w).map { Cell(x: $0, y: y) } }
    }

    static func fits(_ s: Spot, columns: Int, taken: Set<Cell>) -> Bool {
        s.x >= 0 && s.y >= 0 && (s.x + s.w <= columns || s.x == 0) && cells(s).allSatisfy { !taken.contains($0) }
    }

    static func place(_ items: [(w: Int, h: Int, at: Cell?)], columns: Int) -> [Spot] {
        var taken = Set<Cell>()
        var out = [Spot?](repeating: nil, count: items.count)
        for (i, it) in items.enumerated() {
            guard let at = it.at else { continue }
            let s = Spot(x: min(at.x, max(columns - it.w, 0)), y: at.y, w: it.w, h: it.h)
            if fits(s, columns: columns, taken: taken) { out[i] = s; taken.formUnion(cells(s)) }
        }
        for (i, it) in items.enumerated() where out[i] == nil {
            var y = 0
            search: while true {
                for x in 0...max(columns - it.w, 0) {
                    let s = Spot(x: x, y: y, w: it.w, h: it.h)
                    if fits(s, columns: columns, taken: taken) { out[i] = s; taken.formUnion(cells(s)); break search }
                }
                y += 1
            }
        }
        return out.map { $0! }
    }
}

/// An element being dragged on the board: where it would land, and whether that spot is free.
struct BoardDrag {
    var id: String
    var offset: CGSize
    var target: WidgetGrid.Spot
    var free: Bool
}

extension OverviewView {
    /// Size of one board cell; elements take whole cells.
    var pitch: CGFloat { max(icon / 2, 16) }

    func spots(_ entries: [OverviewEntry], columns: Int) -> [WidgetGrid.Spot] {
        WidgetGrid.place(entries.map { e in
            guard case .widget(let t, let w) = e else { return (1, 1, nil) }
            let size = icon * CGFloat(w.scale)
            let span = CGFloat(w.span)
            let gap = CGFloat(tiles.sideTheme(t.side, main: theme.theme).spacing)
            let margin: CGFloat = 12 + 8   // the cell's padding and room between elements
            return (Int(ceil((size * span + gap * (span - 1) + margin) / pitch)),
                    Int(ceil((size + margin) / pitch)),
                    w.x.flatMap { x in w.y.map { WidgetGrid.Cell(x: x, y: $0) } })
        }, columns: columns)
    }

    func board(_ entries: [OverviewEntry], size: CGSize) -> some View {
        let p = pitch
        let columns = max(Int(size.width / p), 1)
        let spots = spots(entries, columns: columns)
        let bottom = spots.map { $0.y + $0.h }.max() ?? 0
        let rows = max(Int(size.height / p), bottom + (boardDrag == nil ? 0 : 8))
        let others = Set(zip(entries, spots).filter { $0.0.id != boardDrag?.id }.flatMap { WidgetGrid.cells($0.1) })

        return ZStack(alignment: .topLeading) {
            if let d = boardDrag {
                // While dragging: the free cells, and where the element would land.
                Canvas { ctx, _ in
                    for y in 0..<rows { for x in 0..<columns where !others.contains(.init(x: x, y: y)) {
                        let r = CGRect(x: CGFloat(x) * p + 2, y: CGFloat(y) * p + 2, width: p - 4, height: p - 4)
                        ctx.fill(Path(roundedRect: r, cornerRadius: 4), with: .color(.primary.opacity(0.07)))
                    } }
                }
                let color = d.free ? Color.accentColor : Color.red
                RoundedRectangle(cornerRadius: 12)
                    .fill(color.opacity(0.18))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(color, style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
                    .frame(width: CGFloat(d.target.w) * p, height: CGFloat(d.target.h) * p)
                    .offset(x: CGFloat(d.target.x) * p, y: CGFloat(d.target.y) * p)
            }
            ForEach(Array(entries.enumerated()), id: \.element.id) { i, entry in
                let s = spots[i]
                let dragged = boardDrag?.id == entry.id
                cell(entry, selected: i == state.selection)
                    .offset(x: CGFloat(s.x) * p, y: CGFloat(s.y) * p)
                    .offset(dragged ? boardDrag!.offset : .zero)
                    .opacity(dragged ? 0.8 : 1)
                    .zIndex(dragged ? 1 : 0)
                    .onTapGesture { state.selection = i; Overview.shared.open(entry) }
                    .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .global)
                        .onChanged { v in
                            let t = WidgetGrid.Spot(x: min(max(s.x + Int((v.translation.width / p).rounded()), 0),
                                                           max(columns - s.w, 0)),
                                                    y: max(s.y + Int((v.translation.height / p).rounded()), 0),
                                                    w: s.w, h: s.h)
                            boardDrag = BoardDrag(id: entry.id, offset: v.translation, target: t,
                                                  free: WidgetGrid.fits(t, columns: columns, taken: others))
                        }
                        .onEnded { _ in
                            if let d = boardDrag, d.free { save(entries, spots, moved: entry.id, to: d.target) }
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { boardDrag = nil }
                        })
            }
        }
        .frame(width: CGFloat(columns) * p, height: CGFloat(rows) * p, alignment: .topLeading)
    }

    /// Saves the place of every element, so the others stay where they are shown now.
    private func save(_ entries: [OverviewEntry], _ spots: [WidgetGrid.Spot], moved: String, to target: WidgetGrid.Spot) {
        guard laptop.overviewTabs.indices.contains(state.tabIndex) else { return }
        var ws = laptop.overviewTabs[state.tabIndex].widgets
        for (e, s) in zip(entries, spots) {
            guard case .widget(_, let w) = e, let k = ws.firstIndex(where: { $0.id == w.id }) else { continue }
            let at = e.id == moved ? target : s
            ws[k].x = at.x
            ws[k].y = at.y
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { laptop.overviewTabs[state.tabIndex].widgets = ws }
    }
}

#if DEBUG
enum WidgetGridSelfTest {
    static func run() {
        typealias C = WidgetGrid.Cell
        // Auto-placed elements fill a row, then wrap.
        var s = WidgetGrid.place([(3, 2, nil), (3, 2, nil), (3, 2, nil)], columns: 7)
        assert(s.map(\.x) == [0, 3, 0] && s.map(\.y) == [0, 0, 2])
        // A saved place keeps empty space; the others flow around it.
        s = WidgetGrid.place([(2, 2, C(x: 5, y: 3)), (2, 2, nil)], columns: 7)
        assert(s[0] == .init(x: 5, y: 3, w: 2, h: 2) && s[1].x == 0 && s[1].y == 0)
        // Overlapping saved places: the second one moves to a free spot; too far right is pulled in.
        s = WidgetGrid.place([(2, 2, C(x: 0, y: 0)), (2, 2, C(x: 1, y: 1)), (3, 1, C(x: 9, y: 5))], columns: 7)
        assert(s[1] == .init(x: 2, y: 0, w: 2, h: 2) && s[2].x == 4)
        assert(!WidgetGrid.fits(.init(x: 1, y: 0, w: 2, h: 1), columns: 7, taken: [C(x: 2, y: 0)]))
        print("widget grid selftest ok")
    }
}
#endif
