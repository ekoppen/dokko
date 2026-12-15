import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension SettingsView {
    // MARK: Tab: Overview

    @ViewBuilder
    var overviewTab: some View {
        Section {
            featureRow("square.grid.3x3", "Overview on a hotkey",
                       "A large window in the middle of the screen with your apps, tiles and folders. Works next to the dock or instead of it. Type to search, arrows move, Enter opens, Tab switches tabs, Esc closes.",
                       $laptop.overviewEnabled)
            if laptop.overviewEnabled {
                HotKeyField(key: $laptop.overviewHotKey)
                Button("Show overview") { Overview.shared.toggle() }
            }
        } header: {
            sectionHeader("Overview", "square.grid.3x3")
        }

        Section {
            ForEach($laptop.overviewTabs) { $t in
                overviewTabRow($t)
                if t.kind == .custom { widgetEditor($t) }
            }
            Menu("Add tab") {
                ForEach(OverviewTabKind.allCases) { k in
                    Button { laptop.overviewTabs.append(OverviewTabConfig(k)) } label: {
                        Label(k.label, systemImage: k.symbol)
                    }
                }
            }
            .fixedSize()
            note("⌘1 to ⌘9 open the tabs in this order. Drag items inside a dock, group or tiles tab to reorder them in the dock too.")
        } header: {
            sectionHeader("Tabs", "rectangle.3.group")
        }

        Section {
            Toggle("Full screen", isOn: $laptop.overviewStyle.fullScreen)
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 12) {
                if !laptop.overviewStyle.fullScreen {
                    GridRow {
                        compactSlider("Width", $laptop.overviewStyle.width, 400...1600)
                        compactSlider("Height", $laptop.overviewStyle.height, 300...1200)
                    }
                }
                GridRow {
                    compactSlider("Icon size", $laptop.overviewStyle.iconSize, 32...160)
                    compactSlider("Text size", $laptop.overviewStyle.textSize, 10...32)
                }
                GridRow {
                    if laptop.overviewStyle.fullScreen {
                        Color.clear.frame(height: 1)
                    } else {
                        compactSlider("Corner radius", $laptop.overviewStyle.cornerRadius, 0...60)
                    }
                    Stepper("Columns: \(laptop.overviewStyle.columns)",
                            value: $laptop.overviewStyle.columns, in: 2...12)
                }
                GridRow {
                    HStack {
                        ColorPicker("Background", selection: overviewTint, supportsOpacity: false)
                        if laptop.overviewStyle.tint != nil {
                            Button("System") { laptop.overviewStyle.tint = nil }
                        }
                    }
                    Toggle("Blur behind it", isOn: $laptop.overviewStyle.blur)
                }
                if laptop.overviewStyle.blur {
                    GridRow {
                        compactSlider("Color strength", Binding(get: { laptop.overviewStyle.opacity * 100 },
                                                                set: { laptop.overviewStyle.opacity = $0 / 100 }),
                                      0...100, unit: "%")
                        Color.clear.frame(height: 1)
                    }
                }
            }
            HStack {
                Button("Show overview") { Overview.shared.toggle() }
                Button("Reset look") { laptop.overviewStyle = OverviewStyle() }
            }
        } header: {
            sectionHeader("Look", "paintbrush")
        }

        Section {
            HStack {
                Text(laptop.overviewStyle.image.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "No picture")
                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Choose…") { chooseOverviewImage() }
                if laptop.overviewStyle.image != nil {
                    Button("Remove") { laptop.overviewStyle.image = nil }
                }
            }
            if laptop.overviewStyle.image != nil {
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 12) {
                    GridRow {
                        compactSlider("Opacity", Binding(get: { laptop.overviewStyle.imageOpacity * 100 },
                                                         set: { laptop.overviewStyle.imageOpacity = $0 / 100 }),
                                      0...100, unit: "%")
                        Picker("Size", selection: $laptop.overviewStyle.imageMode) {
                            ForEach(OverviewImageMode.allCases) { Text($0.label).tag($0) }
                        }
                    }
                    GridRow {
                        Picker("Position", selection: $laptop.overviewStyle.imageAlign) {
                            ForEach(OverviewImageAlign.allCases) { Text($0.label).tag($0) }
                        }
                        Color.clear.frame(height: 1)
                    }
                }
                note("Fill covers the whole window, Fit shows the whole picture, Original keeps its own size. Position says which part stays in view.")
            }
        } header: {
            sectionHeader("Background picture", "photo")
        }
    }

    private func chooseOverviewImage() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image]
        p.allowsMultipleSelection = false
        guard p.runModal() == .OK, let url = p.url else { return }
        laptop.overviewStyle.image = url.path
    }

    /// The elements of a custom tab: tiles with their own width and size.
    @ViewBuilder
    private func widgetEditor(_ t: Binding<OverviewTabConfig>) -> some View {
        let all = TileStore.shared.tiles.filter { $0.kind != .group }
        ForEach(t.widgets) { $w in
            let tile = all.first { $0.id == w.tile }
            HStack {
                Image(systemName: "arrow.turn.down.right").foregroundStyle(.tertiary).frame(width: 20)
                Text(tile?.title ?? "Deleted tile").frame(width: 140, alignment: .leading).lineLimit(1)
                Stepper("Width \(w.span)×", value: $w.span, in: 1...6).fixedSize()
                Picker("Size", selection: $w.scale) {
                    Text("S").tag(1.0); Text("M").tag(1.5); Text("L").tag(2.0); Text("XL").tag(3.0)
                }
                .pickerStyle(.segmented).frame(width: 200)
                Spacer()
                Button { t.wrappedValue.widgets.removeAll { $0.id == w.id } } label: {
                    Image(systemName: "minus.circle.fill")
                }
                .buttonStyle(.borderless).foregroundStyle(.secondary).help("Remove")
            }
        }
        HStack {
            Image(systemName: "arrow.turn.down.right").foregroundStyle(.tertiary).frame(width: 20)
            Menu("Add element") {
                ForEach(all) { tile in
                    Button("\(tile.title) (\(tile.kind.label))") {
                        t.wrappedValue.widgets.append(OverviewWidget(tile: tile.id))
                    }
                }
            }
            .fixedSize()
            .disabled(all.isEmpty)
            if all.isEmpty { note("Make tiles on the Tiles page first, for example Herdr agents or Home Assistant.") }
        }
    }

    private var overviewTint: Binding<Color> {
        Binding(get: { laptop.overviewStyle.background },
                set: { laptop.overviewStyle.tint = RGBA(color: $0) })
    }

    /// Label and value on one line, the slider below: two fit side by side.
    private func compactSlider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
                               unit: String = "") -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int(value.wrappedValue))\(unit)").monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: value, in: range)
        }
        .frame(minWidth: 180)
    }

    @ViewBuilder
    private func overviewTabRow(_ t: Binding<OverviewTabConfig>) -> some View {
        let tabs = laptop.overviewTabs
        let i = tabs.firstIndex { $0.id == t.wrappedValue.id } ?? 0
        HStack {
            Image(systemName: t.wrappedValue.kind.symbol).frame(width: 20)
            TextField("Name", text: t.title).frame(width: 140)
            switch t.wrappedValue.kind {
            case .folder:
                Text(t.wrappedValue.path.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "No folder")
                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Button("Choose…") { chooseFolder(for: t) }
            case .custom:
                Text("\(t.wrappedValue.widgets.count) element\(t.wrappedValue.widgets.count == 1 ? "" : "s")")
                    .foregroundStyle(.secondary)
            case .group:
                Picker("", selection: t.group) {
                    Text("Choose a group").tag(UUID?.none)
                    ForEach(prefs.groups) { g in Text(g.name).tag(UUID?.some(g.id)) }
                }
                .labelsHidden()
            default:
                Text(t.wrappedValue.kind.label).foregroundStyle(.secondary)
            }
            Spacer()
            Button { laptop.overviewTabs.swapAt(i, i - 1) } label: { Image(systemName: "chevron.up") }
                .buttonStyle(.borderless).disabled(i == 0)
            Button { laptop.overviewTabs.swapAt(i, i + 1) } label: { Image(systemName: "chevron.down") }
                .buttonStyle(.borderless).disabled(i == tabs.count - 1)
            Button { laptop.overviewTabs.remove(at: i) } label: { Image(systemName: "minus.circle.fill") }
                .buttonStyle(.borderless).foregroundStyle(.secondary)
                .disabled(tabs.count == 1)   // at least one tab
                .help("Remove")
        }
    }

    private func chooseFolder(for t: Binding<OverviewTabConfig>) {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.allowsMultipleSelection = false
        guard p.runModal() == .OK, let url = p.url else { return }
        t.wrappedValue.path = url.path
        if t.wrappedValue.title == OverviewTabKind.folder.label { t.wrappedValue.title = url.lastPathComponent }
    }
}
