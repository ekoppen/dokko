import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension SettingsView {
    // MARK: Tab: Integrations

    @ViewBuilder
    var connectionsTab: some View {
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
}
