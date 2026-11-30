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
    @State private var updateTokenInput = ""
    @AppStorage("dockstudio.settingsFloating") private var floating = false
    @State private var tab: SettingsTab = .dock
    @State private var tokenInput = ""
    @State private var entityFilter = ""
    @State private var haPickerGroup: UUID?
    @State private var haStyleEntity: String?
    @ObservedObject var tileStore = TileStore.shared
    @State private var tilePickerID: UUID?
    @State private var iconPickerID: UUID?
    @State private var selectedTileID: UUID?
    @State private var tileFilter = ""
    @State private var tileToken = ""
    @State private var groupHAFilter = ""
    @FocusState private var searchFocused: Bool
    @State private var paletteIndex = 0
    @State private var paletteStyle: DockStyle = .glass
    @State private var wallpaperPalette: Palette?
    @State private var wallpaperMessage = ""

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

    private var sidebar: some View {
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

    private var detail: some View {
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

    private var topBar: some View {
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

    private var tabBar: some View {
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
    private var content: some View {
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

    // MARK: Tab: Dock

    @ViewBuilder
    private var dockTab: some View {
        Section {
            slider("Vertical (distance to bottom edge)", store.binding(\.bottomMargin), -150...300)
            slider("Horizontal (0 = center)", store.binding(\.offsetX), -1000...1000)
            note("A negative value lets the dock sink partly below the screen edge. You can also type an exact value in the boxes, even outside the slider range.")
        } header: {
            sectionHeader("Position", "arrow.up.and.down.and.arrow.left.and.right")
        }

        Section {
            Toggle("Fixed width", isOn: Binding(
                get: { store.theme.fixedWidth > 0 },
                set: { on in store.binding(\.fixedWidth).wrappedValue = on ? 700 : 0 }
            ))
            if store.theme.fixedWidth > 0 {
                slider("Width", store.binding(\.fixedWidth), 200...3000)
                note("If everything doesn't fit, scroll the dock horizontally with two fingers or the mouse wheel.")
            }
        } header: {
            sectionHeader("Width", "arrow.left.and.right")
        }

        Section {
            Toggle("Show dock background", isOn: store.binding(\.showBackground))
            note("Off = icons only, without bar, border and shadow.")
            if store.theme.showBackground {
                DisclosureGroup("Size, position and shape of the background") {
                    slider("Extra width", store.binding(\.bgExtraWidth), -400...800)
                    slider("Extra height", store.binding(\.bgExtraHeight), -60...300)
                    slider("Move left/right", store.binding(\.bgOffsetX), -600...600)
                    slider("Move up/down", store.binding(\.bgOffsetY), -100...300)
                    note("Only the background changes; the icons stay where they are. Extra height grows upward. Tilt makes the top narrower, like a shelf.")
                    slider("Skew (°)", store.binding(\.bgSkew), -45...45)
                    slider("Tilt back (°)", store.binding(\.bgTilt), 0...75)
                    slider("Rotation (°)", store.binding(\.bgRotation), -15...15, decimals: 1)
                    Button("Reset") {
                        for kp in [\DockTheme.bgExtraWidth, \.bgExtraHeight, \.bgOffsetX, \.bgOffsetY,
                                   \.bgSkew, \.bgTilt, \.bgRotation] {
                            store.binding(kp).wrappedValue = 0
                        }
                    }
                }
            }
        } header: {
            sectionHeader("Background", "rectangle.dashed")
        }

        Section {
            Picker("Shape", selection: store.binding(\.shape)) {
                ForEach(DockShape.allCases) { Text($0.label).tag($0) }
            }
            slider("Corner radius", store.binding(\.cornerRadius), 0...50)
        } header: {
            sectionHeader("Shape", "square.on.circle")
        }
        .disabled(!store.theme.showBackground)

        Section {
            ColorPicker("Color", selection: store.colorBinding(\.colorA), supportsOpacity: true)
            Toggle("Gradient", isOn: store.binding(\.useGradient))
            if store.theme.useGradient {
                ColorPicker("Second color", selection: store.colorBinding(\.colorB), supportsOpacity: true)
            }
            Toggle("Translucent blur (glass)", isOn: store.binding(\.useBlur))
        } header: {
            sectionHeader("Color", "paintbrush")
        }
        .disabled(!store.theme.showBackground)

        Section {
            ColorPicker("Border color", selection: store.colorBinding(\.borderColor), supportsOpacity: true)
            slider("Border width", store.binding(\.borderWidth), 0...8, decimals: 1)
            slider("Shadow", store.binding(\.shadowRadius), 0...40)
        } header: {
            sectionHeader("Border and shadow", "square.dashed")
        }
        .disabled(!store.theme.showBackground)
    }

    // MARK: Tab: Icons

    @ViewBuilder
    private var iconsTab: some View {
        Section {
            slider("Icon size", store.binding(\.iconSize), 24...96)
            slider("Space between icons", store.binding(\.spacing), 0...30)
        } header: {
            sectionHeader("Sizes", "arrow.up.left.and.arrow.down.right")
        }

        Section {
            slider("Top", store.binding(\.paddingTop), 0...40)
            slider("Bottom", store.binding(\.paddingBottom), 0...40)
            slider("Left", store.binding(\.paddingLeft), 0...60)
            slider("Right", store.binding(\.paddingRight), 0...60)
        } header: {
            sectionHeader("Padding inside the dock", "rectangle.inset.filled")
        }

        Section {
            Picker("Icon shape", selection: store.binding(\.iconShape)) {
                ForEach(IconShape.allCases) { Text($0.label).tag($0) }
            }
            Toggle("Background behind icons", isOn: store.binding(\.iconBackgroundEnabled))
            if store.theme.iconBackgroundEnabled {
                ColorPicker("Background color", selection: store.colorBinding(\.iconBackgroundColor), supportsOpacity: true)
            }
            slider("Icon inset", store.binding(\.iconInset), 0...20)
            slider("Shadow under icons", store.binding(\.iconShadow), 0...20)
            slider("Tint with theme color", store.binding(\.iconTint), 0...1, decimals: 2)
            Toggle("Also color tiles", isOn: store.binding(\.tintTiles))
            note("Uses the accent color of the theme (Themes tab > Colors of this theme). Right-click an app in the dock > Change icon for a custom image or symbol.")
        } header: {
            sectionHeader("Icon shape", "app")
        }

        Section {
            Toggle("Show name on hover", isOn: store.binding(\.showLabels))
            ColorPicker("Running indicator color", selection: store.colorBinding(\.indicatorColor), supportsOpacity: true)
        } header: {
            sectionHeader("Labels and indicator", "tag")
        }
    }

    // MARK: Tab: Behavior

    @ViewBuilder
    private var behaviorTab: some View {
        Section {
            slider("Magnification (1 = off)", store.binding(\.magnification), 1...2.5, decimals: 2)
            slider("Magnification range", store.binding(\.magnificationRange), 0.5...4, decimals: 1)
        } header: {
            sectionHeader("Magnification", "plus.magnifyingglass")
        }

        Section {
            Toggle("Glow behind the icon", isOn: store.binding(\.glowEnabled))
            if store.theme.glowEnabled {
                ColorPicker("Glow color", selection: store.colorBinding(\.glowColor), supportsOpacity: true)
                slider("Glow size", store.binding(\.glowSize), 0.6...2.5, decimals: 1)
                slider("Glow intensity", store.binding(\.glowIntensity), 0...1, decimals: 2)
            }
            Toggle("Dim other icons", isOn: store.binding(\.dimOthers))
            if store.theme.dimOthers {
                slider("Dim amount", store.binding(\.dimAmount), 0...0.95, decimals: 2)
                Toggle("Also desaturate", isOn: store.binding(\.dimDesaturate))
            }
        } header: {
            sectionHeader("Hover effects", "sparkles")
        }

        Section {
            slider("Response", store.binding(\.animResponse), 0.05...0.8, decimals: 2)
            slider("Damping (low = more wobble)", store.binding(\.animDamping), 0.3...1, decimals: 2)
            Toggle("Bounce when opening an app", isOn: store.binding(\.launchBounce))
            slider("Hide/show duration (sec)", store.binding(\.fadeDuration), 0...1, decimals: 2)
        } header: {
            sectionHeader("Animation", "waveform.path")
        }

        Section {
            Picker("Behavior", selection: $store.windowMode) {
                ForEach(WindowMode.allCases) { Text($0.label).tag($0) }
            }
            switch store.windowMode {
            case .none:
                note("Windows can overlap the dock.")
            case .reserve:
                note("Windows are shrunk or moved up so they stay clear of the dock.")
            case .smartHide:
                note("The dock hides when a window covers it. Move the mouse to the bottom of the screen to bring it back.")
            }
            if !WindowAvoider.isTrusted {
                Text("Access needed: enable Dokko (or Terminal, if you started it with swift run) under Privacy & Security > Accessibility.")
                    .font(.caption).foregroundStyle(.orange)
                HStack {
                    Button("Request access") { WindowAvoider.requestTrust() }
                    Button("Open System Settings") { WindowAvoider.openSystemSettings() }
                    Button("Check again") { store.objectWillChange.send() }
                }
            }
        } header: {
            sectionHeader("Other apps' windows", "macwindow")
        }

        Section {
            updatesSection
        } header: {
            sectionHeader("Updates", "arrow.down.circle")
        }
    }

    @ViewBuilder
    private var updatesSection: some View {
        LabeledContent("Current version", value: updater.currentVersion)
        Toggle("Check for updates at launch", isOn: $updater.autoCheck)
        HStack {
            Button("Check for updates") { Task { await updater.check() } }
                .disabled(updater.busy)
            if let v = updater.availableVersion {
                Button("Install \(v)") { Task { await updater.install() } }
                    .disabled(updater.busy)
            }
            if updater.busy { ProgressView().controlSize(.small) }
        }
        if !updater.status.isEmpty { note(updater.status) }
        SecureField("GitHub token (only needed for a private repo)", text: $updateTokenInput)
            .textFieldStyle(.roundedBorder)
        HStack {
            Button("Save token") { updater.saveToken(updateTokenInput); updateTokenInput = "" }
                .disabled(updateTokenInput.isEmpty)
            if updater.tokenSaved {
                Button("Remove token") { updater.saveToken("") }
            }
        }
        note(updater.tokenSaved ? "The token is stored in your keychain."
             : "Create a fine-grained token with read access (Contents) for this repo only.")
    }

    // MARK: Tab: Themes

    @ViewBuilder
    private var themesTab: some View {
        Section {
            ColorPicker("Background", selection: paletteColor(\.background), supportsOpacity: false)
            ColorPicker("Surface", selection: paletteColor(\.surface), supportsOpacity: false)
            ColorPicker("Text", selection: paletteColor(\.foreground), supportsOpacity: false)
            ColorPicker("Accent", selection: paletteColor(\.accent), supportsOpacity: false)
            ColorPicker("Secondary accent", selection: paletteColor(\.secondary), supportsOpacity: false)
            Menu("Apply palette to this theme") {
                ForEach(Palettes.all, id: \.name) { np in
                    Button(np.name) { applyPalette(np.palette) }
                }
                if let wp = wallpaperPalette {
                    Divider()
                    Button("My wallpaper") { applyPalette(wp) }
                }
            }
            note("The palette of the active theme. Pick a theme on the left for its style, then apply a palette for its colors. Dock colors that match a palette color change with it. The accent is also used for tinted icons, tiles, Home Assistant lights and hooks.")
        } header: {
            sectionHeader("Colors of this theme", "paintpalette")
        }

        Section {
            Picker("Palette", selection: $paletteIndex) {
                ForEach(Array(Palettes.all.enumerated()), id: \.offset) { i, p in
                    Text(p.name).tag(i)
                }
            }
            swatches(Palettes.all[paletteIndex].palette)
            Picker("Style", selection: $paletteStyle) {
                ForEach(DockStyle.allCases) { Text($0.label).tag($0) }
            }
            Button("Create dock theme from palette") {
                store.createFromPalette(Palettes.all[paletteIndex], style: paletteStyle)
            }
            note("Adds a new theme to the list. You can then adjust it further.")
        } header: {
            sectionHeader("New theme from a palette", "swatchpalette")
        }

        Section {
            Button("Read colors from my wallpaper") {
                if let url = WallpaperPalette.currentWallpaperURL(),
                   let p = WallpaperPalette.extract(from: url) {
                    wallpaperPalette = p
                    wallpaperMessage = ""
                } else {
                    wallpaperPalette = nil
                    wallpaperMessage = "Couldn't read the wallpaper (moving Aerial wallpapers are not supported)."
                }
            }
            if let wp = wallpaperPalette {
                swatches(wp)
                Button("Create dock theme from wallpaper (style above)") {
                    store.createFromPalette(NamedPalette(name: "Wallpaper", palette: wp), style: paletteStyle)
                }
            }
            if !wallpaperMessage.isEmpty { note(wallpaperMessage) }
            Toggle("Follow wallpaper automatically", isOn: $store.followWallpaper)
            if store.followWallpaper {
                Picker("Apply to", selection: $store.followApplyToCurrent) {
                    Text("The selected theme").tag(true)
                    Text("A separate \"Wallpaper (auto)\" theme").tag(false)
                }
                if store.followApplyToCurrent {
                    note("On every wallpaper change, its colors are applied to the selected theme; the style stays. Dynamic wallpapers follow dark mode or the time of day. Moving (Aerial) wallpapers can't be read.")
                } else {
                    Picker("Style when following", selection: $store.followStyle) {
                        ForEach(DockStyle.allCases) { Text($0.label).tag($0) }
                    }
                    note("On every wallpaper change, the \"Wallpaper (auto)\" theme is recreated and selected. Your edits to it are overwritten; duplicate the theme to keep them.")
                }
            }
        } header: {
            sectionHeader("New theme from your wallpaper", "photo")
        }

        Section {
            note("Folder: ~/.config/dockstudio/themes. Plain JSON files, handy for your dotfiles.")
            HStack {
                Button("Open folder") { store.openThemesFolder() }
                Button("Reload from folder") { store.loadFromFolder() }
                Button("Save all themes") { store.saveAllToFolder() }
            }
            if !store.status.isEmpty { note(store.status) }
        } header: {
            sectionHeader("Themes as files", "doc.text")
        }
    }

    // MARK: Tab: Groups

    @ViewBuilder
    private var groupsTab: some View {
        Section {
            note("A group appears as a single icon in the dock. Click it to see its contents. Add apps and Home Assistant actions by dragging them onto the group, via right-click 'Add to group', or below.")
            Button("New group") { prefs.newGroup(with: nil) }
        } header: {
            sectionHeader("Groups", "folder")
        }

        ForEach($prefs.groups) { $g in
            Section {
                TextField("Name", text: $g.name)
                Picker("Layout", selection: $g.style.layout) {
                    Text("Grid").tag(GroupLayout.grid)
                    Text("List").tag(GroupLayout.list)
                }
                .pickerStyle(.segmented)
                if g.style.layout == .grid {
                    Stepper(value: $g.style.columns, in: 0...8) {
                        Text("Columns: " + (g.style.columns == 0 ? "automatic" : "\(g.style.columns)"))
                    }
                }
                slider("Icon size", $g.style.iconSize, 28...100)
                Toggle("Show names", isOn: $g.style.showNames)
                Picker("Background", selection: $g.style.background) {
                    Text("Theme").tag(GroupBackground.theme)
                    Text("Glass").tag(GroupBackground.glass)
                    Text("None").tag(GroupBackground.none)
                }
                ForEach(g.members, id: \.self) { path in
                    HStack {
                        Image(nsImage: memberIcon(path))
                            .resizable()
                            .frame(width: 22, height: 22)
                        Text(memberName(path))
                        Spacer()
                        Button {
                            prefs.move(path, in: g.id, by: -1)
                        } label: {
                            Image(systemName: "chevron.up")
                        }
                        .buttonStyle(.borderless)
                        .disabled(g.members.first == path)
                        Button {
                            prefs.move(path, in: g.id, by: 1)
                        } label: {
                            Image(systemName: "chevron.down")
                        }
                        .buttonStyle(.borderless)
                        .disabled(g.members.last == path)
                        Button {
                            prefs.remove(path, from: g.id)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                    }
                }
                Menu("Add app or action") {
                    ForEach(dockModel.items.filter { $0.groupID == nil && !$0.isTrash }) { app in
                        Button(app.name) { prefs.add(app.id, to: g.id) }
                    }
                }
                Button("Choose app from disk…") { pickApps(for: g.id) }
                Button("Find Home Assistant action…") {
                    groupHAFilter = ""
                    haPickerGroup = g.id
                }
                .popover(isPresented: Binding(
                    get: { haPickerGroup == g.id },
                    set: { on in if !on, haPickerGroup == g.id { haPickerGroup = nil } }
                ), arrowEdge: .bottom) {
                    haPicker(for: g.id)
                }
                Button("Delete group", role: .destructive) { prefs.delete(g.id) }
            } header: {
                sectionHeader(g.name, "folder")
            }
        }
    }

    // MARK: HA icons

    private var haStyleBinding: Binding<HAIconStyle> {
        Binding(get: { ha.config.iconStyle ?? HAIconStyle() },
                set: { ha.config.iconStyle = $0 })
    }

    private func haColorBinding(_ kp: WritableKeyPath<HAIconStyle, RGBA>) -> Binding<Color> {
        Binding(get: { (ha.config.iconStyle ?? HAIconStyle())[keyPath: kp].color },
                set: {
                    var st = ha.config.iconStyle ?? HAIconStyle()
                    st[keyPath: kp] = RGBA(color: $0)
                    ha.config.iconStyle = st
                })
    }

    @ViewBuilder
    private var haStyleSection: some View {
        HStack(spacing: 14) {
            ForEach(Array([("light", true), ("light", false), ("switch", true), ("scene", true),
                           ("lock", false), ("fan", true)].enumerated()), id: \.offset) { _, s in
                Image(nsImage: HAIcon.make(domain: s.0, on: s.1))
                    .resizable()
                    .frame(width: 40, height: 40)
            }
        }
        Picker("Icon background", selection: haStyleBinding.tile) {
            Text("Rounded").tag(HATile.rounded)
            Text("Circle").tag(HATile.circle)
            Text("Symbol only").tag(HATile.none)
        }
        .pickerStyle(.segmented)
        Toggle("'On' color from the theme accent", isOn: haStyleBinding.useThemeAccent)
        if !haStyleBinding.wrappedValue.useThemeAccent {
            ColorPicker("Color when on", selection: haColorBinding(\.onColor), supportsOpacity: false)
        }
        ColorPicker("Color when off", selection: haColorBinding(\.offColor), supportsOpacity: false)
        Toggle("Gradient", isOn: haStyleBinding.gradient)
        slider("Symbol size", haStyleBinding.glyphSize, 0.3...0.8, decimals: 2)
        note("Pick a custom symbol and color per entity with the brush icon in the list below.")
    }

    private func styleButton(_ id: String) -> some View {
        Button { haStyleEntity = id } label: { Image(systemName: "paintbrush") }
            .buttonStyle(.borderless)
            .help("Change symbol and color")
            .popover(isPresented: Binding(
                get: { haStyleEntity == id },
                set: { on in if !on, haStyleEntity == id { haStyleEntity = nil } }
            ), arrowEdge: .bottom) {
                entityStyleEditor(id)
            }
    }

    private func updateEntity(_ id: String, _ change: (inout HADockEntity) -> Void) {
        if let i = ha.config.dockEntities.firstIndex(where: { $0.id == id }) {
            change(&ha.config.dockEntities[i])
        } else if var list = ha.config.groupEntities, let i = list.firstIndex(where: { $0.id == id }) {
            change(&list[i])
            ha.config.groupEntities = list
        }
    }

    private func entityStyleEditor(_ id: String) -> some View {
        let e = (ha.config.dockEntities + (ha.config.groupEntities ?? [])).first { $0.id == id }
        let symbols = ["lightbulb.fill", "lamp.floor.fill", "lamp.desk.fill", "power", "fan.fill", "lock.fill",
                       "sparkles", "moon.fill", "sun.max.fill", "tv.fill", "speaker.wave.2.fill",
                       "thermometer.medium", "door.garage.closed", "blinds.horizontal.closed",
                       "bed.double.fill", "sofa.fill", "house.fill", "bolt.fill"]
        return VStack(alignment: .leading, spacing: 10) {
            Text(e?.name ?? id).font(.headline)
            HStack {
                Image(nsImage: HAIcon.make(domain: e?.domain ?? "switch", on: true,
                                           symbol: e?.symbol, color: e?.color))
                    .resizable().frame(width: 44, height: 44)
                Image(nsImage: HAIcon.make(domain: e?.domain ?? "switch", on: false,
                                           symbol: e?.symbol, color: e?.color))
                    .resizable().frame(width: 44, height: 44)
            }
            TextField("SF Symbol name, e.g. lamp.floor.fill", text: Binding(
                get: { e?.symbol ?? "" },
                set: { v in updateEntity(id) { $0.symbol = v.isEmpty ? nil : v } }
            ))
            .textFieldStyle(.roundedBorder)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(34)), count: 6), spacing: 6) {
                ForEach(symbols, id: \.self) { name in
                    Button { updateEntity(id) { $0.symbol = name } } label: {
                        Image(systemName: name).frame(width: 30, height: 26)
                    }
                    .buttonStyle(.bordered)
                }
            }
            Toggle("Custom color", isOn: Binding(
                get: { e?.color != nil },
                set: { on in updateEntity(id) { $0.color = on ? (ha.config.iconStyle ?? HAIconStyle()).onColor : nil } }
            ))
            if e?.color != nil {
                ColorPicker("Color when on", selection: Binding(
                    get: { e?.color?.color ?? .yellow },
                    set: { c in updateEntity(id) { $0.color = RGBA(color: c) } }
                ), supportsOpacity: false)
            }
            Button("Reset to default") {
                updateEntity(id) { $0.symbol = nil; $0.color = nil }
            }
        }
        .padding(14)
        .frame(width: 280)
    }

    private func haEntity(for path: String) -> HADockEntity? {
        guard path.hasPrefix("ha:") else { return nil }
        let id = String(path.dropFirst(3))
        return (ha.config.dockEntities + (ha.config.groupEntities ?? [])).first { $0.id == id }
    }

    private func pickApps(for gid: UUID) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.message = "Choose the apps for this group"
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK {
            for u in panel.urls { prefs.add(u.standardizedFileURL.path, to: gid) }
        }
    }

    private func haPicker(for gid: UUID) -> some View {
        let words = groupHAFilter.lowercased().split(separator: " ").map(String.init)
        let matches: [HAEntity] = words.isEmpty ? [] : Array(ha.available.filter { e in
            let hay = (e.id + " " + e.name).lowercased()
            return words.allSatisfy { hay.contains($0) }
        }.prefix(8))
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Search entity, e.g. living room", text: $groupHAFilter)
                    .textFieldStyle(.roundedBorder)
                Button { ha.fetchEntities() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .help("Reload entities")
            }
            if ha.available.isEmpty {
                Text(ha.tokenSaved ? "No entities yet. Click refresh."
                                   : "Save a token under Integrations first.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if words.isEmpty {
                Text("Type to search \(ha.available.count) entities.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if matches.isEmpty {
                Text("No results.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(matches) { e in
                Button {
                    ha.addGroupEntity(e)
                    prefs.add("ha:\(e.id)", to: gid)
                    haPickerGroup = nil
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: HAIcon.symbol(for: e.domain)).frame(width: 22)
                        VStack(alignment: .leading) {
                            Text(e.name)
                            Text(e.id).font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .frame(width: 340)
        .onAppear {
            if ha.available.isEmpty && ha.tokenSaved && ha.config.enabled { ha.fetchEntities() }
        }
    }

    private func memberName(_ path: String) -> String {
        if path.hasPrefix("ha:") { return haEntity(for: path)?.name ?? String(path.dropFirst(3)) }
        return FileManager.default.displayName(atPath: path)
    }

    private func memberIcon(_ path: String) -> NSImage {
        if path.hasPrefix("ha:") {
            let e = haEntity(for: path)
            return HAIcon.make(domain: e?.domain ?? "switch", on: false, symbol: e?.symbol, color: e?.color)
        }
        return NSWorkspace.shared.icon(forFile: path)
    }

    // MARK: Tab: Tiles

    private func sideThemePicker(_ title: String, _ selection: Binding<UUID?>) -> some View {
        Picker(title, selection: selection) {
            Text("Same as main dock").tag(UUID?.none)
            ForEach(store.themes) { th in
                Text(th.name).tag(UUID?.some(th.id))
            }
        }
    }

    /// Empty (nil) means: same as the distance to the bottom edge.
    private func edgeBinding(_ kp: ReferenceWritableKeyPath<TileStore, Double?>) -> Binding<Double> {
        Binding(get: { tileStore[keyPath: kp] ?? max(store.theme.bottomMargin, 0) },
                set: { tileStore[keyPath: kp] = $0 })
    }

    private func applyPalette(_ p: Palette) {
        if let i = store.selectedIndex { store.themes[i].applyPalette(p) }
    }

    private func paletteColor(_ kp: WritableKeyPath<Palette, String>) -> Binding<Color> {
        Binding(get: { RGBA(hex: store.theme.effectivePalette[keyPath: kp]).color },
                set: { c in
                    if let i = store.selectedIndex { store.themes[i].setPaletteColor(kp, to: RGBA(color: c)) }
                })
    }

    @ViewBuilder
    private var tilesTab: some View {
        Section {
            Toggle("Show tiles", isOn: $tileStore.enabled)
            sideThemePicker("Style left", $tileStore.leftTheme)
            sideThemePicker("Style right", $tileStore.rightTheme)
            DisclosureGroup("Spacing") {
                slider("To dock, left", $tileStore.gapLeft, 0...400)
                slider("To dock, right", $tileStore.gapRight, 0...400)
                slider("To screen edge, left", edgeBinding(\.edgeLeft), 0...800)
                slider("To screen edge, right", edgeBinding(\.edgeRight), 0...800)
            }
            Menu("New tile") {
                Button("3D print progress (Home Assistant)") { addTile(.printer) }
                Button("VPN status") { addTile(.vpn) }
                Button("Claude usage (local logs)") { addTile(.claude) }
                Button("CPU") { addTile(.cpu) }
                Button("Battery") { addTile(.battery) }
                Divider()
                Button("Clock") { addTile(.clock) }
                Button("Weather") { addTile(.weather) }
                Divider()
                Button("Button: open folder") { addTile(.folder) }
                Button("Button: connect to server") { addTile(.server) }
                Button("Input field: go to folder") { addTile(.goTo) }
                Button("Input field: connect to server") { addTile(.connect) }
                Divider()
                Button("Custom shell command") { addTile(.command) }
                Button("URL with JSON") { addTile(.url) }
            }
            note("A side appears as soon as it has a tile. Tiles are the size of your dock icons. Use 'On click' to turn any tile into a button.")
        } header: {
            sectionHeader("Second dock", "rectangle.split.3x1")
        }

        Section {
            tileLayout
            if tileStore.tiles.isEmpty {
                note("No tiles yet. Add one with 'New tile'.")
            } else {
                note("Click a tile to edit it.")
            }
        } header: {
            sectionHeader("Tiles", "square.grid.2x2")
        }

        if let tile = tileStore.tiles.first(where: { $0.id == selectedTileID }) {
            // Bind by id instead of index: safe if the tile was just deleted.
            tileDetail(Binding(
                get: { tileStore.tiles.first { $0.id == tile.id } ?? tile },
                set: { v in
                    if let i = tileStore.tiles.firstIndex(where: { $0.id == tile.id }) { tileStore.tiles[i] = v }
                }
            ))
        }
    }

    // MARK: Tiles: grid

    private func addTile(_ p: TileStore.Preset) {
        tileStore.add(p)
        selectedTileID = tileStore.tiles.last?.id
    }

    /// Grid of all tiles; click a card to edit that tile.
    private var tileLayout: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 10)], spacing: 10) {
            ForEach(tileStore.tiles) { tile in
                tileCard(tile)
            }
        }
        .padding(.vertical, 4)
    }

    private func tileCard(_ tile: TileConfig) -> some View {
        let selected = tile.id == selectedTileID
        let place = (tile.side == .left ? "Left" : "Right") + (tile.edge ? ", screen edge" : ", next to dock")
        return Button { selectedTileID = selected ? nil : tile.id } label: {
            VStack(spacing: 6) {
                // Plain symbol in system colors: the dock theme's colors are hard to read here.
                TileGlyph(name: tile.symbol.isEmpty || tile.kind == .clock ? "clock" : tile.symbol,
                          size: 24, color: .primary)
                    .frame(width: 36, height: 36)
                Text(tile.title.isEmpty ? tile.kind.label : tile.title)
                    .font(.caption).lineLimit(1).truncationMode(.middle)
                Text(place)
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10)
                .fill(Color.secondary.opacity(selected ? 0.14 : 0.06)))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .stroke(selected ? Color.accentColor : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Tiles: settings of the selected tile

    @ViewBuilder
    private func tileDetail(_ b: Binding<TileConfig>) -> some View {
        let t = b.wrappedValue
        Section {
            TextField("Title", text: b.title)
            Picker("Side", selection: b.side) {
                Text("Left").tag(TileSide.left)
                Text("Right").tag(TileSide.right)
            }
            .pickerStyle(.segmented)
            Toggle("At the screen edge, apart from the dock", isOn: b.edge)
            Picker("Source", selection: b.kind) {
                ForEach(TileKind.allCases) { Text($0.label).tag($0) }
            }
            tileSourceFields(b)
            if t.kind.choosesDisplay {
                Picker("Display", selection: b.display) {
                    Text("Value").tag(TileDisplay.value)
                    Text("Ring").tag(TileDisplay.ring)
                    Text("Status").tag(TileDisplay.status)
                }
                .pickerStyle(.segmented)
            }
            if t.kind.hasInterval {
                Stepper(value: b.interval, in: 5...3600, step: t.kind == .weather ? 60 : 5) {
                    Text("Refresh every \(Int(t.interval)) s")
                }
            }
            HStack {
                Button { tileStore.move(t.id, by: -1) } label: { Image(systemName: "chevron.left") }
                    .help("Move left")
                Button { tileStore.move(t.id, by: 1) } label: { Image(systemName: "chevron.right") }
                    .help("Move right")
                Spacer()
                Button("Delete tile", role: .destructive) {
                    selectedTileID = nil
                    tileStore.tiles.removeAll { $0.id == t.id }
                }
            }
        } header: {
            sectionHeader(t.title.isEmpty ? "Tile" : t.title, "square.grid.2x2")
        }

        Section {
            if t.kind != .clock {
                HStack {
                    TextField("Symbol: SF Symbol or mdi:name", text: b.symbol)
                        .textFieldStyle(.roundedBorder)
                    TileGlyph(name: t.symbol, size: 18, color: .primary)
                        .frame(width: 26, height: 26)
                    Button("Search…") { iconPickerID = t.id }
                        .popover(isPresented: Binding(
                            get: { iconPickerID == t.id },
                            set: { on in if !on, iconPickerID == t.id { iconPickerID = nil } }
                        ), arrowEdge: .bottom) {
                            IconPickerView(current: t.symbol) { name in
                                b.wrappedValue.symbol = name
                                iconPickerID = nil
                            }
                        }
                }
            }
            if t.kind.hasNumericValue {
                TextField("Unit, e.g. %", text: b.unit)
            }
            if t.display == .ring && t.kind.hasNumericValue {
                slider("Ring empty at", b.lo, -100...1000)
                slider("Ring full at", b.hi, 0...1000)
            }
            Toggle("Custom color", isOn: Binding(
                get: { t.color != nil },
                set: { on in b.wrappedValue.color = on ? RGBA(0.35, 0.8, 1.0) : nil }
            ))
            if t.color != nil {
                ColorPicker("Color", selection: Binding(
                    get: { t.color?.color ?? .blue },
                    set: { b.wrappedValue.color = RGBA(color: $0) }
                ), supportsOpacity: false)
            }
        } header: {
            sectionHeader("Appearance", "paintbrush")
        }

        Section {
            Picker("On click", selection: b.action) {
                ForEach(TileAction.allCases) { Text($0.label).tag($0) }
            }
            if t.action != .none {
                HStack {
                    TextField(t.action.placeholder, text: b.actionTarget)
                        .textFieldStyle(.roundedBorder)
                    if t.action == .folder {
                        Button("Choose…") { pickTileFolder(b) }
                    }
                }
                if t.action == .ha {
                    note("Scenes, scripts and buttons are run; switches and lights are toggled.")
                }
                if t.action == .goTo || t.action == .connect {
                    note("This is prefilled when the input field opens. Enter = open, Esc = close.")
                }
                HotKeyField(key: b.hotkey)
            }
        } header: {
            sectionHeader("On click", "cursorarrow.click")
        }
    }

    @ViewBuilder
    private func tileSourceFields(_ t: Binding<TileConfig>) -> some View {
        switch t.wrappedValue.kind {
        case .ha:
            HStack {
                TextField("Entity, e.g. sensor.printer_progress", text: t.entity)
                    .textFieldStyle(.roundedBorder)
                Button("Search…") {
                    tileFilter = ""
                    tilePickerID = t.wrappedValue.id
                }
                .popover(isPresented: Binding(
                    get: { tilePickerID == t.wrappedValue.id },
                    set: { on in if !on, tilePickerID == t.wrappedValue.id { tilePickerID = nil } }
                ), arrowEdge: .bottom) {
                    tileEntityPicker(t)
                }
            }
            note("The entity's value is fetched every few seconds. Numbers get a unit and a ring; other values (on/off, home/away) are shown as words.")
        case .shell:
            TextField("Command", text: t.command)
                .textFieldStyle(.roundedBorder)
            note("The first line of output is shown. With 'text|42' the ring fills to 42%. The command runs in zsh and may take up to 15 seconds.")
        case .http:
            TextField("URL, e.g. http://printer.local/printer/objects/query?display_status", text: t.url)
                .textFieldStyle(.roundedBorder)
            TextField("Path in the JSON, e.g. result.status.display_status.progress", text: t.jsonPath)
                .textFieldStyle(.roundedBorder)
            SecureField("Bearer token (optional)", text: $tileToken)
                .textFieldStyle(.roundedBorder)
            HStack {
                Button("Save token") {
                    tileStore.setToken(tileToken, for: t.wrappedValue.id)
                    tileToken = ""
                }
                .disabled(tileToken.isEmpty)
                if tileStore.token(for: t.wrappedValue.id) != nil {
                    Button("Remove token") { tileStore.setToken("", for: t.wrappedValue.id) }
                }
            }
            note("For a number from 0 to 1, like Moonraker's progress, set 'Ring full at' = 1.")
        case .vpn:
            note("Shows 'On' as soon as a VPN connection is active, including apps like WireGuard or Tailscale.")
        case .system:
            Picker("Metric", selection: t.metric) {
                ForEach(SystemMetric.allCases) { Text($0.label).tag($0) }
            }
        case .clock:
            Picker("Time zone", selection: t.timezone) {
                Text("Local time").tag("")
                ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { Text($0).tag($0) }
            }
            note("For another time zone, the tile shows its title (for example the city) instead of the date.")
        case .weather:
            TextField("Place, e.g. London", text: t.place)
                .textFieldStyle(.roundedBorder)
            note("Temperature and conditions via Open-Meteo. No account or key needed.")
        case .button:
            note("This tile only shows a symbol and a title. Choose below what a click does.")
        case .claude:
            Picker("Period", selection: t.period) {
                Text("Today").tag(ClaudePeriod.day)
                Text("Last 7 days").tag(ClaudePeriod.week)
            }
            .pickerStyle(.segmented)
            slider("Ring budget (tokens, 0 = none)", t.hi, 0...50_000_000)
            note("Counts input, output and cache creation from the local Claude Code logs in ~/.claude. This is Claude Code usage on this Mac only.")
        }
    }

    private func pickTileFolder(_ t: Binding<TileConfig>) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            t.wrappedValue.actionTarget = url.path
        }
    }

    private func tileEntityPicker(_ t: Binding<TileConfig>) -> some View {
        let words = tileFilter.lowercased().split(separator: " ").map(String.init)
        let matches: [HAEntity] = words.isEmpty ? [] : Array(ha.available.filter { e in
            let hay = (e.id + " " + e.name).lowercased()
            return words.allSatisfy { hay.contains($0) }
        }.prefix(8))
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Search entity, e.g. printer", text: $tileFilter)
                    .textFieldStyle(.roundedBorder)
                Button { ha.fetchEntities() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
            }
            if ha.available.isEmpty {
                Text(ha.tokenSaved ? "No entities yet. Click refresh."
                                   : "Save a token under Integrations first.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if words.isEmpty {
                Text("Type to search \(ha.available.count) entities.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if matches.isEmpty {
                Text("No results.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(matches) { e in
                Button {
                    t.wrappedValue.entity = e.id
                    if t.wrappedValue.title == "Tile" || t.wrappedValue.title == "Tegel" || t.wrappedValue.title == "Print" {
                        t.wrappedValue.title = e.name
                    }
                    tilePickerID = nil
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: HAIcon.symbol(for: e.domain)).frame(width: 22)
                        VStack(alignment: .leading) {
                            Text(e.name)
                            Text(e.id).font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .frame(width: 340)
        .onAppear {
            if ha.available.isEmpty && ha.tokenSaved && ha.config.enabled { ha.fetchEntities() }
        }
    }

    // MARK: Tab: Integrations

    @ViewBuilder
    private var connectionsTab: some View {
        Section {
            Toggle("Run scripts on theme change", isOn: $store.hooksEnabled)
            note("Scripts in ~/.config/dockstudio/hooks get the colors as variables (DOCKSTUDIO_BG, _FG, _ACCENT, …). Only executable files (chmod +x) run.")
            HStack {
                Button("Open hooks folder") {
                    HookRunner.ensureFolder()
                    NSWorkspace.shared.open(HookRunner.folder)
                }
                Button("Run hooks now") {
                    HookRunner.run(theme: store.theme, force: true)
                }
            }
        } header: {
            sectionHeader("Hooks on theme change", "terminal")
        }

        Section {
            Toggle("Use Home Assistant", isOn: $ha.config.enabled)
            TextField("URL", text: $ha.config.baseURL)
            SecureField("Long-lived access token", text: $tokenInput)
            HStack {
                Button("Save token") {
                    ha.saveToken(tokenInput)
                    tokenInput = ""
                }
                .disabled(tokenInput.isEmpty)
                Button("Test connection") { ha.testConnection() }
            }
            note(ha.tokenSaved
                 ? "The token is stored in the Keychain."
                 : "No token yet. Create one in Home Assistant: Profile > Security > Long-lived access tokens.")
            if !ha.status.isEmpty { note(ha.status) }
        } header: {
            sectionHeader("Home Assistant", "house")
        }

        Section {
            haStyleSection
        } header: {
            sectionHeader("HA icon appearance", "paintbrush")
        }

        Section {
            if ha.config.dockEntities.isEmpty && ha.config.themeLights.isEmpty && ha.config.themeScene.isEmpty {
                note("Nothing chosen yet. Search for a light, switch or scene below.")
            }
            ForEach(ha.config.dockEntities) { e in
                HStack {
                    selectedRow(symbol: e.symbol ?? HAIcon.symbol(for: e.domain), title: e.name, subtitle: e.id, badge: "Dock") {
                        ha.config.dockEntities.removeAll { $0.id == e.id }
                    }
                    styleButton(e.id)
                }
            }
            ForEach(ha.config.groupEntities ?? []) { e in
                HStack {
                    selectedRow(symbol: e.symbol ?? HAIcon.symbol(for: e.domain), title: e.name, subtitle: e.id, badge: "Group") {
                        ha.config.groupEntities?.removeAll { $0.id == e.id }
                        for g in prefs.groups { prefs.remove("ha:\(e.id)", from: g.id) }
                    }
                    styleButton(e.id)
                }
            }
            ForEach(ha.config.themeLights, id: \.self) { id in
                selectedRow(symbol: "lightbulb", title: ha.available.first { $0.id == id }?.name ?? id,
                            subtitle: id, badge: "Theme") {
                    ha.config.themeLights.removeAll { $0 == id }
                }
            }
            if !ha.config.themeScene.isEmpty {
                selectedRow(symbol: "sparkles",
                            title: ha.available.first { $0.id == ha.config.themeScene }?.name ?? ha.config.themeScene,
                            subtitle: ha.config.themeScene, badge: "Theme scene") {
                    ha.config.themeScene = ""
                }
            }
        } header: {
            sectionHeader("Chosen entities", "checklist")
        }

        Section {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search entity, e.g. living room or light.", text: $entityFilter)
                    .textFieldStyle(.roundedBorder)
                    .focused($searchFocused)
                    .onAppear {
                        if ha.available.isEmpty && ha.tokenSaved && ha.config.enabled { ha.fetchEntities() }
                    }
                if !entityFilter.isEmpty {
                    Button { entityFilter = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                }
                Button { ha.fetchEntities() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .help("Reload entities")
            }

            if ha.available.isEmpty {
                note(ha.tokenSaved
                     ? "No entities loaded yet. Check the connection above and click refresh."
                     : "Save a token first to search.")
            } else if entityFilter.trimmingCharacters(in: .whitespaces).isEmpty {
                note("Type to search \(ha.available.count) entities.")
            } else {
                let found = searchResults
                if found.items.isEmpty {
                    note("No results.")
                }
                ForEach(found.items) { e in
                    HStack(spacing: 8) {
                        Image(systemName: HAIcon.symbol(for: e.domain))
                            .frame(width: 22)
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading) {
                            Text(e.name)
                            Text(e.id).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle(isOn: ha.dockBinding(e)) { Text("Dock") }
                            .toggleStyle(.button)
                        if e.domain == "light" {
                            Toggle(isOn: ha.lightBinding(e.id)) { Text("Theme") }
                                .toggleStyle(.button)
                        }
                        if e.domain == "scene" {
                            Toggle(isOn: ha.sceneBinding(e.id)) { Text("Theme scene") }
                                .toggleStyle(.button)
                        }
                    }
                    .controlSize(.small)
                }
                if found.more > 0 {
                    note("\(found.more) more results. Make your search more specific.")
                }
            }
        } header: {
            sectionHeader("Search entities", "magnifyingglass")
        }

        Section {
            Toggle("Update lights and scene on theme change", isOn: $ha.config.syncTheme)
            Picker("Light color", selection: $ha.config.themeColor) {
                ForEach(HAThemeColor.allCases) { Text($0.label).tag($0) }
            }
            slider("Brightness (%)", $ha.config.themeBrightness, 5...100)
            note("Chosen lights: \(ha.config.themeLights.count)"
                 + (ha.config.themeScene.isEmpty ? "" : ", scene: \(ha.config.themeScene)"))
            Button("Test: send this theme to the lights") {
                ha.applyTheme(store.theme, force: true)
            }
        } header: {
            sectionHeader("Lights follow the theme", "lightbulb")
        }
    }

    // MARK: Helpers

    /// Every word of the query must appear in the name or the id.
    private var searchResults: (items: [HAEntity], more: Int) {
        let words = entityFilter.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return ([], 0) }
        let matches = ha.available.filter { e in
            let hay = (e.id + " " + e.name).lowercased()
            return words.allSatisfy { hay.contains($0) }
        }
        return (Array(matches.prefix(8)), max(matches.count - 8, 0))
    }

    private func selectedRow(symbol: String, title: String, subtitle: String, badge: String,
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

    private func sectionHeader(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
    }

    private func swatches(_ p: Palette) -> some View {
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

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }

    /// Slider with an input box: values outside the slider range can be typed.
    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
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

    private var subtitle: String {
        if !theme.showBackground { return "Icons only" }
        let fill = theme.useBlur ? "glass" : (theme.useGradient ? "gradient" : "solid")
        return "\(theme.shape.label.lowercased()) · \(fill)"
    }

    private var preview: some View {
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
