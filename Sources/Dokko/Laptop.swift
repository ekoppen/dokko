import SwiftUI
import AppKit
import Combine

/// Compact mode for the laptop screen: no dock in view, the overview on a hotkey,
/// herdr status in the menu bar. Only when the main screen is the built-in one,
/// so the same settings leave a desktop Mac (or a laptop on a monitor) as it is.
final class LaptopMode: ObservableObject {
    static let shared = LaptopMode()

    @Published var compactOnBuiltIn = false { didSet { save(); refresh(); TileStore.shared.registerHotKeys() } }
    @Published var overviewHotKey: HotKey? = nil { didSet { save(); TileStore.shared.registerHotKeys() } }
    @Published var overviewStyle = OverviewStyle() { didSet { save() } }
    @Published var overviewEnabled = true { didSet { save(); TileStore.shared.registerHotKeys() } }
    @Published var overviewTabs = OverviewTabConfig.defaults { didSet { save() } }
    /// In compact mode: bring the dock in when the pointer pushes against its screen edge.
    @Published var revealAtEdge = false { didSet { save(); refresh() } }
    /// In compact mode: show or hide the dock with this hotkey.
    @Published var dockHotKey: HotKey? = nil { didSet { save(); refresh(); TileStore.shared.registerHotKeys() } }
    /// Compact mode keeps a (hidden) dock that can be brought in.
    var canReveal: Bool { revealAtEdge || dockHotKey != nil }
    /// True while compact mode applies (setting on and the main screen is built-in).
    @Published private(set) var active = false

