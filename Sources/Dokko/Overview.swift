import SwiftUI
import AppKit
import Carbon

/// C: a large overview in the middle of the screen, on a hotkey: tabs with apps, open apps and tiles,
/// a search field, arrow keys to move, Enter to open, Tab to switch tabs, Esc to close.
final class Overview {
    static let shared = Overview()
    static let size = NSSize(width: 760, height: 580)
    static let columns = 6
    private var panel: KeyPanel?
    let state = OverviewState()

    func toggle() {
        if let p = panel, p.isVisible { close(); return }
        close()
        state.query = ""
        state.selection = 0
        let p = KeyPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .floating
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = NSHostingView(rootView: OverviewView(state: state) { [weak self] in self?.close() })
        if let s = NSScreen.main?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: s.midX - Self.size.width / 2, y: s.midY - Self.size.height / 2))
        }
        // Arrow keys, Tab and Enter go to the overview before the search field sees them.
        p.onKey = { [weak self] e in self?.handle(e) ?? false }
        panel = p
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        InputPopup.focusField(in: p)
    }

    func close() {
        panel?.close()
        panel = nil
    }

    /// True when the key was used.
    func handle(_ e: NSEvent) -> Bool {
        let s = state
        let cmd = e.modifierFlags.contains(.command)
        if cmd, let n = Int(e.charactersIgnoringModifiers ?? ""), (1...OverviewTab.allCases.count).contains(n) {
            s.switchTo(OverviewTab.allCases[n - 1]); return true
        }
        switch Int(e.keyCode) {
        case kVK_Escape: close()
        case kVK_Tab: s.cycleTab(e.modifierFlags.contains(.shift) ? -1 : 1)
        case kVK_LeftArrow: s.move(-1)
        case kVK_RightArrow: s.move(1)
        case kVK_UpArrow: s.move(-Self.columns)
        case kVK_DownArrow: s.move(Self.columns)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if let entry = s.selected { open(entry) }
        default: return false
        }
        return true
    }

    func open(_ entry: OverviewEntry) {
        switch entry {
        case .app(let item): DockModel.shared.open(item); close()
        case .tile(let t):
            if t.kind != .group { close() }
            TileStore.shared.perform(t)
        }
    }
}

enum OverviewTab: String, CaseIterable, Identifiable {
    case apps = "Apps", open = "Open", tiles = "Tiles"
    var id: String { rawValue }
}

enum OverviewEntry: Identifiable {
    case app(DockItem), tile(TileConfig)
    var id: String {
        switch self {
        case .app(let i): return "app:" + i.id
        case .tile(let t): return "tile:" + t.id.uuidString
        }
    }
}

final class OverviewState: ObservableObject {
    @Published var query = "" { didSet { if query != oldValue { selection = 0 } } }
    @Published var tab: OverviewTab = .apps
    @Published var selection = 0

    /// What the current tab shows, filtered by the search text. Groups are opened up into their apps.
    var entries: [OverviewEntry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        func match(_ s: String) -> Bool { q.isEmpty || s.localizedCaseInsensitiveContains(q) }
        switch tab {
        case .apps, .open:
            let all = DockModel.shared.items.flatMap { $0.groupID == nil ? [$0] : $0.members }
            return all.filter { (tab == .apps || $0.isRunning) && match($0.name) }.map(OverviewEntry.app)
        case .tiles:
            let store = TileStore.shared
            guard store.enabled else { return [] }
            return store.tiles.filter { $0.kind != .group && match($0.title) }.map(OverviewEntry.tile)
        }
    }

    var selected: OverviewEntry? {
        let e = entries
        return e.indices.contains(selection) ? e[selection] : nil
    }

    func move(_ by: Int) {
        let n = entries.count
        guard n > 0 else { return }
        selection = min(max(selection + by, 0), n - 1)
    }

    func switchTo(_ t: OverviewTab) {
        tab = t
        selection = 0
    }

    func cycleTab(_ by: Int) {
        let all = OverviewTab.allCases
        let i = all.firstIndex(of: tab) ?? 0
        switchTo(all[(i + by + all.count) % all.count])
    }
}

struct OverviewView: View {
    @ObservedObject var state: OverviewState
    let close: () -> Void
    @ObservedObject private var model = DockModel.shared
    @ObservedObject private var tiles = TileStore.shared
    @ObservedObject private var theme = ThemeStore.shared

    static let icon: CGFloat = 64
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: Overview.columns)

    var body: some View {
        let entries = state.entries
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                ForEach(Array(OverviewTab.allCases.enumerated()), id: \.element) { i, t in
                    Button { state.switchTo(t) } label: {
                        Text(t.rawValue)
                            .font(.system(size: 16, weight: state.tab == t ? .semibold : .regular))
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .background(Capsule().fill(state.tab == t ? Color.accentColor.opacity(0.25) : .clear))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("⌘\(i + 1)")
                }
                Spacer()
                Text("Tab switches").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            TextField("Search \(state.tab.rawValue.lowercased())", text: $state.query)
                .textFieldStyle(.plain)
                .font(.system(size: 22))
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.08)))
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { i, entry in
                            cell(entry, selected: i == state.selection)
                                .id(entry.id)
                                .onTapGesture { state.selection = i; Overview.shared.open(entry) }
                        }
                    }
                    .padding(4)
                    if entries.isEmpty {
                        Text(state.tab == .open && state.query.isEmpty ? "No apps open" : "Nothing found")
                            .font(.system(size: 16)).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity).padding(.top, 40)
                    }
                }
                .onChange(of: state.selection) { _ in
                    if let e = state.selected { withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(e.id) } }
                }
            }
            Text("Arrows move · Enter opens · Tab or ⌘1–3 switches tabs · Esc closes")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(width: Overview.size.width, height: Overview.size.height)
        .background(
            ZStack {
                VisualEffectBlur()
                Color(nsColor: .windowBackgroundColor).opacity(0.6)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        )
    }

    @ViewBuilder
    private func cell(_ entry: OverviewEntry, selected: Bool) -> some View {
        VStack(spacing: 6) {
            switch entry {
            case .app(let item):
                DockIconImage(item: item, theme: theme.theme, size: Self.icon)
                    .frame(width: Self.icon, height: Self.icon)
                Text(item.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
            case .tile(let t):
                // One tile unit in the grid; the tile's own tap is off so the cell handles the click.
                TileView(tile: { var c = t; c.span = 1; return c }(),
                         theme: tiles.sideTheme(t.side, main: theme.theme), size: Self.icon)
                    .allowsHitTesting(false)
                Text(t.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(selected ? Color.accentColor.opacity(0.28) : .clear))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? Color.accentColor : .clear, lineWidth: 2))
        .contentShape(Rectangle())
    }
}

#if DEBUG
enum OverviewSelfTest {
    static func run() {
        let s = OverviewState()
        s.switchTo(.tiles); s.cycleTab(1)
        assert(s.tab == .apps)
        s.cycleTab(-1)
        assert(s.tab == .tiles)
        s.selection = 3; s.query = "x"
        assert(s.selection == 0)
        s.move(-1)
        assert(s.selection == 0)
        // A key press sent to the panel reaches the overview, not only the search field.
        let p = KeyPanel(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        var got: UInt16?
        p.onKey = { got = $0.keyCode; return true }
        if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                    windowNumber: p.windowNumber, context: nil, characters: "",
                                    charactersIgnoringModifiers: "", isARepeat: false,
                                    keyCode: UInt16(kVK_DownArrow)) {
            p.sendEvent(e)
        }
        assert(got == UInt16(kVK_DownArrow))
        print("overview selftest ok")
    }
}
#endif
