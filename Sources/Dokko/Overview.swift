import SwiftUI
import AppKit
import Carbon
import UniformTypeIdentifiers

/// C: a large overview in the middle of the screen, on a hotkey: tabs with apps, open apps and tiles,
/// a search field, arrow keys to move, Enter to open, Tab to switch tabs, Esc to close.
final class Overview {
    static let shared = Overview()
    static var style: OverviewStyle { LaptopMode.shared.overviewStyle }
    private var panel: KeyPanel?
    let state = OverviewState()

    func toggle() {
        if let p = panel, p.isVisible { close(); return }
        close()
        state.query = ""
        state.switchTo(min(state.tabIndex, max(state.tabs.count - 1, 0)))   // reloads folders and all apps
        let screen = NSScreen.main?.frame ?? .zero
        let full = Self.style.fullScreen
        let size = full ? screen.size : NSSize(width: Self.style.width, height: Self.style.height)
        let p = KeyPanel(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = full ? NSWindow.Level(NSWindow.Level.mainMenu.rawValue + 1) : .floating   // full: over the menu bar
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = NSHostingView(rootView: OverviewView(state: state, size: size) { [weak self] in self?.close() })
        if full {
            p.setFrameOrigin(screen.origin)
        } else if let s = NSScreen.main?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: s.midX - size.width / 2, y: s.midY - size.height / 2))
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
        if cmd, let n = Int(e.charactersIgnoringModifiers ?? ""), s.tabs.indices.contains(n - 1) {
            s.switchTo(n - 1); return true
        }
        // A web page gets every key but Esc and Tab (switches tabs), also when nothing in it has focus yet.
        if s.current?.kind == .web, ![kVK_Escape, kVK_Tab].contains(Int(e.keyCode)) { return false }
        switch Int(e.keyCode) {
        case kVK_Escape: close()
        case kVK_Tab: s.cycleTab(e.modifierFlags.contains(.shift) ? -1 : 1)
        case kVK_LeftArrow: s.move(-1)
        case kVK_RightArrow: s.move(1)
        case kVK_UpArrow: s.move(-Self.style.columns)
        case kVK_DownArrow: s.move(Self.style.columns)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if let entry = s.selected { open(entry) }
        default: return false
        }
        return true
    }

    func open(_ entry: OverviewEntry) {
        switch entry {
        case .app(let item): DockModel.shared.open(item); close()
        case .site(let s):
            if let u = s.link { NSWorkspace.shared.open(u) }
            close()
        case .tile(let t), .widget(let t, _):
            if t.kind != .group { close() }
            TileStore.shared.perform(t)
        }
    }
}

enum OverviewEntry: Identifiable {
    case app(DockItem), tile(TileConfig), widget(TileConfig, OverviewWidget), site(OverviewSite)
    var id: String {
        switch self {
        case .site(let s): return "site:" + s.id.uuidString
        case .widget(_, let w): return "widget:" + w.id.uuidString
        case .app(let i): return "app:" + i.id
        case .tile(let t): return "tile:" + t.id.uuidString
        }
    }
}

final class OverviewState: ObservableObject {
    @Published var query = "" { didSet { if query != oldValue { selection = 0 } } }
    @Published var tabIndex = 0
    @Published var selection = 0
    /// Items of an "All apps" or folder tab, read when the tab opens.
    @Published private(set) var loaded: [DockItem] = []
    /// The entry being dragged, for live reordering.
    var dragging: String?

