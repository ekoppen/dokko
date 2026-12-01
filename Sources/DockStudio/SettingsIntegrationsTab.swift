import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension SettingsView {
    // MARK: Tab: Integrations

    @ViewBuilder
    var integrationsTab: some View {
        Section {
            featureRow("house", "Use Home Assistant",
                       "Lights, switches and scenes as buttons in the dock.", $ha.config.enabled)
            if ha.config.enabled {
                TextField("URL", text: $ha.config.baseURL)
                SecureField("Access token", text: $tokenInput)
                HStack {
                    Button("Save token") {
                        ha.saveToken(tokenInput)
                        tokenInput = ""
                    }
                    .disabled(tokenInput.isEmpty)
                    Button("Test connection") { ha.testConnection() }
                }
                note(ha.tokenSaved
                     ? "The token is stored in your Keychain."
                     : "Create one in Home Assistant under Profile > Security > Long-lived access tokens.")
                if !ha.status.isEmpty { note(ha.status) }
            }
        } header: {
            sectionHeader("Home Assistant", "house")
        }

        if ha.config.enabled {
            haSearchSection
            haChosenSection
            Section {
                haStyleSection
            } header: {
                sectionHeader("Button style", "paintbrush")
            }
            Section {
                featureRow("lightbulb", "Update lights when the theme changes",
                           "Chosen lights take the theme's color.", $ha.config.syncTheme)
                Picker("Light color", selection: $ha.config.themeColor) {
                    ForEach(HAThemeColor.allCases) { Text($0.label).tag($0) }
                }
                slider("Brightness", $ha.config.themeBrightness, 5...100, unit: "%")
                note("Chosen lights: \(ha.config.themeLights.count)"
                     + (ha.config.themeScene.isEmpty ? "" : ", scene: \(ha.config.themeScene)"))
                Button("Send current theme to lights") {
                    ha.applyTheme(store.theme, force: true)
                }
            } header: {
                sectionHeader("Lights follow the theme", "lightbulb")
            }
        }

        Section {
            featureRow("terminal", "Run scripts when the theme changes",
                       "Your own scripts receive the new colors.", $store.hooksEnabled)
            note("Executable scripts in the scripts folder run on every theme change and receive the colors as environment variables. See the README.")
            HStack {
                Button("Open scripts folder") {
                    HookRunner.ensureFolder()
                    NSWorkspace.shared.open(HookRunner.folder)
                }
                Button("Run scripts now") {
                    HookRunner.run(theme: store.theme, force: true)
                }
            }
        } header: {
            sectionHeader("Theme scripts", "terminal")
        }
    }

    var haSearchSection: some View {
        Section {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search, e.g. living room or light.", text: $entityFilter)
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
                     ? "No entities loaded yet. Check the connection above and click reload."
                     : "Save a token first to search.")
            } else if entityFilter.trimmingCharacters(in: .whitespaces).isEmpty {
                note("Type to search \(ha.available.count) entities.")
            } else {
                let found = haMatches(entityFilter)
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
                            Toggle(isOn: ha.lightBinding(e.id)) { Text("Theme light") }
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
            sectionHeader("Add entities", "magnifyingglass")
        }
    }

    var haChosenSection: some View {
        Section {
            if ha.config.dockEntities.isEmpty && ha.config.themeLights.isEmpty && ha.config.themeScene.isEmpty
                && (ha.config.groupEntities ?? []).isEmpty {
                note("Nothing added yet. Search above for a light, switch or scene.")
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
                            subtitle: id, badge: "Theme light") {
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
            sectionHeader("Your entities", "checklist")
        }
    }

    // MARK: Home Assistant button style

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
        Picker("Shape", selection: haStyleBinding.tile) {
            Text("Rounded").tag(HATile.rounded)
            Text("Circle").tag(HATile.circle)
            Text("None").tag(HATile.none)
        }
        .pickerStyle(.segmented)
        Toggle("Use theme accent when on", isOn: haStyleBinding.useThemeAccent)
        if !haStyleBinding.wrappedValue.useThemeAccent {
            ColorPicker("Color when on", selection: haColorBinding(\.onColor), supportsOpacity: false)
        }
        ColorPicker("Color when off", selection: haColorBinding(\.offColor), supportsOpacity: false)
        Toggle("Gradient", isOn: haStyleBinding.gradient)
        slider("Symbol size", percent(haStyleBinding.glyphSize), 30...80, unit: "%")
        note("To change one entity's symbol or color, click its brush in Your entities.")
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
}
