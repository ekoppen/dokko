import SwiftUI
import AppKit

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
            ForEach($laptop.overviewTabs) { $t in overviewTabRow($t) }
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
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 12) {
                GridRow {
                    compactSlider("Width", $laptop.overviewStyle.width, 400...1600)
                    compactSlider("Height", $laptop.overviewStyle.height, 300...1200)
                }
                GridRow {
                    compactSlider("Icon size", $laptop.overviewStyle.iconSize, 32...160)
                    compactSlider("Text size", $laptop.overviewStyle.textSize, 10...32)
                }
                GridRow {
                    compactSlider("Corner radius", $laptop.overviewStyle.cornerRadius, 0...60)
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