    /// What the current tab shows, filtered by the search text. Groups are opened up into their apps.
    var entries: [OverviewEntry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        func match(_ s: String) -> Bool { q.isEmpty || s.localizedCaseInsensitiveContains(q) }
        guard let tab = current else { return [] }
        let model = DockModel.shared
        switch tab.kind {
        case .dock, .open:
            let all = model.items.flatMap { $0.groupID == nil ? [$0] : $0.members }
            return all.filter { (tab.kind == .dock || $0.isRunning) && match($0.name) }.map(OverviewEntry.app)
        case .group:
            let members = model.items.first { $0.groupID != nil && $0.groupID == tab.group }?.members ?? []
            return members.filter { match($0.name) }.map(OverviewEntry.app)
        case .allApps, .folder:
            return loaded.filter { match($0.name) }.map(OverviewEntry.app)
        case .custom:
            let all = TileStore.shared.tiles
            return tab.widgets.compactMap { w in all.first { $0.id == w.tile }.map { OverviewEntry.widget($0, w) } }
                .filter { if case .widget(let t, _) = $0 { return match(t.title) }; return false }
        case .websites:
            return tab.sites.filter { match($0.title) || match($0.url) }.map(OverviewEntry.site)
        case .web:
            return []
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

    /// Dragging one entry onto another gives it that place, in the dock itself too.
    /// Apps move in the dock, or within their group; tiles move among the tiles.
    func drop(_ src: String, onto target: String) {
        let e = entries
        guard src != target, let a = e.first(where: { $0.id == src }),
              let b = e.first(where: { $0.id == target }) else { return }
        switch (a, b) {
        case (.app(let x), .app(let y)):
            let model = DockModel.shared
            let gx = model.items.first { $0.members.contains { $0.id == x.id } }?.groupID
            let gy = model.items.first { $0.members.contains { $0.id == y.id } }?.groupID
            if gx == nil, gy == nil {
                model.move(x.id, onto: y.id)
            } else if let gid = gx, gid == gy {
                let prefs = DockPrefs.shared
                guard let g = prefs.groups.firstIndex(where: { $0.id == gid }),
                      let from = prefs.groups[g].members.firstIndex(of: x.id),
                      let to = prefs.groups[g].members.firstIndex(of: y.id) else { return }
                prefs.groups[g].members.remove(at: from)
                prefs.groups[g].members.insert(x.id, at: to)
                model.reload()   // now, inside the caller's withAnimation
            }
        case (.tile(let x), .tile(let y)):
            let store = TileStore.shared
            guard let from = store.tiles.firstIndex(where: { $0.id == x.id }),
                  let to = store.tiles.firstIndex(where: { $0.id == y.id }) else { return }
            var all = store.tiles
            var t = all.remove(at: from)
            t.side = y.side
            t.edge = y.edge
            all.insert(t, at: to)
            store.tiles = all
        case (.site(let x), .site(let y)):
            let laptop = LaptopMode.shared
            guard laptop.overviewTabs.indices.contains(tabIndex) else { return }
            var ss = laptop.overviewTabs[tabIndex].sites
            guard let from = ss.firstIndex(where: { $0.id == x.id }),
                  let to = ss.firstIndex(where: { $0.id == y.id }) else { return }
            ss.insert(ss.remove(at: from), at: to)
            laptop.overviewTabs[tabIndex].sites = ss
        case (.widget(_, let x), .widget(_, let y)):
            let laptop = LaptopMode.shared
            guard laptop.overviewTabs.indices.contains(tabIndex) else { return }
            var ws = laptop.overviewTabs[tabIndex].widgets
            guard let from = ws.firstIndex(where: { $0.id == x.id }),
                  let to = ws.firstIndex(where: { $0.id == y.id }) else { return }
            ws.insert(ws.remove(at: from), at: to)
            laptop.overviewTabs[tabIndex].widgets = ws
        default: break
        }
    }

    var tabs: [OverviewTabConfig] { LaptopMode.shared.overviewTabs }
    var current: OverviewTabConfig? { tabs.indices.contains(tabIndex) ? tabs[tabIndex] : nil }

    func switchTo(_ i: Int) {
        tabIndex = i
        selection = 0
        switch current?.kind {
        case .allApps: loaded = OverviewSources.allApps()
        case .folder: loaded = current?.path.map(OverviewSources.folder) ?? []
        default: loaded = []
        }
    }

    func cycleTab(_ by: Int) {
        let n = tabs.count
        guard n > 0 else { return }
        switchTo((tabIndex + by + n) % n)
    }
}

struct OverviewView: View {
    @ObservedObject var state: OverviewState
    let size: CGSize
    let close: () -> Void
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var model = DockModel.shared
    @ObservedObject var tiles = TileStore.shared
    @ObservedObject var theme = ThemeStore.shared
    @ObservedObject var laptop = LaptopMode.shared
    @AppStorage(Hints.key) private var showHints = true
    @State var boardDrag: BoardDrag?

    /// The overview's look, with the current tab's own background color and picture.
    private var style: OverviewStyle {
        var s = laptop.overviewStyle
        if let t = state.current?.tint { s.tint = t }
        if let i = state.current?.image { s.image = i }
        return s
    }
    var icon: CGFloat { CGFloat(style.iconSize) }
    private var text: CGFloat { CGFloat(style.textSize) }
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12), count: max(style.columns, 1))
    }

    var body: some View {
        let entries = state.entries
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                ForEach(Array(state.tabs.enumerated()), id: \.element.id) { i, t in
                    let on = state.tabIndex == i
                    Button { state.switchTo(i) } label: {
                        Text(t.title)
                            .font(.system(size: text + 2, weight: on ? .semibold : .regular))
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .background(Capsule().fill(on ? Color.accentColor.opacity(0.25) : .clear))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("⌘\(i + 1)")
                }
                Spacer()
                if showHints {
                    Text("Tab switches").font(.system(size: text - 2)).foregroundStyle(.secondary)
                }
                Button {
                    close()
                    SettingsNav.show(.overview, openWindow: openWindow)
                } label: {
                    Image(systemName: "gearshape").font(.system(size: text + 4))
                        .padding(6).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Overview settings")
            }
            if let tab = state.current, tab.kind == .web {
                OverviewWebPage(tab: tab.id, url: tab.url.flatMap { OverviewSite(title: "", url: $0).link },
                                dashboardOnly: tab.dashboardOnly)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                TextField("Search \((state.current?.title ?? "").lowercased())", text: $state.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: text * 1.6))
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.08)))
                GeometryReader { g in ScrollViewReader { proxy in
                    ScrollView {
                        if state.current?.kind == .custom {
                            board(entries, size: CGSize(width: g.size.width - 8, height: g.size.height - 8)).padding(4)
                        } else {
                            LazyVGrid(columns: columns, spacing: 16) { cells(entries) }.padding(4)
                        }
                        if entries.isEmpty {
                            Text(state.current?.kind == .open && state.query.isEmpty ? "No apps open" : "Nothing found")
                                .font(.system(size: text + 2)).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity).padding(.top, 40)
                        }
                    }
                    .onChange(of: state.selection) { _ in
                        if let e = state.selected { withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(e.id) } }
                    }
                } }
            }
            if showHints {
                Text("Arrows move · Enter opens · Tab or ⌘1–9 switches tabs · Esc closes")
                    .font(.system(size: text - 2)).foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .frame(width: size.width, height: size.height)
        .background(
            ZStack {
                if style.blur { VisualEffectBlur() }
                style.background.opacity(style.blur ? style.opacity : 1)
                OverviewBackgroundImage(style: style)
            }
            .clipShape(RoundedRectangle(cornerRadius: style.fullScreen ? 0 : CGFloat(style.cornerRadius),
                                        style: .continuous))
        )
    }

    private func cells(_ entries: [OverviewEntry]) -> some View {
        ForEach(Array(entries.enumerated()), id: \.element.id) { i, entry in
            cell(entry, selected: i == state.selection)
                .id(entry.id)
                .onTapGesture { state.selection = i; Overview.shared.open(entry) }
                .onDrag {
                    state.dragging = entry.id
                    return NSItemProvider(object: entry.id as NSString)
                }
                .onDrop(of: [UTType.plainText], delegate: OverviewDrop(entry: entry, state: state))
        }
    }

    @ViewBuilder
    func cell(_ entry: OverviewEntry, selected: Bool) -> some View {
        VStack(spacing: 6) {
            switch entry {
            case .app(let item):
                DockIconImage(item: item, theme: theme.theme, size: icon)
                    .frame(width: icon, height: icon)
                    .overlay(alignment: .topTrailing) { BadgeOverlay(item: item, size: icon) }
                Text(item.name).font(.system(size: text, weight: .medium)).lineLimit(1)
            case .tile(let t):
                // One tile unit in the grid; the tile's own tap is off so the cell handles the click.
                TileView(tile: { var c = t; c.span = 1; return c }(),
                         theme: tiles.sideTheme(t.side, main: theme.theme), size: icon)
                    .allowsHitTesting(false)
                Text(t.title).font(.system(size: text, weight: .medium)).lineLimit(1)
            case .site(let s):
                SiteIconView(site: s, size: icon)
                Text(s.title).font(.system(size: text, weight: .medium)).lineLimit(1)
            case .widget(let t, let w):
                // A custom tab shows the tile at its chosen width and size.
                TileView(tile: { var c = t; c.span = w.span; return c }(),
                         theme: tiles.sideTheme(t.side, main: theme.theme), size: icon * CGFloat(w.scale))
                    .allowsHitTesting(false)
            }
        }
        .padding(6)
        .frame(maxWidth: isWidget(entry) ? nil : .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(selected ? Color.accentColor.opacity(0.28) : .clear))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? Color.accentColor : .clear, lineWidth: 2))
        .contentShape(Rectangle())
    }
}

