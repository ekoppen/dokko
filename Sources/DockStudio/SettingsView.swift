import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum SettingsTab: String, CaseIterable, Identifiable {
    case dock, icons, groups, tiles, behavior, themes, connections

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dock: return "Dock"
        case .icons: return "Icons"
        case .groups: return "Groups"
        case .tiles: return "Tiles"
        case .behavior: return "Behavior"
        case .themes: return "Themes"
        case .connections: return "Integrations"
        }
    }

    var symbol: String {
        switch self {
        case .dock: return "dock.rectangle"
        case .icons: return "square.grid.2x2"
        case .groups: return "folder"
        case .tiles: return "rectangle.split.3x1"
        case .behavior: return "wand.and.stars"
        case .themes: return "paintpalette"
        case .connections: return "link"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var store: ThemeStore
    @ObservedObject var ha = HAStore.shared
    @ObservedObject var updater = Updater.shared
    @ObservedObject var prefs = DockPrefs.shared
    @ObservedObject var dockModel = DockModel.shared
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
    @FocusState var searchFocused: Bool
    @State var paletteIndex = 0
    @State var paletteStyle: DockStyle = .glass
    @State var wallpaperPalette: Palette?
    @State var wallpaperMessage = ""

    var body: some View {
        HSplitView {
            sidebar
                .frame(minWidth: 190, idealWidth: 210, maxWidth: 260)
            detail
                .frame(minWidth: 520)
        }
        .frame(minWidth: 780, minHeight: 720)
    }

    // MARK: Theme list

    var sidebar: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Themes")
                    .font(.headline)
                Spacer()
                Text("\(store.themes.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
                Button { store.duplicateSelected() } label: {
                    Image(systemName: "plus.square.on.square")
                }
                .help("Duplicate the selected theme")

                Button { store.deleteSelected() } label: {
                    Image(systemName: "trash")
                }
                .disabled(store.themes.count <= 1)
                .help("Delete the selected theme")

                Spacer()

                Menu {
                    Button("Export theme…") { store.exportSelected() }
                    Button("Import theme…") { store.importTheme() }
                    Divider()
                    Button("Restore default themes") { store.resetToPresets() }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Import, export and restore")
            }
            .buttonStyle(.borderless)
            .padding(10)
        }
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

    var topBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                TextField("Name", text: store.binding(\.name))
                    .textFieldStyle(.plain)
                    .font(.title2.weight(.semibold))
                Text("You're editing the active theme. Changes show up immediately.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                floating.toggle()
                SettingsWindow.apply()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: floating ? "pin.fill" : "pin")
                    if floating { Text("Pinned").font(.caption) }
                }
                .foregroundColor(floating ? .accentColor : .secondary)
            }
            .buttonStyle(.borderless)
            .help("Keep this window above other apps")
            VStack(alignment: .trailing, spacing: 2) {
                Toggle("Show my dock", isOn: $store.dockEnabled)
                    .toggleStyle(.switch)
                Text("Hides the real Dock")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(SettingsTab.allCases) { t in
                VStack(spacing: 3) {
                    Image(systemName: t.symbol)
                        .font(.system(size: 18))
                    Text(t.title)
                        .font(.caption)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .foregroundColor(tab == t ? .accentColor : .secondary)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(tab == t ? Color.accentColor.opacity(0.15) : Color.clear)
                )
                .contentShape(Rectangle())
                .onTapGesture { tab = t }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    var content: some View {
        switch tab {
        case .dock: dockTab
        case .icons: iconsTab
        case .groups: groupsTab
        case .tiles: tilesTab
        case .behavior: behaviorTab
        case .themes: themesTab
        case .connections: connectionsTab
        }
    }


    // MARK: Helpers

    /// Every word of the query must appear in the name or the id.
    var searchResults: (items: [HAEntity], more: Int) {
        let words = entityFilter.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return ([], 0) }
        let matches = ha.available.filter { e in
            let hay = (e.id + " " + e.name).lowercased()
            return words.allSatisfy { hay.contains($0) }
        }
        return (Array(matches.prefix(8)), max(matches.count - 8, 0))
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

    func sectionHeader(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
    }

    func swatches(_ p: Palette) -> some View {
        let hexes = [p.background, p.surface, p.foreground, p.accent, p.secondary]
        return HStack(spacing: 6) {
            ForEach(Array(hexes.enumerated()), id: \.offset) { _, h in
                RoundedRectangle(cornerRadius: 5)
                    .fill(RGBA(hex: h).color)
                    .frame(width: 34, height: 20)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.primary.opacity(0.2)))
            }
        }
    }

    func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }

    /// Slider with an input box: values outside the slider range can be typed.
    func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
                        decimals: Int = 0) -> some View {
        HStack {
            Text(title)
            Slider(value: value, in: range)
            TextField("", value: value,
                      format: .number.precision(.fractionLength(0...decimals)))
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.roundedBorder)
                .monospacedDigit()
                .frame(width: 64)
        }
    }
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