    private let key = "dokko.laptop"
    private struct Blob: Codable {
        var compactOnBuiltIn: Bool?
        var overviewHotKey: HotKey?
        var overviewStyle: OverviewStyle?
        var overviewEnabled: Bool?
        var overviewTabs: [OverviewTabConfig]?
        var revealAtEdge: Bool?
        var dockHotKey: HotKey?
    }
    private var bag = Set<AnyCancellable>()

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let b = try? JSONDecoder().decode(Blob.self, from: data) {
            // Set the wrappers directly: didSet would reach LaptopMode.shared again and deadlock.
            _compactOnBuiltIn = Published(initialValue: b.compactOnBuiltIn ?? false)
            _overviewHotKey = Published(initialValue: b.overviewHotKey)
            _overviewStyle = Published(initialValue: b.overviewStyle ?? OverviewStyle())
            _overviewEnabled = Published(initialValue: b.overviewEnabled ?? true)
            _overviewTabs = Published(initialValue: b.overviewTabs ?? OverviewTabConfig.defaults)
            _revealAtEdge = Published(initialValue: b.revealAtEdge ?? false)
            _dockHotKey = Published(initialValue: b.dockHotKey)
        }
        active = Self.compute(compactOnBuiltIn)
    }

    func start() {
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &bag)
        MenuBarStatus.shared.start()
    }

    private func save() {
        let b = Blob(compactOnBuiltIn: compactOnBuiltIn, overviewHotKey: overviewHotKey,
                     overviewStyle: overviewStyle, overviewEnabled: overviewEnabled,
                     overviewTabs: overviewTabs, revealAtEdge: revealAtEdge, dockHotKey: dockHotKey)
        if let data = try? JSONEncoder().encode(b) { UserDefaults.standard.set(data, forKey: key) }
    }

    private func refresh() {
        let now = Self.compute(compactOnBuiltIn)
        if now != active { active = now }
        DockWindowController.shared.apply()
    }

    private static var mainDisplay: CGDirectDisplayID? {
        (NSScreen.screens.first?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    /// Is the main screen (the one with the menu bar) the Mac's own display?
    static var mainScreenIsBuiltIn: Bool {
        mainDisplay.map { CGDisplayIsBuiltin($0) != 0 } ?? false
    }

    /// Is the main screen the virtual display of a Screen Sharing session ("High Performance" mode),
    /// sized to the remote Mac's screen?
    // ponytail: Apple's virtual display reports vendor 'aapl' with model 0x1234 (seen on macOS 27);
    // the name check covers a change there. Standard mode mirrors the real screen and is not detected.
    static var mainScreenIsScreenSharing: Bool {
        guard let d = mainDisplay else { return false }
        if CGDisplayVendorNumber(d) == 0x6161_706C, CGDisplayModelNumber(d) == 0x1234 { return true }
        let name = NSScreen.screens.first?.localizedName ?? ""
        return name.contains("Screen Sharing") || name.contains("Schermdeling")
    }

    private static func compute(_ setting: Bool) -> Bool {
        setting && (mainScreenIsBuiltIn || mainScreenIsScreenSharing)
    }
}

/// G: herdr status in the menu bar while compact mode is on. Follows the first herdr tile.
final class MenuBarStatus {
    static let shared = MenuBarStatus()
    private var item: NSStatusItem?
    private var bag = Set<AnyCancellable>()

    func start() {
        LaptopMode.shared.$active.map { _ in () }
            .merge(with: TileData.shared.objectWillChange, TileStore.shared.objectWillChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in DispatchQueue.main.async { self?.update() } }   // after the change lands
            .store(in: &bag)
        update()
    }

    private var tile: TileConfig? { TileStore.shared.tiles.first { $0.kind == .herdr } }

    private func update() {
        guard LaptopMode.shared.active, TileStore.shared.enabled, let t = tile else {
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
            return
        }
        let s = item ?? NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item = s
        let v = TileStore.shared.value(for: t)
        let image = NSImage(systemSymbolName: v.symbol ?? t.symbol, accessibilityDescription: "Agents")
        image?.isTemplate = v.tint == nil
        s.button?.image = v.tint.map { tint in
            image?.withSymbolConfiguration(.init(paletteColors: [NSColor(tint.color)])) } ?? image
        s.button?.imagePosition = .imageLeading
        s.button?.title = " " + v.text
        s.menu = menu(for: t)
    }

    private func menu(for t: TileConfig) -> NSMenu {
        let m = NSMenu()
        let agents = TileData.shared.herdr
        if agents.isEmpty { m.addItem(withTitle: "No agents (is herdr running?)", action: nil, keyEquivalent: "") }
        for a in agents {
            m.addItem(ClosureMenuItem("\(a.needsYou ? "● " : "")\(a.title) — \(a.statusLabel)") { Herdr.open(t, agent: a) })
        }
        m.addItem(.separator())
        m.addItem(ClosureMenuItem("Open \(t.command.isEmpty ? "Terminal" : t.command)") { Herdr.open(t, agent: nil) })
        return m
    }
}

/// A menu item that runs a closure.
final class ClosureMenuItem: NSMenuItem {
    private let run: () -> Void
    init(_ title: String, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError("not used") }
    @objc private func fire() { run() }
}

/// The look of the overview. Missing keys fall back to the defaults, so older settings keep working.
struct OverviewStyle: Codable, Equatable {
    var width = 760.0
    var height = 580.0
    var columns = 6
    var iconSize = 64.0
    var textSize = 14.0
    var cornerRadius = 24.0
    var blur = true
    /// How strongly the background color covers the blur (0 = only blur, 1 = solid).
    var opacity = 0.6
    var tint: RGBA? = nil   // nil: the system window color (follows light and dark mode)
    var fullScreen = false
    var image: String? = nil   // background picture
    var imageOpacity = 1.0
    var imageMode = OverviewImageMode.fill
    var imageAlign = OverviewImageAlign.center

    init() {}

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        let def = OverviewStyle()
        width = c.get(.width, def.width)
        height = c.get(.height, def.height)
        columns = max(1, c.get(.columns, def.columns))
        iconSize = c.get(.iconSize, def.iconSize)
        textSize = c.get(.textSize, def.textSize)
        cornerRadius = c.get(.cornerRadius, def.cornerRadius)
        blur = c.get(.blur, def.blur)
        opacity = c.get(.opacity, def.opacity)
        tint = c.get(.tint, def.tint)
        fullScreen = c.get(.fullScreen, def.fullScreen)
        image = c.get(.image, def.image)
        imageOpacity = c.get(.imageOpacity, def.imageOpacity)
        imageMode = c.get(.imageMode, def.imageMode)
        imageAlign = c.get(.imageAlign, def.imageAlign)
    }

    var background: Color { tint?.color ?? Color(nsColor: .windowBackgroundColor) }
}
