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
                if expandedTabs.contains(t.id) {
                    if t.kind == .custom { widgetEditor($t) }
                    if t.kind == .websites { sitesEditor($t) }
                    if t.kind == .web { webEditor($t) }
                    tabBackgroundRow($t)
                }
            }
            Menu("Add tab") {
                ForEach(OverviewTabKind.allCases) { k in
                    Button {
                        var t = OverviewTabConfig(k)
                        if k == .web {   // most likely a Home Assistant dashboard
                            t.url = HAStore.shared.config.baseURL + "/lovelace"
                            t.dashboardOnly = true
                            t.title = "Home Assistant"
                        }
                        laptop.overviewTabs.append(t)
                        expandedTabs.insert(t.id)
                    } label: {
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
                    HStack {
                        Text("Columns")
                        Spacer()
                        Text("\(laptop.overviewStyle.columns)").monospacedDigit().foregroundStyle(.secondary)
                        Stepper("", value: $laptop.overviewStyle.columns, in: 2...12).labelsHidden()
                    }
                    if laptop.overviewStyle.fullScreen {
                        Color.clear.frame(height: 1)   // no corners in full screen
                    } else {
                        compactSlider("Corner radius", $laptop.overviewStyle.cornerRadius, 0...60)
                    }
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

    /// The websites of a Websites tab: add them by hand or import a bookmark folder.
    @ViewBuilder
    func sitesEditor(_ t: Binding<OverviewTabConfig>) -> some View {
        ForEach(t.sites) { $site in
            HStack {
                Image(systemName: "arrow.turn.down.right").foregroundStyle(.tertiary).frame(width: 20)
                SiteIconView(site: site, size: 20)
                TextField("", text: $site.title, prompt: Text("Name")).labelsHidden().frame(width: 140)
                TextField("", text: $site.url, prompt: Text("Address")).labelsHidden()
                Button { t.wrappedValue.sites.removeAll { $0.id == site.id } } label: {
                    Image(systemName: "minus.circle.fill")
                }
                .buttonStyle(.borderless).foregroundStyle(.secondary).help("Remove")
            }
        }
        HStack {
            Image(systemName: "arrow.turn.down.right").foregroundStyle(.tertiary).frame(width: 20)
            Button("Add website") { t.wrappedValue.sites.append(OverviewSite(title: "", url: "")) }
            bookmarkMenu("Import from Chrome", Bookmarks.chromeFolders, into: t)
            if let safari = Bookmarks.safariFolders {
                bookmarkMenu("Import from Safari", safari, into: t)
            } else {
                Button("Import from Safari…") { chooseSafariFile() }
                    .help("Pick Safari's Bookmarks.plist: macOS then lets Dokko read just that file, no Full Disk Access needed")
            }
            Button("Bookmarks file…") { chooseBookmarksFile() }
                .help("A bookmarks file exported from a browser, e.g. Safari: File > Export > Bookmarks")
            if !fileFolders.isEmpty { bookmarkMenu("From file", fileFolders, into: t) }
            Spacer()
        }
        if Bookmarks.safariFolders == nil && fileFolders.isEmpty {
            note("Safari: use Import from Safari… and pick Bookmarks.plist, or export Safari's bookmarks (File > Export > Bookmarks) and use Bookmarks file…."
                 + (Bookmarks.safariError.map { " Last error: \($0)" } ?? ""))
        }
    }

    private func chooseBookmarksFile() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.html]
        guard p.runModal() == .OK, let url = p.url, let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        fileFolders = Bookmarks.html(text)
    }

    /// Safari's Bookmarks.plist, picked by the user: that choice gives Dokko access to just this file.
    private func chooseSafariFile() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.propertyList]
        p.directoryURL = Bookmarks.safariFile.deletingLastPathComponent()
        p.message = "Choose Bookmarks.plist to import Safari's bookmarks"
        guard p.runModal() == .OK, let url = p.url, let folders = Bookmarks.safari(url) else { return }
        fileFolders = folders
    }

    /// A web page tab: for Home Assistant, pick a dashboard and show only that.
    @ViewBuilder
    func webEditor(_ t: Binding<OverviewTabConfig>) -> some View {
        let base = HAStore.shared.config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        HStack {
            Image(systemName: "arrow.turn.down.right").foregroundStyle(.tertiary).frame(width: 20)
            Menu("Home Assistant dashboard") {
                ForEach(haDashboards) { d in
                    Button(d.title) {
                        t.wrappedValue.url = base + "/" + d.id
                        t.wrappedValue.dashboardOnly = true
                    }
                }
            }
            .fixedSize()
            .disabled(haDashboards.isEmpty)
            Toggle("Only the dashboard", isOn: t.dashboardOnly)
                .help("Hides Home Assistant's sidebar and top bar")
            Spacer()
        }
        .task { if haDashboards.isEmpty { haDashboards = await HAStore.shared.dashboards() } }
        if haDashboards.isEmpty {
            note("Dashboards are listed once Home Assistant is set up with a token on the Integrations page.")
        }
    }

    @ViewBuilder
    private func bookmarkMenu(_ title: String, _ folders: [Bookmarks.Folder]?, into t: Binding<OverviewTabConfig>) -> some View {
        Menu(title) {
            ForEach(folders ?? []) { f in
                Button("\(f.name) (\(f.sites.count))") {
                    let have = Set(t.wrappedValue.sites.map(\.url))
                    t.wrappedValue.sites += f.sites.filter { !have.contains($0.url) }
                }
            }
        }
        .fixedSize()
        .disabled(folders?.isEmpty ?? true)
    }

    /// A tab's own background color and picture; without them it uses the overview's look.
    func tabBackgroundRow(_ t: Binding<OverviewTabConfig>) -> some View {
        HStack {
            Image(systemName: "arrow.turn.down.right").foregroundStyle(.tertiary).frame(width: 20)
            Text("Background").foregroundStyle(.secondary)
            ColorPicker("", selection: Binding(get: { t.wrappedValue.tint?.color ?? laptop.overviewStyle.background },
                                               set: { t.wrappedValue.tint = RGBA(color: $0) }),
                        supportsOpacity: false)
                .labelsHidden()
            if t.wrappedValue.tint != nil {
                Button("Overview's color") { t.wrappedValue.tint = nil }
            }
            Spacer()
            Text(t.wrappedValue.image.map { ($0 as NSString).lastPathComponent } ?? "Overview's picture")
                .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Button("Picture…") {
                let p = NSOpenPanel()
                p.allowedContentTypes = [.image]
                if p.runModal() == .OK, let url = p.url { t.wrappedValue.image = url.path }
            }
            if t.wrappedValue.image != nil {
                Button { t.wrappedValue.image = nil } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).help("Use the overview's picture")
            }
        }
    }

    /// The elements of a custom tab: tiles with their own width and size.
    @ViewBuilder
    func widgetEditor(_ t: Binding<OverviewTabConfig>) -> some View {
        let all = TileStore.shared.tiles.filter { $0.kind != .group }
        ForEach(t.widgets) { $w in
            let tile = all.first { $0.id == w.tile }
            HStack {
                Image(systemName: "arrow.turn.down.right").foregroundStyle(.tertiary).frame(width: 20)
                Text(tile?.title ?? "Deleted tile").lineLimit(1)
                Spacer()
                Text("Width \(w.span)×").monospacedDigit().foregroundStyle(.secondary)
                Stepper("", value: $w.span, in: 1...6).labelsHidden()
                Picker("", selection: $w.scale) {
                    Text("S").tag(1.0); Text("M").tag(1.5); Text("L").tag(2.0); Text("XL").tag(3.0)
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 150)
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
            Slider(value: value, in: range).labelsHidden()
        }
        .frame(minWidth: 180)
    }

    @ViewBuilder
    func overviewTabRow(_ t: Binding<OverviewTabConfig>) -> some View {
        let tabs = laptop.overviewTabs
        let i = tabs.firstIndex { $0.id == t.wrappedValue.id } ?? 0
        let id = t.wrappedValue.id
        let open = expandedTabs.contains(id)
        HStack {
            Button {
                withAnimation(.easeOut(duration: 0.15)) {
                    if open { expandedTabs.remove(id) } else { expandedTabs.insert(id) }
                }
            } label: {
                Image(systemName: "chevron.right").rotationEffect(.degrees(open ? 90 : 0))
                    .frame(width: 14).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help(open ? "Collapse" : "Show elements and background")
            Image(systemName: t.wrappedValue.kind.symbol).frame(width: 20)
            TextField("", text: t.title, prompt: Text("Name")).labelsHidden().frame(width: 140)
            switch t.wrappedValue.kind {
            case .folder:
                Text(t.wrappedValue.path.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "No folder")
                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Button("Choose…") { chooseFolder(for: t) }
            case .custom:
                Text("\(t.wrappedValue.widgets.count) element\(t.wrappedValue.widgets.count == 1 ? "" : "s")")
                    .foregroundStyle(.secondary)
            case .websites:
                Text("\(t.wrappedValue.sites.count) website\(t.wrappedValue.sites.count == 1 ? "" : "s")")
                    .foregroundStyle(.secondary)
            case .web:
                TextField("", text: Binding(get: { t.wrappedValue.url ?? "" }, set: { t.wrappedValue.url = $0 }),
                          prompt: Text("Address, e.g. http://homeassistant.local:8123/lovelace/0"))
                    .labelsHidden()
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

#if DEBUG
/// DOKKO_SNAPSHOT=<file.png>: draws the Overview settings page with sample data (nothing is saved).
enum OverviewSettingsSnapshot {
    static func run(to path: String) {
        let sv = SettingsView(store: ThemeStore.shared)
        var cfg = OverviewTabConfig(.custom, "Status")
        if let t = TileStore.shared.tiles.first { cfg.widgets = [OverviewWidget(tile: t.id)] }
        var sites = OverviewTabConfig(.websites)
        sites.sites = [OverviewSite(title: "GitHub", url: "github.com"), OverviewSite(title: "Nieuws", url: "nos.nl")]
        var web = OverviewTabConfig(.web, "Home Assistant")
        web.url = "http://homeassistant.local:8123/lovelace/0"
        let root = Form {
            Section { sv.overviewTabRow(.constant(OverviewTabConfig(.dock, "Apps"))); sv.overviewTabRow(.constant(cfg))
                      sv.widgetEditor(.constant(cfg))
                      sv.overviewTabRow(.constant(sites)); sv.sitesEditor(.constant(sites))
                      sv.overviewTabRow(.constant(web)) }
            sv.overviewTab
        }
        .formStyle(.grouped).toggleStyle(.switch).multilineTextAlignment(.leading)
        .frame(width: 820, height: 2600)
        .environment(\.colorScheme, .dark)
        let host = NSHostingView(rootView: root)
        host.frame = NSRect(x: 0, y: 0, width: 820, height: 2600)
        let w = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.appearance = NSAppearance(named: .darkAqua)
        w.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
#endif
