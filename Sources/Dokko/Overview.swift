import SwiftUI
import AppKit

/// C: a large overview in the middle of the screen, on a hotkey: apps with their names,
/// the tiles as big buttons, and a search field. Enter opens the first match, Esc closes.
final class Overview {
    static let shared = Overview()
    static let size = NSSize(width: 760, height: 560)
    private var panel: KeyPanel?

    func toggle() {
        if let p = panel, p.isVisible { close(); return }
        let p = KeyPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .floating
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = NSHostingView(rootView: OverviewView { [weak self] in self?.close() })
        if let s = NSScreen.main?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: s.midX - Self.size.width / 2, y: s.midY - Self.size.height / 2))
        }
        panel = p
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        InputPopup.focusField(in: p)
    }

    func close() {
        panel?.close()
        panel = nil
    }

    /// What the overview shows: groups are opened up into their apps.
    static func apps(matching query: String) -> [DockItem] {
        let all = DockModel.shared.items.flatMap { $0.groupID == nil ? [$0] : $0.members }
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }
}

struct OverviewView: View {
    let close: () -> Void
    @State private var query = ""
    @ObservedObject private var model = DockModel.shared
    @ObservedObject private var tiles = TileStore.shared
    @ObservedObject private var theme = ThemeStore.shared

    static let icon: CGFloat = 64
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 6)

    private var shownTiles: [TileConfig] {
        guard tiles.enabled else { return [] }
        let q = query.trimmingCharacters(in: .whitespaces)
        let all = tiles.tiles.filter { $0.kind != .group }
        return q.isEmpty ? all : all.filter { $0.title.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        let apps = Overview.apps(matching: query)
        VStack(alignment: .leading, spacing: 16) {
            TextField("Search apps and tiles", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 22))
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.08)))
                .onSubmit {
                    if let first = apps.first { model.open(first); close() }
                    else if let t = shownTiles.first { tiles.perform(t); close() }
                }
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(apps) { item in
                            Button { model.open(item); close() } label: {
                                VStack(spacing: 6) {
                                    DockIconImage(item: item, theme: theme.theme, size: Self.icon)
                                        .frame(width: Self.icon, height: Self.icon)
                                    Text(item.name)
                                        .font(.system(size: 14, weight: .medium))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                }
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(item.name)
                        }
                    }
                    if !shownTiles.isEmpty {
                        Divider()
                        // ponytail: tiles keep their own size and click handling; a wrap layout would fill rows better
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(shownTiles) { t in
                                    TileView(tile: t, theme: tiles.sideTheme(t.side, main: theme.theme), size: Self.icon)
                                        .simultaneousGesture(TapGesture().onEnded { if t.kind != .group { close() } })
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    if apps.isEmpty && shownTiles.isEmpty {
                        Text("Nothing found").font(.system(size: 16)).foregroundStyle(.secondary)
                    }
                }
                .padding(.bottom, 8)
            }
            Text("Enter opens the first match · Esc closes")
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
}
