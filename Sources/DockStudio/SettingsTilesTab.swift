import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension SettingsView {
    // MARK: Tab: Tiles

    func sideThemePicker(_ title: String, _ selection: Binding<UUID?>) -> some View {
        Picker(title, selection: selection) {
            Text("Same as main dock").tag(UUID?.none)
            ForEach(store.themes) { th in
                Text(th.name).tag(UUID?.some(th.id))
            }
        }
    }

    /// Empty (nil) means: same as the distance to the bottom edge.
    func edgeBinding(_ kp: ReferenceWritableKeyPath<TileStore, Double?>) -> Binding<Double> {
        Binding(get: { tileStore[keyPath: kp] ?? max(store.theme.bottomMargin, 0) },
                set: { tileStore[keyPath: kp] = $0 })
    }

    func applyPalette(_ p: Palette) {
        if let i = store.selectedIndex { store.themes[i].applyPalette(p) }
    }

    func paletteColor(_ kp: WritableKeyPath<Palette, String>) -> Binding<Color> {
        Binding(get: { RGBA(hex: store.theme.effectivePalette[keyPath: kp]).color },
                set: { c in
                    if let i = store.selectedIndex { store.themes[i].setPaletteColor(kp, to: RGBA(color: c)) }
                })
    }

    @ViewBuilder
    var tilesTab: some View {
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
                note("Click a tile to edit it. Drag a tile onto another one to put it there (also to the other side).")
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

    func addTile(_ p: TileStore.Preset) {
        tileStore.add(p)
        selectedTileID = tileStore.tiles.last?.id
    }

    /// Grid of all tiles; click a card to edit that tile.
    var tileLayout: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 10)], spacing: 10) {
            ForEach(tileStore.tiles) { tile in
                tileCard(tile)
                    .draggable(tile.id.uuidString)
                    .dropDestination(for: String.self) { ids, _ in
                        guard let s = ids.first, let id = UUID(uuidString: s) else { return false }
                        withAnimation { tileStore.move(id, before: tile.id) }
                        return true
                    }
            }
        }
        .padding(.vertical, 4)
    }

    func tileCard(_ tile: TileConfig) -> some View {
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
    func tileDetail(_ b: Binding<TileConfig>) -> some View {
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
    func tileSourceFields(_ t: Binding<TileConfig>) -> some View {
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

    func pickTileFolder(_ t: Binding<TileConfig>) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            t.wrappedValue.actionTarget = url.path
        }
    }

    func tileEntityPicker(_ t: Binding<TileConfig>) -> some View {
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
}
