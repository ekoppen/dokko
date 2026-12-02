import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension SettingsView {
    // MARK: Tab: Groups

    @ViewBuilder
    var groupsTab: some View {
        Section {
            note("A group is one icon in the dock that opens to show its contents. Drag apps onto it, right-click an app > Add to group, or use the buttons below.")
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
                Picker("Popup background", selection: $g.style.background) {
                    Text("Dock theme").tag(GroupBackground.theme)
                    Text("Glass").tag(GroupBackground.glass)
                    Text("None").tag(GroupBackground.none)
                }
                .pickerStyle(.segmented)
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
                Menu("Add from dock") {
                    ForEach(dockModel.items.filter { $0.groupID == nil && !$0.isFolder }) { app in
                        Button(app.name) { prefs.add(app.id, to: g.id) }
                    }
                }
                Button("Choose app…") { pickApps(for: g.id) }
                Button("Add Home Assistant action…") {
                    groupHAFilter = ""
                    haPickerGroup = g.id
                }
                .popover(isPresented: Binding(
                    get: { haPickerGroup == g.id },
                    set: { on in if !on, haPickerGroup == g.id { haPickerGroup = nil } }
                ), arrowEdge: .bottom) {
                    haPicker(for: g.id)
                }
                Button("Delete group…", role: .destructive) { pendingDelete = .group(g.id) }
            } header: {
                sectionHeader(g.name, "folder")
            }
        }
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
        let words = groupHAFilter.split(separator: " ")
        let matches = haMatches(groupHAFilter).items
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
