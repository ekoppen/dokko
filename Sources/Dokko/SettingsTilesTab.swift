import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension SettingsView {
    // MARK: Tab: Tiles

    func sideThemePicker(_ title: String, _ selection: Binding<UUID?>) -> some View {
        Picker(title, selection: selection) {
            Text("Same as the dock").tag(UUID?.none)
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

    @ViewBuilder
    var tilesTab: some View {
        Section {
            featureRow("rectangle.split.3x1", "Show tiles",
                       "Small widgets beside the dock or at the screen edge.", $tileStore.enabled)
            sideThemePicker("Left tiles theme", $tileStore.leftTheme)
            sideThemePicker("Right tiles theme", $tileStore.rightTheme)
            DisclosureGroup("Spacing") {
                slider("Left, to dock", $tileStore.gapLeft, 0...400)
                slider("Right, to dock", $tileStore.gapRight, 0...400)
                slider("Left, to screen edge", edgeBinding(\.edgeLeft), 0...800)
                slider("Right, to screen edge", edgeBinding(\.edgeRight), 0...800)
                note("The distance to the screen edge follows the dock's distance from the edge until you change it.")
                Button("Reset") {
                    tileStore.gapLeft = TileStore.defaultGap
                    tileStore.gapRight = TileStore.defaultGap
                    tileStore.edgeLeft = nil
                    tileStore.edgeRight = nil
                }
            }
            Menu("Add tile") {
                Button("Group (folds open)") { addTile(.group) }
                Divider()
                Button("Home Assistant sensor") { addTile(.printer) }
                Button("VPN status") { addTile(.vpn) }
                Button("Claude Code usage") { addTile(.claude) }
                Button("Herdr agents") { addTile(.herdr) }
                Button("CPU") { addTile(.cpu) }
                Button("Battery") { addTile(.battery) }
                Divider()
                Button("Clock") { addTile(.clock) }
                Button("Weather") { addTile(.weather) }
                Button("Spotify (now playing)") { addTile(.spotify) }
                Divider()
                Button("Downloads") { addTile(.downloads) }
                Button("Trash") { addTile(.trash) }
                Button("Clipboard history") { addTile(.clipboard) }
                Divider()
                Button("Open a folder") { addTile(.folder) }
                Button("Connect to a server") { addTile(.server) }
                Button("Go to folder field") { addTile(.goTo) }
                Button("Connect to server field") { addTile(.connect) }
                Divider()
                Button("Shell command") { addTile(.command) }
                Button("Web data (JSON)") { addTile(.url) }
            }
            note("Each side appears once it has a tile. Tiles match your dock's icon size. Any tile can act as a button (see On click).")
        } header: {
            sectionHeader("Tiles", "rectangle.split.3x1")
        }

        Section {
            tileLayout
            if tileStore.tiles.isEmpty {
                note("No tiles yet. Use Add tile above.")
            } else {
                note("Click a tile to edit it. Drag a tile onto another one to put it there (also to the other side), or out of this window to delete it.")
            }
        } header: {
            sectionHeader("Your tiles", "square.grid.2x2")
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
                    .draggable({
                        DragOut.watch { pendingDelete = .tile(tile.id) }
                        return tile.id.uuidString
                    }())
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
        let place = tileStore.group(of: tile).map { "In \($0.title)" }
            ?? (tile.side == .left ? "Left" : "Right") + (tile.edge ? ", screen edge" : ", next to dock")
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
            Toggle("Show in dock", isOn: b.inDock)
            if !t.inDock { note("Hidden from the dock. Add it to a Custom tab on the Overview page to see it there.") }
            let groups = tileStore.tiles.filter { $0.kind == .group }
            if t.kind != .group && !groups.isEmpty {
                Picker("In group", selection: b.parent) {
                    Text("None (in the bar)").tag(UUID?.none)
                    ForEach(groups) { g in Text(g.title).tag(UUID?.some(g.id)) }
                }
            }
            if tileStore.group(of: t) == nil {
                Picker("Side", selection: b.side) {
                    Text("Left").tag(TileSide.left)
                    Text("Right").tag(TileSide.right)
                }
                .pickerStyle(.segmented)
                Toggle("Place at screen edge", isOn: b.edge)
            }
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
                Button("Delete tile…", role: .destructive) { pendingDelete = .tile(t.id) }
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
                slider("Ring empty at", b.lo, -100...1000, unit: "")
                slider("Ring full at", b.hi, 0...1000, unit: "")
            }
            Picker("Width", selection: b.span) {
                ForEach(1...6, id: \.self) { Text("\($0)×").tag($0) }
            }
            .pickerStyle(.segmented)
            if t.kind == .herdr && t.span > 1 && !t.entity.isEmpty {
                Picker("Text size", selection: b.textScale) {
                    Text("S").tag(1.0)
                    Text("M").tag(1.3)
                    Text("L").tag(1.6)
                    Text("XL").tag(2.0)
                }
                .pickerStyle(.segmented)
                note("Bigger text shows fewer lines.")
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
            }
            if t.clickable { HotKeyField(key: b.hotkey) }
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
            note("The first line of output is shown. With 'text|42' the ring fills to 42%. The command runs in zsh and may take up to 15 seconds.")
        case .http:
            TextField("URL, e.g. http://printer.local/printer/objects/query?display_status", text: t.url)
            TextField("Path in the JSON, e.g. result.status.display_status.progress", text: t.jsonPath)
            SecureField("Access token (optional)", text: $tileToken)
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
        case .herdr:
            Picker("Workspace", selection: t.entity) {
                Text("All agents").tag("")
                ForEach(Array(Set(TileData.shared.herdrWorkspaces + [t.wrappedValue.entity]))
                    .filter { !$0.isEmpty }.sorted(), id: \.self) { Text($0).tag($0) }
            }
            TextField("Terminal app", text: t.command)
            note("With a workspace the tile follows that one agent; at width 2× or 3× it also shows its latest output.")
            note("Shows how many herdr agents need you: orange = waiting for you, green = done. The ring shows the share that is working. A click jumps to the agent that has waited longest and brings the terminal app forward; right-click lists all agents.")
            note("Keep 'On click' at Nothing for this jump.")
        case .clock:
            Picker("Time zone", selection: t.timezone) {
                Text("Local time").tag("")
                ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { Text($0).tag($0) }
            }
            note("For another time zone, the tile shows its title (for example the city) instead of the date.")
        case .spotify:
            note("Shows what Spotify is playing, with previous, play/pause and next. At width 1× only play/pause. A click on the tile brings Spotify forward. The first time, macOS asks whether Dokko may control Spotify; to change that later: System Settings > Privacy & Security > Automation.")
        case .weather:
            TextField("Place, e.g. London", text: t.place)
            note("Temperature and conditions via Open-Meteo. No account or key needed.")
        case .button:
            note("This tile only shows a symbol and a title. Choose below what a click does.")
        case .group:
            let n = tileStore.children(of: t.wrappedValue.id).count
            note("A click folds the group open. Put a tile in it with 'In group' in that tile's settings. Now \(n) tile\(n == 1 ? "" : "s") in this group.")
            note("Deleting the group puts its tiles back in the bar.")
        case .stack:
            Picker("Folder", selection: t.stack) {
                ForEach(StackKind.allCases) { Text($0.label).tag($0) }
            }
            note("Click: Downloads and Trash open in Finder, the clipboard shows what you copied (click an item to copy it again). Right-click for more. Keep 'On click' at Nothing for this.")
            if t.wrappedValue.stack == .clipboard {
                note("The history holds the last 20 texts you copied, in memory only: it is gone when Dokko quits. Secrets from password managers are skipped.")
            }
        case .claude:
            Picker("Period", selection: t.period) {
                Text("Today").tag(ClaudePeriod.day)
                Text("Last 7 days").tag(ClaudePeriod.week)
            }
            .pickerStyle(.segmented)
            HStack {
                TextField("Token budget", value: t.hi, format: .number)
                Text("tokens").foregroundStyle(.secondary)
            }
            note("Leave at 0 for no ring.")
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
        let words = tileFilter.split(separator: " ")
        let matches = haMatches(tileFilter).items
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Search entity, e.g. printer", text: $tileFilter)
                    .textFieldStyle(.roundedBorder)
                Button { ha.fetchEntities() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
            }
            if ha.available.isEmpty {
                Text(ha.tokenSaved ? "No entities yet. Click refresh."
                                   : "Save a token in Integrations first.")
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