private func isWidget(_ e: OverviewEntry) -> Bool {
    if case .widget = e { return true }
    return false
}

/// Live reordering in the overview: the dragged entry takes the place of the one under the mouse.
struct OverviewDrop: DropDelegate {
    let entry: OverviewEntry
    let state: OverviewState

    func dropEntered(info: DropInfo) {
        guard let src = state.dragging, src != entry.id else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { state.drop(src, onto: entry.id) }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        defer { state.dragging = nil }
        return state.dragging != nil
    }
}

#if DEBUG
enum OverviewSelfTest {
    static func run() {
        let s = OverviewState()
        let n = s.tabs.count
        s.switchTo(0); s.cycleTab(-1)
        assert(s.tabIndex == max(n - 1, 0))
        s.cycleTab(1)
        assert(s.tabIndex == 0)
        // Old settings without tabs get the three tabs from before; unknown keys are ignored.
        let t = try? JSONDecoder().decode(OverviewTabConfig.self, from: Data(#"{"kind":"folder","path":"/tmp","x":1}"#.utf8))
        assert(t?.kind == .folder && t?.title == "Finder folder" && t?.path == "/tmp" && t?.tint == nil && t?.image == nil)
        assert(!OverviewSources.allApps().isEmpty)
        // Custom tab elements: width clamped to 1...6; old styles get no picture and a window, not full screen.
        let w = try? JSONDecoder().decode(OverviewWidget.self,
                                          from: Data(#"{"tile":"\#(UUID().uuidString)","span":9}"#.utf8))
        assert(w?.span == 6 && w?.scale == 1.5)
        let old = try? JSONDecoder().decode(OverviewStyle.self, from: Data(#"{"width":700}"#.utf8))
        assert(old?.fullScreen == false && old?.image == nil && old?.imageMode == .fill)
        let tile = try? JSONDecoder().decode(TileConfig.self, from: Data(#"{"title":"x","kind":"clock"}"#.utf8))
        assert(tile?.inDock == true)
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
        // Partial or odd saved styles fall back to the defaults per key.
        let st = try? JSONDecoder().decode(OverviewStyle.self, from: Data(#"{"width":900,"columns":0}"#.utf8))
        assert(st?.width == 900 && st?.columns == 1 && st?.iconSize == 64 && st?.blur == true)
        print("overview selftest ok")
    }
}
#endif
