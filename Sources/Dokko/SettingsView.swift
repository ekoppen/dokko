import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Settings pages. Appearance pages edit the selected theme, App pages apply to the whole app.
enum SettingsTab: String, CaseIterable, Identifiable {
    case themes, dock, colors, icons, effects, general, overview, groups, tiles, integrations

    var id: String { rawValue }
    /// Pages that edit the selected theme.
    var isTheme: Bool { [.dock, .colors, .icons, .effects].contains(self) }
    var isAppearance: Bool { isTheme || self == .themes }

    var title: String { rawValue.capitalized }

    var symbol: String {
        switch self {
        case .themes: return "rectangle.stack"
        case .dock: return "dock.rectangle"
        case .colors: return "paintpalette"
        case .icons: return "app"
        case .effects: return "sparkles"
        case .general: return "gearshape"
        case .overview: return "square.grid.3x3"
        case .groups: return "folder"
        case .tiles: return "rectangle.split.3x1"
        case .integrations: return "link"
        }
    }

    /// Words found on the page, for the search field.
    private var keywords: String {
        switch self {
        case .themes: return "theme new duplicate delete import export palette wallpaper restore folder name"
        case .dock: return "position screen edge left right bottom distance offset size icon spacing width padding "
            + "background shape corner radius gradient glass blur border shadow skew tilt rotation fill"
        case .colors: return "palette background surface text accent wallpaper colors"
        case .icons: return "icon shape background inset shadow tint labels names indicator running"
        case .effects: return "magnification zoom reach hover glow dim desaturate animation spring wobble bounce fade"
        case .general: return "dokko macos dock windows overlap room hide accessibility wallpaper desktops spaces "
            + "updates version token downloads trash recent apps"
        case .overview: return "overview hotkey launcher tabs all apps folder finder group search size columns blur corner"
        case .groups: return "group popup apps names"
        case .tiles: return "tiles clock weather vpn cpu battery shell command button folder server claude json spacing"
        case .integrations: return "home assistant lights scenes entities button style scripts hooks"
        }
    }

    func matches(_ query: String) -> Bool {
        let hay = (title + " " + keywords).lowercased()
        return query.lowercased().split(separator: " ").allSatisfy { hay.contains($0) }
    }
}

/// Lets other windows open Settings on a given page.
final class SettingsNav: ObservableObject {
    static let shared = SettingsNav()
    @Published var page: SettingsTab?

    /// Brings the Settings window forward on `page`; `openWindow` opens it when it is not there yet.
    static func show(_ page: SettingsTab, openWindow: OpenWindowAction) {
        shared.page = page
        if let w = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("settings") == true }) {
            w.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "settings")
        }
        NSApp.activate(ignoringOtherApps: true)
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
    @ObservedObject var laptop = LaptopMode.shared
    @ObservedObject var dockModel = DockModel.shared
    @ObservedObject var spaces = SpaceStore.shared
    @State var updateTokenInput = ""
    @AppStorage("dokko.settingsFloating") var floating = false
    @AppStorage(Hints.key) var showHints = true
    /// Overview tabs opened up on the Overview page, to show their elements and background.
    @State var expandedTabs: Set<UUID> = []
    /// Home Assistant dashboards, for a web page tab; and folders of a chosen bookmarks file.
    @State var haDashboards: [HADashboard] = []
    @State var fileFolders: [Bookmarks.Folder] = []
    @AppStorage(Badges.key) var showBadges = true
    @State var tab: SettingsTab = .dock
    @State var search = ""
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
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        } detail: {
            Form { content }
                .formStyle(.grouped)
                .toggleStyle(.switch)
                .multilineTextAlignment(.leading)   // grouped forms right-align text fields by default
                .navigationTitle(tab.title)
                .navigationSubtitle(subtitle)
                .toolbar { toolbar }
        }
        .frame(minWidth: 780, minHeight: 720)
        .onReceive(SettingsNav.shared.$page) { p in
            guard let p else { return }
            tab = p
            search = ""
            DispatchQueue.main.async { SettingsNav.shared.page = nil }
        }
        .confirmationDialog(deleteTitle, isPresented: Binding(
            get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
        ), presenting: pendingDelete) { item in
            Button(item.id == "restore" ? "Restore" : "Delete", role: .destructive) { performDelete(item) }
        } message: { _ in
            Text("This can't be undone.")
        }
    }

    // MARK: Sidebar

    var sidebar: some View {
        let shown = SettingsTab.allCases.filter { search.isEmpty || $0.matches(search) }
        return List(selection: Binding(get: { tab }, set: { if let t = $0 { tab = t } })) {
            sidebarSection("Appearance", shown.filter(\.isAppearance))
            sidebarSection("App", shown.filter { !$0.isAppearance })
            if shown.isEmpty {
                Text("No matches").foregroundStyle(.secondary)
            }
        }
        .listStyle(.sidebar)
        .searchable(text: $search, placement: .sidebar, prompt: "Search settings")
    }

    @ViewBuilder
    func sidebarSection(_ title: String, _ tabs: [SettingsTab]) -> some View {
        if !tabs.isEmpty {
            Section(title) {
                ForEach(tabs) { t in Label(t.title, systemImage: t.symbol).tag(t) }
            }
        }
    }

    // MARK: Toolbar

    var subtitle: String {
        if tab.isTheme {
            if let c = spaces.current, spaces.profile(c).theme != nil {
                return "Theme \(store.theme.name), used on Desktop \(c)"
            }
            return "Theme \(store.theme.name)"
        }
        return tab == .themes ? "The selected theme is shown in the dock" : "Applies to every theme"
    }

    @ToolbarContentBuilder
    var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            if tab.isTheme {
                Picker("Theme", selection: $store.selectedID) {
                    ForEach(store.themes) { Text($0.name).tag($0.id) }
                }
                .pickerStyle(.menu)
                .help("The theme you are editing")
            }
            Button {
                floating.toggle()
                SettingsWindow.apply()
            } label: {
                Image(systemName: floating ? "pin.fill" : "pin")
            }
            .help("Keep Settings in front of other windows")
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

    @ViewBuilder
    var content: some View {
        switch tab {
        case .themes: themesTab
        case .dock: dockTab
        case .colors: colorsTab
        case .icons: iconsTab
        case .effects: effectsTab
        case .general: generalTab
        case .overview: overviewTab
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

/// Row with an icon, title and description, and a switch on the right.
func featureRow(_ symbol: String, _ title: String, _ detail: String, _ isOn: Binding<Bool>) -> some View {
    Toggle(isOn: isOn) {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 14))
                .foregroundStyle(Color.accentColor)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.accentColor.opacity(0.15)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)   // switch on the right, also outside a Form
    }
    .toggleStyle(.switch)
}

enum Hints {
    /// UserDefaults key of "Show tips": key help in the overview and the notes under settings.
    static let key = "dokko.showHints"
}

func note(_ text: String) -> some View { Note(text: text) }

private struct Note: View {
    let text: String
    @AppStorage(Hints.key) private var show = true

    var body: some View {
        if show { Text(text).font(.caption).foregroundStyle(.secondary) }
    }
}

func warning(_ text: String) -> some View {
    Label(text, systemImage: "exclamationmark.triangle.fill")
        .font(.caption)
        .foregroundStyle(.orange)
}

