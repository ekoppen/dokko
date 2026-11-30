import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension SettingsView {
    // MARK: Tab: Themes

    @ViewBuilder
    var themesTab: some View {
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
    var groupsTab: some View {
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

    var haStyleBinding: Binding<HAIconStyle> {
        Binding(get: { ha.config.iconStyle ?? HAIconStyle() },
                set: { ha.config.iconStyle = $0 })
    }

    func haColorBinding(_ kp: WritableKeyPath<HAIconStyle, RGBA>) -> Binding<Color> {
        Binding(get: { (ha.config.iconStyle ?? HAIconStyle())[keyPath: kp].color },
                set: {
                    var st = ha.config.iconStyle ?? HAIconStyle()
                    st[keyPath: kp] = RGBA(color: $0)
                    ha.config.iconStyle = st
                })
    }

    @ViewBuilder
    var haStyleSection: some View {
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

    func styleButton(_ id: String) -> some View {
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

    func updateEntity(_ id: String, _ change: (inout HADockEntity) -> Void) {
        if let i = ha.config.dockEntities.firstIndex(where: { $0.id == id }) {
            change(&ha.config.dockEntities[i])
        } else if var list = ha.config.groupEntities, let i = list.firstIndex(where: { $0.id == id }) {
            change(&list[i])
            ha.config.groupEntities = list
        }
    }

    func entityStyleEditor(_ id: String) -> some View {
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

    func haEntity(for path: String) -> HADockEntity? {
        guard path.hasPrefix("ha:") else { return nil }
        let id = String(path.dropFirst(3))
        return (ha.config.dockEntities + (ha.config.groupEntities ?? [])).first { $0.id == id }
    }

    func pickApps(for gid: UUID) {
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

    func haPicker(for gid: UUID) -> some View {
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

    func memberName(_ path: String) -> String {
        if path.hasPrefix("ha:") { return haEntity(for: path)?.name ?? String(path.dropFirst(3)) }
        return FileManager.default.displayName(atPath: path)
    }

    func memberIcon(_ path: String) -> NSImage {
        if path.hasPrefix("ha:") {
            let e = haEntity(for: path)
            return HAIcon.make(domain: e?.domain ?? "switch", on: false, symbol: e?.symbol, color: e?.color)
        }
        return NSWorkspace.shared.icon(forFile: path)
    }
}
