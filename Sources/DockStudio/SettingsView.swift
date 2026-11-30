import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Settings tabs: the first four edit the selected theme, the rest apply to the whole app.
enum SettingsTab: String, CaseIterable, Identifiable {
    case dock, colors, icons, effects, general, groups, tiles, integrations

    var id: String { rawValue }
    var isTheme: Bool { [.dock, .colors, .icons, .effects].contains(self) }

    var title: String { rawValue.capitalized }

    var symbol: String {
        switch self {
        case .dock: return "dock.rectangle"
        case .colors: return "paintpalette"
        case .icons: return "app"
        case .effects: return "sparkles"
        case .general: return "gearshape"
        case .groups: return "folder"
        case .tiles: return "rectangle.split.3x1"
        case .integrations: return "link"
        }
    }
}

/// Something that needs a confirmation before it is deleted.
enum PendingDelete: Identifiable {
    case theme, restoreThemes, group(UUID), tile(UUID)

    var id: String {
        switch self {
        case .theme: return "theme"
        case .restoreThemes: return "restore"
        case .group(let id): return "group-\(id)"
        case .tile(let id): return "tile-\(id)"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var store: ThemeStore
    @ObservedObject var ha = HAStore.shared
    @ObservedObject var updater = Updater.shared
    @ObservedObject var prefs = DockPrefs.shared
    @ObservedObject var dockModel = DockModel.shared
    @ObservedObject var spaces = SpaceStore.shared
    @State var updateTokenInput = ""
    @AppStorage("dockstudio.settingsFloating") var floating = false
    @State var tab: SettingsTab = .dock
    @State var tokenInput = ""
    @State var entityFilter = ""
    @State var haPickerGroup: UUID?
    @State var haStyleEntity: String?
    @ObservedObject var tileStore = TileStore.shared
    @State var tilePickerID: UUID?
    @State var iconPickerID: UUID?
    @State var selectedTileID: UUID?
    @State var tileFilter = ""
    @State var tileToken = ""
    @State var groupHAFilter = ""
    @State var pendingDelete: PendingDelete?
    @FocusState var searchFocused: Bool

    var body: some View {
        HSplitView {
            sidebar
                .frame(minWidth: 190, idealWidth: 210, maxWidth: 260)
            detail
                .frame(minWidth: 520)
        }
        .frame(minWidth: 780, minHeight: 720)
        .confirmationDialog(deleteTitle, isPresented: Binding(
            get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
        ), presenting: pendingDelete) { item in
            Button(item.id == "restore" ? "Restore" : "Delete", role: .destructive) { performDelete(item) }
        } message: { _ in
            Text("This can't be undone.")
        }
    }

    // MARK: Deleting with confirmation

    var deleteTitle: String {
        switch pendingDelete {
        case .theme: return "Delete the theme \"\(store.theme.name)\"?"
        case .restoreThemes: return "Restore the default themes? Your own themes are removed."
        case .group(let id): return "Delete the group \"\(prefs.groups.first { $0.id == id }?.name ?? "")\"?"
        case .tile: return "Delete this tile?"
        case nil: return ""
        }
    }

    func performDelete(_ item: PendingDelete) {
        switch item {
        case .theme: store.deleteSelected()
        case .restoreThemes: store.resetToPresets()
        case .group(let id): prefs.delete(id)
        case .tile(let id):
            selectedTileID = nil
            tileStore.tiles.removeAll { $0.id == id }
        }
        pendingDelete = nil
    }

    // MARK: Theme list (all theme management lives here)

    var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Themes").font(.headline)
                Text("The selected theme is the active one.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 6)

            List(selection: $store.selectedID) {
                ForEach(store.themes) { t in
                    ThemeRow(theme: t).tag(t.id)
                }
            }
            .listStyle(.sidebar)

            Divider()
            HStack(spacing: 6) {
                Menu {
                    Button("Duplicate \"\(store.theme.name)\"") { store.duplicateSelected() }
                    Divider()
                    Menu("New from palette") {
                        ForEach(Palettes.all, id: \.name) { np in
                            Menu(np.name) { styleButtons { store.createFromPalette(np, style: $0) } }
                        }
                    }
                    Menu("New from wallpaper") {
                        styleButtons { style in
                            if let p = wallpaperPalette() {
                                store.createFromPalette(NamedPalette(name: "Wallpaper", palette: p), style: style)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("New theme")

                Button { pendingDelete = .theme } label: { Image(systemName: "trash") }
                    .disabled(store.themes.count <= 1)
                    .help("Delete the selected theme")

                Spacer()

                Menu {
                    Button("Import theme…") { store.importTheme() }
                    Button("Export \"\(store.theme.name)\"…") { store.exportSelected() }
                    Divider()
                    Button("Open themes folder") { store.openThemesFolder() }
                    Button("Reload themes from folder") { store.loadFromFolder() }
                    Button("Save all themes to folder") { store.saveAllToFolder() }
                    Divider()
                    Button("Restore default themes…") { pendingDelete = .restoreThemes }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("More theme actions")
            }
            .buttonStyle(.borderless)
            .padding(10)
            if !store.status.isEmpty {
                note(store.status)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
            }
        }
    }

    @ViewBuilder
    func styleButtons(_ action: @escaping (DockStyle) -> Void) -> some View {
        ForEach(DockStyle.allCases) { s in Button(s.label) { action(s) } }
    }

    /// Reads the palette of the current wallpaper; shows a message in the status line if that fails.
    func wallpaperPalette() -> Palette? {
        if let url = WallpaperPalette.currentWallpaperURL(), let p = WallpaperPalette.extract(from: url) {
            return p
        }
        store.status = "Couldn't read your wallpaper. Moving (Aerial) wallpapers aren't supported."
        return nil
    }

    // MARK: Right side: header, tabs, content

    var detail: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            tabBar
            Divider()
            Form { content }
                .formStyle(.grouped)
                .multilineTextAlignment(.leading)   // grouped forms right-align text fields by default
        }
    }

    /// Says what you are editing: the selected theme, or settings for the whole app.
    var topBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                if tab.isTheme {
                    Text("Theme").font(.caption).foregroundStyle(.secondary)
                    TextField("Name", text: store.binding(\.name))
                        .textFieldStyle(.roundedBorder)
                        .font(.title3.weight(.semibold))
                        .frame(maxWidth: 320)
                    Text(themeCaption).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("App settings").font(.title2.weight(.semibold))
                    Text("These settings apply to every theme.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button {
                floating.toggle()
                SettingsWindow.apply()
            } label: {
                Image(systemName: floating ? "pin.fill" : "pin")
                    .foregroundColor(floating ? .accentColor : .secondary)
            }
            .buttonStyle(.borderless)
            .help("Keep Settings in front of other windows")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    var themeCaption: String {
        if let c = spaces.current, spaces.profile(c).theme != nil {
            return "Changes show in the dock right away. Used on Desktop \(c)."
        }
        return "Changes show in the dock right away."
    }

    var tabBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            tabGroup("Theme", SettingsTab.allCases.filter(\.isTheme))
            Divider().frame(height: 44)
            tabGroup("App", SettingsTab.allCases.filter { !$0.isTheme })
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    func tabGroup(_ title: String, _ tabs: [SettingsTab]) -> some View {
        VStack(spacing: 2) {
            Text(title.uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 4) {
                ForEach(tabs) { t in
                    Button { tab = t } label: {
                        VStack(spacing: 3) {
                            Image(systemName: t.symbol).font(.system(size: 18))
                            Text(t.title).font(.caption)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .foregroundColor(tab == t ? .accentColor : .secondary)
                        .background(RoundedRectangle(cornerRadius: 8)
                            .fill(tab == t ? Color.accentColor.opacity(0.15) : Color.clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(tab == t ? .isSelected : [])
                }
            }
        }
    }

    @ViewBuilder
    var content: some View {
        switch tab {
        case .dock: dockTab
        case .colors: colorsTab
        case .icons: iconsTab
        case .effects: effectsTab
        case .general: generalTab
        case .groups: groupsTab
        case .tiles: tilesTab
        case .integrations: integrationsTab
        }
    }

    // MARK: Helpers

    /// Home Assistant entities matching every word of the query (in name or id).
    func haMatches(_ query: String, limit: Int = 8) -> (items: [HAEntity], more: Int) {
        let words = query.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return ([], 0) }
        let matches = ha.available.filter { e in
            let hay = (e.id + " " + e.name).lowercased()
            return words.allSatisfy { hay.contains($0) }
        }
        return (Array(matches.prefix(limit)), max(matches.count - limit, 0))
    }

    func selectedRow(symbol: String, title: String, subtitle: String, badge: String,
                     remove: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .frame(width: 22)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading) {
                Text(title)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(badge)
                .font(.caption2)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.accentColor.opacity(0.15)))
            Button(action: remove) { Image(systemName: "minus.circle.fill") }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Remove")
        }
    }

    /// Slider with a value box and a unit: values outside the slider range can be typed.
    func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
                unit: String = "pt", decimals: Int = 0) -> some View {
        HStack {
            Text(title)
            Slider(value: value, in: range)
            TextField("", value: value,
                      format: .number.precision(.fractionLength(0...decimals)))
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.roundedBorder)
                .monospacedDigit()
                .frame(width: 56)
            Text(unit)
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .leading)
        }
    }

    /// Shows a 0–1 value as 0–100 %.
    func percent(_ b: Binding<Double>) -> Binding<Double> {
        Binding(get: { b.wrappedValue * 100 }, set: { b.wrappedValue = $0 / 100 })
    }
}

// MARK: Shared styling (also used outside SettingsView)

func sectionHeader(_ title: String, _ symbol: String) -> some View {
    Label(title, systemImage: symbol)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.primary)
}

func note(_ text: String) -> some View {
    Text(text).font(.caption).foregroundStyle(.secondary)
}

func warning(_ text: String) -> some View {
    Label(text, systemImage: "exclamationmark.triangle.fill")
        .font(.caption)
        .foregroundStyle(.orange)
}

/// Row in the theme list: small preview of the theme with name and style.
struct ThemeRow: View {
    let theme: DockTheme

    var body: some View {
        HStack(spacing: 10) {
            preview
                .frame(width: 46, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(theme.name).lineLimit(1)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }

    var subtitle: String {
        if !theme.showBackground { return "Icons only" }
        let fill = theme.useBlur ? "glass" : (theme.useGradient ? "gradient" : "solid")
        return "\(theme.shape.label.lowercased()) · \(fill)"
    }

    var preview: some View {
        let shape = theme.makeShape()
        return ZStack {
            RoundedRectangle(cornerRadius: 5).fill(Color.gray.opacity(0.28))
            if theme.showBackground {
                shape
                    .fill(LinearGradient(
                        colors: [theme.colorA.color, (theme.useGradient ? theme.colorB : theme.colorA).color],
                        startPoint: .top, endPoint: .bottom))
                    .overlay(shape.stroke(theme.borderColor.color, lineWidth: 1))
                    .padding(2)
            }
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .fill(i == 1 && theme.glowEnabled ? theme.glowColor.color : theme.indicatorColor.color)
                        .frame(width: 6, height: 6)
                }
            }
        }
    }
}
