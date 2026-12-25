import SwiftUI
import AppKit

// MARK: Models

enum TileSide: String, Codable, CaseIterable { case left, right }

enum TileKind: String, Codable, CaseIterable, Identifiable {
    case ha, shell, http, vpn, system, claude, herdr, clock, weather, spotify, button, stack, group
    var id: String { rawValue }
    var label: String {
        switch self {
        case .ha: return "Home Assistant"
        case .shell: return "Shell command"
        case .http: return "Web data (JSON)"
        case .vpn: return "VPN status"
        case .system: return "System"
        case .claude: return "Claude usage"
        case .herdr: return "Herdr agents"
        case .clock: return "Clock"
        case .weather: return "Weather"
        case .spotify: return "Spotify"
        case .button: return "Button"
        case .stack: return "Special folder"
        case .group: return "Group"
        }
    }
    /// Sources with a unit and an adjustable ring.
    var hasNumericValue: Bool { self == .ha || self == .shell || self == .http }
    /// Sources where the user picks the display (value/ring/status).
    var choosesDisplay: Bool { !(self == .clock || self == .weather || self == .spotify || self == .button || self == .stack || self == .group) }
    /// Sources that are fetched periodically.
    var hasInterval: Bool { !(self == .clock || self == .button || self == .stack || self == .group) }
}

enum TileAction: String, Codable, CaseIterable, Identifiable {
    case none, folder, server, url, shell, ha, goTo, connect
    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "Nothing"
        case .folder: return "Open folder or file"
        case .server: return "Open server address (smb://…)"
        case .url: return "Open web address"
        case .shell: return "Run shell command"
        case .ha: return "Home Assistant action"
        case .goTo: return "Input field: go to folder"
        case .connect: return "Input field: connect to server"
        }
    }
    var placeholder: String {
        switch self {
        case .none: return ""
        case .folder: return "~/Downloads or /Volumes/DATA/dev"
        case .server: return "smb://nas.local/share"
        case .url: return "https://home.example.com"
        case .shell: return "open -a Terminal"
        case .ha: return "script.movie_night or light.living_room"
        case .goTo: return "~/Documents or /Volumes/DATA"
        case .connect: return "smb://nas.local/share"
        }
    }
}

enum TileDisplay: String, Codable, CaseIterable { case value, ring, status }
enum SystemMetric: String, Codable, CaseIterable, Identifiable {
    case cpu, memory, battery, disk
    var id: String { rawValue }
    var label: String {
        switch self {
        case .cpu: return "Processor"
        case .memory: return "Memory in use"
        case .battery: return "Battery"
        case .disk: return "Disk in use"
        }
    }
}
enum ClaudePeriod: String, Codable, CaseIterable { case day, week }

extension KeyedDecodingContainer {
    func get<T: Decodable>(_ key: Key, _ def: T) -> T { (try? decode(T.self, forKey: key)) ?? def }
}

struct TileConfig: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = "Tile"
    var kind: TileKind = .ha
    var side: TileSide = .right
    var symbol = "gauge.medium"
    var display: TileDisplay = .value
    var entity = ""                 // Home Assistant
    var command = ""                // shell
    var url = ""                    // http
    var jsonPath = ""
    var metric: SystemMetric = .cpu
    var period: ClaudePeriod = .day
    var unit = ""
    var lo = 0.0                    // lower bound for the ring
    var hi = 100.0                  // upper bound (for Claude: budget in tokens, 0 = no ring)
    var interval = 30.0
    var color: RGBA? = nil
    var action: TileAction = .none  // what a click does
    var actionTarget = ""
    var timezone = ""               // clock: empty = local time
    var place = ""                  // weather: place name
    var edge = false                // at the screen edge instead of next to the dock
    var hotkey: HotKey? = nil       // hotkey that does the same as a click
    var span = 1                    // width in tile units (1-6)
    var textScale = 1.0             // text size of the output on a wide herdr tile
    var stack: StackKind = .downloads   // special folder
    var parent: UUID? = nil         // the group tile this tile is in
    var inDock = true               // false: only in the overview's custom tabs

    /// Herdr tiles always respond to a click: they jump to the agent that needs you.
    var clickable: Bool { action != .none || kind == .herdr || kind == .spotify || kind == .stack || kind == .group }

    enum CodingKeys: String, CodingKey {
        case id, title, kind, side, symbol, display, entity, command, url, jsonPath
        case metric, period, unit, lo, hi, interval, color, action, actionTarget, timezone, place, edge, hotkey, span, textScale, stack, parent, inDock
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.get(.id, UUID())
        title = c.get(.title, "Tile")
        kind = c.get(.kind, TileKind.ha)
        side = c.get(.side, TileSide.right)
        symbol = c.get(.symbol, "gauge.medium")
        display = c.get(.display, TileDisplay.value)
        entity = c.get(.entity, "")
        command = c.get(.command, "")
        url = c.get(.url, "")
        jsonPath = c.get(.jsonPath, "")
        metric = c.get(.metric, SystemMetric.cpu)
        period = c.get(.period, ClaudePeriod.day)
        unit = c.get(.unit, "")
        lo = c.get(.lo, 0.0)
        hi = c.get(.hi, 100.0)
        interval = c.get(.interval, 30.0)
        color = try? c.decode(RGBA.self, forKey: .color)
        action = c.get(.action, TileAction.none)
        actionTarget = c.get(.actionTarget, "")
        timezone = c.get(.timezone, "")
        place = c.get(.place, "")
        edge = c.get(.edge, false)
        hotkey = try? c.decode(HotKey.self, forKey: .hotkey)
        span = min(max(c.get(.span, 1), 1), 6)
        textScale = min(max(c.get(.textScale, 1.0), 1.0), 2.5)
        stack = c.get(.stack, StackKind.downloads)
        parent = try? c.decode(UUID.self, forKey: .parent)
        inDock = c.get(.inDock, true)
    }
}

struct TileValue: Equatable {
    var text: String
    var fraction: Double? = nil
    var ok: Bool? = nil
    var symbol: String? = nil       // source may set the symbol (weather)
    var tint: RGBA? = nil           // source may set the accent color (herdr)
    var output: String? = nil       // recent terminal output (herdr workspace on a wide tile); Spotify: artist
    var art: String? = nil          // Spotify: artwork URL

    static func number(_ v: Double, unit: String, lo: Double, hi: Double) -> TileValue {
        let s = v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
        let frac: Double? = hi > lo ? Swift.min(Swift.max((v - lo) / (hi - lo), 0), 1) : nil
        return TileValue(text: s + unit, fraction: frac, ok: nil)
    }

    static func fromString(_ raw: String, unit: String, lo: Double, hi: Double) -> TileValue {
        if let v = Double(raw.replacingOccurrences(of: ",", with: ".")) {
            return number(v, unit: unit, lo: lo, hi: hi)
        }
        let on = ["on", "open", "unlocked", "playing", "home", "printing", "heat", "cool", "true"]
        let names = ["on": "On", "off": "Off", "unavailable": "n/a", "unknown": "?", "home": "Home",
                     "not_home": "Away", "open": "Open", "closed": "Closed", "true": "Yes", "false": "No"]
        return TileValue(text: names[raw.lowercased()] ?? raw.prefix(1).uppercased() + raw.dropFirst(),
                         fraction: nil, ok: on.contains(raw.lowercased()))
    }

    static func fromAny(_ v: Any?, unit: String, lo: Double, hi: Double) -> TileValue {
        if let n = v as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() {
                let b = n.boolValue
                return TileValue(text: b ? "On" : "Off", fraction: nil, ok: b)
            }
            return number(n.doubleValue, unit: unit, lo: lo, hi: hi)
        }
        if let s = v as? String { return fromString(s, unit: unit, lo: lo, hi: hi) }
        return TileValue(text: "–")
    }
}

/// Live tile values (kept separate so a new reading doesn't re-layout the dock window).
final class TileData: ObservableObject {
    static let shared = TileData()
    @Published var values: [UUID: TileValue] = [:]
    @Published var herdr: [HerdrAgent] = []
    @Published var herdrWorkspaces: [String] = []
}

// MARK: Store

final class TileStore: ObservableObject {
    static let shared = TileStore()
    static let defaultGap = 12.0

    @Published var tiles: [TileConfig] { didSet { save(); registerHotKeys(); ClipboardHistory.syncLater() } }
    /// Distance between dock and tiles, per side.
    @Published var gapLeft: Double { didSet { save() } }
    @Published var gapRight: Double { didSet { save() } }
    /// Distance from edge tiles to the screen edge, per side (nil = same as the distance to the bottom edge).
    @Published var edgeLeft: Double? { didSet { save() } }
    @Published var edgeRight: Double? { didSet { save() } }
    @Published var enabled: Bool { didSet { save(); registerHotKeys() } }
    @Published var leftTheme: UUID? { didSet { save() } }
    @Published var rightTheme: UUID? { didSet { save() } }

    private let key = "dokko.tiles"
    private struct Blob: Codable {
        var tiles: [TileConfig]
        var enabled: Bool
        var leftTheme: UUID?
        var rightTheme: UUID?
        var gapLeft: Double?
        var gapRight: Double?
        var edgeLeft: Double?
        var edgeRight: Double?
    }

    private var lastRun: [UUID: Date] = [:]
    private var running: Set<UUID> = []
    private var timer: Timer?

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let b = try? JSONDecoder().decode(Blob.self, from: data) {
            tiles = b.tiles
            enabled = b.enabled
            leftTheme = b.leftTheme
            rightTheme = b.rightTheme
            gapLeft = b.gapLeft ?? Self.defaultGap
            gapRight = b.gapRight ?? Self.defaultGap
            edgeLeft = b.edgeLeft
            edgeRight = b.edgeRight
        } else {
            tiles = []
            enabled = true
            leftTheme = nil
            rightTheme = nil
            gapLeft = Self.defaultGap
            gapRight = Self.defaultGap
            edgeLeft = nil
            edgeRight = nil
        }
        DispatchQueue.main.async { self.registerHotKeys() }
    }

    /// All of Dokko's hotkeys: the tiles' and the overview's (registering replaces the whole set).
    func registerHotKeys() {
        var list: [(HotKey, () -> Void)] = enabled ? tiles.compactMap { t in
            guard let k = t.hotkey, t.clickable else { return nil }
            let id = t.id
            return (k, { TileStore.shared.tiles.first { $0.id == id }.map { TileStore.shared.perform($0) } })
        } : []
        if LaptopMode.shared.overviewEnabled, let k = LaptopMode.shared.overviewHotKey { list.append((k, { Overview.shared.toggle() })) }
        if LaptopMode.shared.compactOnBuiltIn, let k = LaptopMode.shared.dockHotKey {
            list.append((k, { DockWindowController.shared.toggleCompactDock() }))
        }
        HotKeys.shared.register(list)
    }

    private func save() {
        let b = Blob(tiles: tiles, enabled: enabled, leftTheme: leftTheme, rightTheme: rightTheme,
                     gapLeft: gapLeft, gapRight: gapRight, edgeLeft: edgeLeft, edgeRight: edgeRight)
        if let data = try? JSONEncoder().encode(b) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    // Geometry

    /// Tiles in the bar itself (not inside a group).
    func tiles(on side: TileSide, edge: Bool = false) -> [TileConfig] {
        tiles.filter { $0.inDock && $0.side == side && $0.edge == edge && group(of: $0) == nil }
    }

    /// The group a tile is in; nil when it has none or its group was deleted (then it is back in the bar).
    func group(of t: TileConfig) -> TileConfig? {
        guard let p = t.parent else { return nil }
        return tiles.first { $0.id == p && $0.kind == .group }
    }

    func children(of id: UUID) -> [TileConfig] { tiles.filter { $0.parent == id } }

    func sideTheme(_ side: TileSide, main: DockTheme) -> DockTheme {
        let id = side == .left ? leftTheme : rightTheme
        if let id, let th = ThemeStore.shared.themes.first(where: { $0.id == id }) { return th }
        return main
    }

    func sideWidth(_ side: TileSide, main t: DockTheme, edge: Bool = false) -> CGFloat {
        guard enabled else { return 0 }
        // A wide tile takes the room of `span` tiles including the spacing between them.
        let n = tiles(on: side, edge: edge).reduce(0) { $0 + $1.span }
        guard n > 0 else { return 0 }
        let th = sideTheme(side, main: t)
        return CGFloat(n) * CGFloat(t.iconSize) + CGFloat(n - 1) * CGFloat(th.spacing)
            + CGFloat(th.paddingLeft + th.paddingRight)
    }

    func gap(_ side: TileSide) -> CGFloat { CGFloat(max(side == .left ? gapLeft : gapRight, 0)) }

    /// Distance from the edge tiles to the screen edge.
    func edgeMargin(_ side: TileSide, main t: DockTheme) -> CGFloat {
        CGFloat(max((side == .left ? edgeLeft : edgeRight) ?? t.bottomMargin, 0))
    }

    /// Extra width on both sides of the main dock (the window stays symmetric).
    func sideExtent(main t: DockTheme) -> CGFloat {
        TileSide.allCases.map { s -> CGFloat in
            let w = sideWidth(s, main: t)
            return w > 0 ? w + gap(s) : 0
        }.max() ?? 0
    }

    // Values

    func value(for t: TileConfig) -> TileValue {
        if [.clock, .button, .stack, .group].contains(t.kind) { return TileValue(text: "") }
        if t.kind == .ha {
            guard let s = HAStore.shared.states[t.entity] else { return TileValue(text: "…") }
            return TileValue.fromString(s, unit: t.unit, lo: t.lo, hi: t.hi)
        }
        return TileData.shared.values[t.id] ?? TileValue(text: "…")
    }

    func token(for id: UUID) -> String? { Keychain.get(account: "tile-\(id.uuidString)") }
    func setToken(_ token: String, for id: UUID) { Keychain.set(token, account: "tile-\(id.uuidString)") }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.tick() }
        tick()
    }

    func refreshAll() {
        lastRun = [:]
        tick()
    }

    private func tick() {
        guard enabled else { return }
        let now = Date()
        for t in tiles where t.kind.hasInterval && t.kind != .ha && !running.contains(t.id) {
            let due = (lastRun[t.id].map { now.timeIntervalSince($0) } ?? .infinity) >= max(t.interval, 5)
            guard due else { continue }
            running.insert(t.id)
            lastRun[t.id] = now
            let token = t.kind == .http ? self.token(for: t.id) : nil
            Task.detached(priority: .utility) { [weak self] in
                let v = await TileProviders.compute(t, token: token)
                DispatchQueue.main.async {
                    self?.running.remove(t.id)
                    if let v { TileData.shared.values[t.id] = v }
                }
            }
        }
    }

    // Actions

    /// from: the tile's frame on screen, when clicked in the dock (a group opens right above it).
    func perform(_ t: TileConfig, from frame: NSRect? = nil) {
        if t.kind == .group { TileGroupPopup.shared.toggle(t, from: frame); return }
        if group(of: t) != nil { TileGroupPopup.shared.close() }
        if t.kind == .herdr && t.action == .none { Herdr.open(t); return }
        if t.kind == .spotify && t.action == .none {
            if TileData.shared.values[t.id]?.text == Spotify.noAccess { Spotify.openAutomationSettings() } else { Spotify.open() }
            return
        }
        if t.kind == .stack && t.action == .none { Stacks.click(t.stack); return }
        if t.action == .goTo || t.action == .connect { InputPopup.shared.show(t); return }
        var target = t.actionTarget.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.action != .none, !target.isEmpty else { return }
        switch t.action {
        case .none, .goTo, .connect:
            break
        case .folder:
            NSWorkspace.shared.open(URL(fileURLWithPath: (target as NSString).expandingTildeInPath))
        case .server:
            if !target.contains("://") { target = "smb://" + target }
            if let u = URL(string: target) { NSWorkspace.shared.open(u) }
        case .url:
            if !target.contains("://") { target = "https://" + target }
            if let u = URL(string: target) { NSWorkspace.shared.open(u) }
        case .shell:
            DispatchQueue.global(qos: .userInitiated).async { _ = TileProviders.shell(target, timeout: 60) }
        case .ha:
            HAStore.shared.activate(target)
        }
    }

    /// Does this side have at least one tile that responds to a click?
    func hasActions(on side: TileSide, edge: Bool = false) -> Bool {
        enabled && tiles(on: side, edge: edge).contains { $0.clickable }
    }

    // Preset tiles

    enum Preset { case group, printer, vpn, claude, herdr, spotify, downloads, trash, clipboard, cpu, battery, command, url, clock, weather, folder, server, goTo, connect }

    func add(_ p: Preset) {
        var t = TileConfig()
        switch p {
        case .printer:
            t.title = "Print"; t.kind = .ha; t.symbol = "printer.fill"; t.display = .ring; t.unit = "%"
        case .vpn:
            t.title = "VPN"; t.kind = .vpn; t.symbol = "lock.shield.fill"; t.display = .status; t.interval = 15
        case .claude:
            t.title = "Claude"; t.kind = .claude; t.symbol = "sparkles"; t.display = .value; t.hi = 0; t.interval = 60
        case .group:
            t.title = "Scripts"; t.kind = .group; t.symbol = "square.grid.2x2.fill"
        case .downloads, .trash, .clipboard:
            let k: StackKind = p == .downloads ? .downloads : p == .trash ? .trash : .clipboard
            t.title = k == .clipboard ? "Clipboard" : k.label; t.kind = .stack; t.stack = k; t.symbol = k.symbol
        case .herdr:
            t.title = "Agents"; t.kind = .herdr; t.symbol = "terminal.fill"; t.display = .ring; t.interval = 5
            t.command = "Terminal"
        case .spotify:
            t.title = "Spotify"; t.kind = .spotify; t.symbol = "music.note"; t.span = 2; t.interval = 5
        case .cpu:
            t.title = "CPU"; t.kind = .system; t.metric = .cpu; t.symbol = "cpu"; t.display = .ring; t.interval = 10
        case .battery:
            t.title = "Battery"; t.kind = .system; t.metric = .battery; t.symbol = "battery.75percent"
            t.display = .ring; t.interval = 60
        case .command:
            t.title = "Command"; t.kind = .shell; t.symbol = "terminal.fill"
        case .url:
            t.title = "URL"; t.kind = .http; t.symbol = "network"
        case .clock:
            t.title = "Clock"; t.kind = .clock; t.symbol = "clock"
        case .weather:
            t.title = "Weather"; t.kind = .weather; t.symbol = "cloud.sun.fill"; t.display = .value; t.interval = 600
        case .folder:
            t.title = "Downloads"; t.kind = .button; t.symbol = "folder.fill"
            t.action = .folder; t.actionTarget = "~/Downloads"
        case .server:
            t.title = "Server"; t.kind = .button; t.symbol = "externaldrive.connected.to.line.below.fill"
            t.action = .server; t.actionTarget = "smb://"
        case .goTo:
            t.title = "Go to"; t.kind = .button; t.symbol = "folder.badge.gearshape"
            t.action = .goTo; t.actionTarget = "~/"
        case .connect:
            t.title = "Connect"; t.kind = .button; t.symbol = "server.rack"
            t.action = .connect; t.actionTarget = "smb://"
        }
        tiles.append(t)
        refreshAll()
    }

    func move(_ id: UUID, by offset: Int) {
        guard let i = tiles.firstIndex(where: { $0.id == id }) else { return }
        // Move within the same side
        let side = tiles[i].side
        let edge = tiles[i].edge
        let same = tiles.indices.filter { tiles[$0].side == side && tiles[$0].edge == edge }
        guard let pos = same.firstIndex(of: i), same.indices.contains(pos + offset) else { return }
        tiles.swapAt(i, same[pos + offset])
    }

    /// Drag and drop in Settings: puts a tile before another one and gives it that tile's place.
    func move(_ id: UUID, before target: UUID) {
        guard id != target, let i = tiles.firstIndex(where: { $0.id == id }) else { return }
        var t = tiles.remove(at: i)
        guard let j = tiles.firstIndex(where: { $0.id == target }) else { tiles.insert(t, at: i); return }
        t.side = tiles[j].side
        t.edge = tiles[j].edge
        tiles.insert(t, at: j)
    }
}

// MARK: Sources

enum TileProviders {
    static func compute(_ t: TileConfig, token: String?) async -> TileValue? {
        switch t.kind {
        case .ha: return nil
        case .shell: return shellValue(t)
        case .http: return await httpValue(t, token: token)
        case .vpn: return vpn()
        case .system: return system(t)
        case .claude: return claude(t)
        case .herdr: return Herdr.fetch(t)
        case .weather: return await weather(t)
        case .spotify: return Spotify.fetch()
        case .clock, .button, .stack, .group: return nil
        }
    }

    // Weather via Open-Meteo (free, no key)

    private static let geoLock = NSLock()
    private static var geoCache: [String: [Double]] = [:]
    private static func cachedCoord(_ key: String) -> [Double]? {
        geoLock.lock(); defer { geoLock.unlock() }
        return geoCache[key]
    }
    private static func storeCoord(_ key: String, _ v: [Double]) {
        geoLock.lock(); defer { geoLock.unlock() }
        geoCache[key] = v
    }

    private static func json(_ url: URL) async -> [String: Any]? {
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("Dokko", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              ((resp as? HTTPURLResponse)?.statusCode ?? 0) < 300 else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func weatherSymbol(code: Int, day: Bool) -> String {
        switch code {
        case 0: return day ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return day ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 61...67: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 80...82: return "cloud.heavyrain.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    static func weather(_ t: TileConfig) async -> TileValue? {
        let place = t.place.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !place.isEmpty else { return TileValue(text: "place?") }
        let key = place.lowercased()
        var coord = cachedCoord(key)
        if coord == nil {
            var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
            c.queryItems = [URLQueryItem(name: "name", value: place), URLQueryItem(name: "count", value: "1"),
                            URLQueryItem(name: "language", value: "en"), URLQueryItem(name: "format", value: "json")]
            guard let url = c.url, let obj = await json(url),
                  let r = (obj["results"] as? [[String: Any]])?.first,
                  let lat = (r["latitude"] as? NSNumber)?.doubleValue,
                  let lon = (r["longitude"] as? NSNumber)?.doubleValue else { return TileValue(text: "unknown") }
            coord = [lat, lon]
            storeCoord(key, [lat, lon])
        }
        guard let ll = coord else { return nil }
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [URLQueryItem(name: "latitude", value: String(ll[0])),
                        URLQueryItem(name: "longitude", value: String(ll[1])),
                        URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day")]
        guard let url = c.url, let obj = await json(url),
              let cur = obj["current"] as? [String: Any],
              let temp = (cur["temperature_2m"] as? NSNumber)?.doubleValue else { return TileValue(text: "error") }
        let code = (cur["weather_code"] as? NSNumber)?.intValue ?? 3
        let day = ((cur["is_day"] as? NSNumber)?.intValue ?? 1) == 1
        return TileValue(text: "\(Int(temp.rounded()))°", fraction: nil, ok: nil,
                         symbol: weatherSymbol(code: code, day: day))
    }

    static func shell(_ command: String, timeout: TimeInterval = 15) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lc", command]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
            if p.isRunning { p.terminate() }
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8)
    }

    /// The first line is the text. "text|42" adds a 0-100 progress for the ring.
    static func shellValue(_ t: TileConfig) -> TileValue {
        guard !t.command.isEmpty else { return TileValue(text: "cmd?") }
        guard let out = shell(t.command) else { return TileValue(text: "error") }
        let line = out.split(separator: "\n").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        if line.isEmpty { return TileValue(text: "–") }
        if let bar = line.lastIndex(of: "|"), let pct = Double(line[line.index(after: bar)...]
            .trimmingCharacters(in: .whitespaces)) {
            let text = String(line[..<bar]).trimmingCharacters(in: .whitespaces)
            return TileValue(text: text, fraction: Swift.min(Swift.max(pct / 100, 0), 1), ok: nil)
        }
        return TileValue.fromString(line, unit: t.unit, lo: t.lo, hi: t.hi)
    }

    static func httpValue(_ t: TileConfig, token: String?) async -> TileValue {
        guard let url = URL(string: t.url), !t.url.isEmpty else { return TileValue(text: "URL?") }
        var req = URLRequest(url: url, timeoutInterval: 10)
        if let token, !token.isEmpty { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              ((resp as? HTTPURLResponse)?.statusCode ?? 0) < 300 else { return TileValue(text: "error") }
        let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        var cur: Any? = obj
        for part in t.jsonPath.split(separator: ".").map(String.init) {
            if let d = cur as? [String: Any] { cur = d[part] }
            else if let a = cur as? [Any], let i = Int(part), a.indices.contains(i) { cur = a[i] }
            else { cur = nil; break }
        }
        return TileValue.fromAny(cur, unit: t.unit, lo: t.lo, hi: t.hi)
    }

    static func vpn() -> TileValue {
        let out = shell("scutil --nc list 2>/dev/null; ifconfig -a 2>/dev/null") ?? ""
        var connected = out.contains("(Connected)")
        if !connected {
            var name = ""
            var hasV4 = false
            for line in out.split(separator: "\n", omittingEmptySubsequences: false) {
                if let f = line.first, f != " ", f != "\t" {
                    if name.hasPrefix("utun"), hasV4 { connected = true }
                    name = String(line.split(separator: ":").first ?? "")
                    hasV4 = false
                } else {
                    let parts = line.split(separator: " ")
                    if let i = parts.firstIndex(of: "inet"), i + 1 < parts.count,
                       !parts[i + 1].hasPrefix("169.254") { hasV4 = true }
                }
            }
            if name.hasPrefix("utun"), hasV4 { connected = true }
        }
        return TileValue(text: connected ? "On" : "Off", fraction: nil, ok: connected)
    }

    private static func match(_ pattern: String, in text: String) -> Double? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              m.numberOfRanges > 1, let r = Range(m.range(at: 1), in: text) else { return nil }
        return Double(text[r].replacingOccurrences(of: ",", with: "."))
    }

    private static func percent(_ v: Double) -> TileValue {
        TileValue(text: "\(Int(v.rounded()))%", fraction: Swift.min(Swift.max(v / 100, 0), 1), ok: nil)
    }

    static func system(_ t: TileConfig) -> TileValue {
        switch t.metric {
        case .cpu:
            let out = shell("top -l 1 -n 0 | grep 'CPU usage'") ?? ""
            guard let idle = match("([0-9]+[.,]?[0-9]*)% idle", in: out) else { return TileValue(text: "?") }
            return percent(100 - idle)
        case .memory:
            let out = shell("memory_pressure | grep 'free percentage'") ?? ""
            guard let free = match("free percentage:\\s*([0-9]+)", in: out) else { return TileValue(text: "?") }
            return percent(100 - free)
        case .battery:
            let out = shell("pmset -g batt") ?? ""
            guard let v = match("([0-9]+)%", in: out) else { return TileValue(text: "–") }
            var r = percent(v)
            r.ok = out.contains("charging") && !out.contains("discharging")
            return r
        case .disk:
            let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
            guard let r = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
                  let total = r.volumeTotalCapacity, total > 0,
                  let avail = r.volumeAvailableCapacityForImportantUsage else { return TileValue(text: "?") }
            return percent((1 - Double(avail) / Double(total)) * 100)
        }
    }

    private static func tokens(_ v: Double) -> String {
        if v >= 1_000_000 { return String(format: "%.1fM", v / 1_000_000) }
        if v >= 1_000 { return String(format: "%.0fk", v / 1_000) }
        return String(Int(v))
    }

    /// Counts tokens (input + output + cache creation) from the local Claude Code logs.
    static func claude(_ t: TileConfig) -> TileValue {
        let fm = FileManager.default
        let root = fm.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
        guard let en = fm.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey]) else {
            return TileValue(text: "no logs")
        }
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let start = t.period == .day ? today : (cal.date(byAdding: .day, value: -6, to: today) ?? today)
        let iso1 = ISO8601DateFormatter()
        iso1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso2 = ISO8601DateFormatter()

        var seen = Set<String>()
        var total = 0.0
        for case let url as URL in en where url.pathExtension == "jsonl" {
            guard let m = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
                  m >= start,
                  let data = try? Data(contentsOf: url, options: .mappedIfSafe),
                  let text = String(data: data, encoding: .utf8) else { continue }
            for line in text.split(separator: "\n") where line.contains("\"usage\"") {
                guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                      let msg = obj["message"] as? [String: Any],
                      let usage = msg["usage"] as? [String: Any],
                      let ts = obj["timestamp"] as? String,
                      let date = iso1.date(from: ts) ?? iso2.date(from: ts), date >= start else { continue }
                if let id = msg["id"] as? String, !id.isEmpty {
                    let key = id + ":" + ((obj["requestId"] as? String) ?? "")
                    if !seen.insert(key).inserted { continue }
                }
                for k in ["input_tokens", "output_tokens", "cache_creation_input_tokens"] {
                    total += (usage[k] as? NSNumber)?.doubleValue ?? 0
                }
            }
        }
        let frac: Double? = t.hi > 0 ? Swift.min(total / t.hi, 1) : nil
        return TileValue(text: tokens(total), fraction: frac, ok: nil)
    }
}

// MARK: Display

struct TilesBar: View {
    let side: TileSide
    var edge = false
    let mainTheme: DockTheme
    let width: CGFloat
    @ObservedObject var store = TileStore.shared

    var body: some View {
        let theme = store.sideTheme(side, main: mainTheme)
        let items = store.tiles(on: side, edge: edge)
        ZStack(alignment: .bottom) {
            if theme.showBackground {
                DockBackground(theme: theme)
                    .frame(width: width, height: DockLayout.barHeight(mainTheme))
            }
            HStack(alignment: .bottom, spacing: CGFloat(theme.spacing)) {
                ForEach(items) { tile in
                    TileView(tile: tile, theme: theme, size: CGFloat(mainTheme.iconSize))
                }
            }
            .padding(.bottom, CGFloat(mainTheme.paddingBottom) + DockLayout.dotArea)
        }
        .frame(width: width, height: DockLayout.barHeight(mainTheme), alignment: .bottom)
    }
}

struct TileView: View {
    let tile: TileConfig
    let theme: DockTheme
    let size: CGFloat
    @ObservedObject var ha = HAStore.shared
    @ObservedObject var data = TileData.shared
    @State private var flash = false
    @State private var frameInWindow: CGRect = .zero   // group tiles only: where to open the group

    var body: some View {
        let v = TileStore.shared.value(for: tile)
        let p = theme.effectivePalette
        let fg = p.fg.color
        let main = ThemeStore.shared.theme
        let accent = v.tint?.color ?? (main.tintTiles ? main.tintColor : (tile.color ?? p.ac).color)
        let span = CGFloat(tile.span)
        let width = size * span + CGFloat(theme.spacing) * (span - 1)
        let shape = span > 1 && theme.iconShape == .circle ? AnyShape(Capsule()) : theme.iconShape.makeShape(size: size)
        ZStack {
            shape.fill(theme.iconBackgroundEnabled ? theme.iconBackgroundColor.color : fg.opacity(0.10))
            if tile.kind == .herdr, tile.span > 1, let out = v.output {
                HerdrOutputContent(tile: tile, value: v, output: out, size: size, fg: fg, accent: accent)
            } else {
                content(v, fg, accent)
            }
        }
        .frame(width: width, height: size)
        .shadow(color: .black.opacity(0.25), radius: CGFloat(theme.iconShadow), y: CGFloat(theme.iconShadow) / 3)
        .background {
            if tile.kind == .group {
                GeometryReader { g in
                    Color.clear
                        .onAppear { frameInWindow = g.frame(in: .global) }
                        .onChange(of: g.frame(in: .global)) { f in frameInWindow = f }
                }
            }
        }
        .scaleEffect(flash ? 0.9 : 1)
        .contentShape(Rectangle())
        .onTapGesture {
            guard tile.clickable else { return }
            withAnimation(.easeOut(duration: 0.1)) { flash = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                withAnimation(.easeOut(duration: 0.15)) { flash = false }
            }
            TileStore.shared.perform(tile, from: screenFrame())
        }
        .help(tile.clickable ? tile.title : "")
        .contextMenu {
            if tile.kind == .herdr { HerdrMenu(tile: tile) }
            if tile.kind == .stack { StackMenu(kind: tile.stack) }
        }
    }

    /// The tile's frame on screen: the window under the pointer is the one that was clicked.
    private func screenFrame() -> NSRect? {
        guard tile.kind == .group, frameInWindow != .zero else { return nil }
        // ponytail: a vertical dock is a turned view, so its frame is in dock space; open at the mouse there
        if !tile.edge && ThemeStore.shared.theme.edge.isVertical { return nil }
        let n = NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0)
        guard let w = NSApp.window(withWindowNumber: n) else { return nil }
        let f = frameInWindow
        return NSRect(x: w.frame.minX + f.minX, y: w.frame.maxY - f.maxY, width: f.width, height: f.height)
    }

    @ViewBuilder
    private func content(_ v: TileValue, _ fg: Color, _ accent: Color) -> some View {
        switch tile.kind {
        case .clock:
            ClockTileContent(tile: tile, size: size, fg: fg)
        case .spotify:
            SpotifyTileContent(tile: tile, value: v, size: size, fg: fg)
        case .button, .stack, .group:
            VStack(spacing: 3) {
                TileGlyph(name: tile.symbol, size: size * 0.4, color: accent)
                Text(tile.title)
                    .font(.system(size: size * 0.16, weight: .medium))
                    .foregroundColor(fg.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 3)
        default:
            valueContent(v, fg, accent)
        }
    }

    @ViewBuilder
    private func valueContent(_ v: TileValue, _ fg: Color, _ accent: Color) -> some View {
        let sym = v.symbol ?? tile.symbol
        switch tile.display {
        case .ring:
            ZStack {
                Circle().stroke(fg.opacity(0.15), lineWidth: size * 0.09)
                Circle()
                    .trim(from: 0, to: CGFloat(v.fraction ?? 0))
                    .stroke(accent, style: StrokeStyle(lineWidth: size * 0.09, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.4), value: v.fraction)
                VStack(spacing: 0) {
                    TileGlyph(name: sym, size: size * 0.2, color: accent)
                    Text(v.text)
                        .font(.system(size: size * 0.22, weight: .bold, design: .rounded))
                        .foregroundColor(fg)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                }
                .padding(size * 0.16)
            }
            .padding(size * 0.08)
        case .status:
            VStack(spacing: 2) {
                TileGlyph(name: sym, size: size * 0.36, color: (v.ok ?? false) ? accent : fg.opacity(0.4))
                Text(v.text)
                    .font(.system(size: size * 0.2, weight: .bold, design: .rounded))
                    .foregroundColor(fg)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        case .value:
            VStack(spacing: 1) {
                TileGlyph(name: sym, size: size * 0.2, color: accent)
                Text(v.text)
                    .font(.system(size: size * 0.3, weight: .bold, design: .rounded))
                    .foregroundColor(fg)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text(tile.title)
                    .font(.system(size: size * 0.15))
                    .foregroundColor(fg.opacity(0.7))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 4)
        }
    }
}


/// Clock with time and date (or the place name for another time zone).
struct ClockTileContent: View {
    let tile: TileConfig
    let size: CGFloat
    let fg: Color

    private func text(_ date: Date, _ format: String, _ tz: TimeZone) -> String {
        let f = DateFormatter()
        f.locale = Locale.current
        f.timeZone = tz
        f.dateFormat = format
        return f.string(from: date)
    }

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            let tz = TimeZone(identifier: tile.timezone) ?? .current
            VStack(spacing: 1) {
                Text(text(ctx.date, "HH:mm", tz))
                    .font(.system(size: size * 0.32, weight: .bold, design: .rounded))
                    .foregroundColor(fg)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text(tile.timezone.isEmpty ? text(ctx.date, "EEE d MMM", tz) : tile.title)
                    .font(.system(size: size * 0.15))
                    .foregroundColor(fg.opacity(0.7))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 3)
        }
    }
}


// MARK: Tiles at the screen edge

enum EdgeLayout {
    /// Distance to the bottom edge (same value as for the dock).
    static func margin(_ t: DockTheme) -> CGFloat { max(CGFloat(t.bottomMargin), 0) }
    /// Distance to the side of the screen (adjustable per side).
    static func sideMargin(_ side: TileSide, _ t: DockTheme) -> CGFloat {
        TileStore.shared.edgeMargin(side, main: t)
    }

    static func panelSize(_ side: TileSide, _ t: DockTheme, barWidth w: CGFloat) -> CGSize {
        CGSize(width: w + sideMargin(side, t) + 40,
               height: DockLayout.barHeight(t) + margin(t) + CGFloat(t.shadowRadius) + 12)
    }

    /// The visible bar in screen coordinates (AppKit, y up).
    static func barRect(_ side: TileSide, theme t: DockTheme, barWidth w: CGFloat, screen: NSScreen) -> NSRect {
        let m = sideMargin(side, t)
        let x = side == .left ? screen.frame.minX + m : screen.frame.maxX - m - w
        return NSRect(x: x, y: screen.frame.minY + CGFloat(t.bottomMargin),
                      width: w, height: DockLayout.barHeight(t))
    }
}

struct EdgeTilesView: View {
    let side: TileSide
    @ObservedObject var store = ThemeStore.shared
    @ObservedObject var tileStore = TileStore.shared

    var body: some View {
        let t = store.theme
        let w = tileStore.sideWidth(side, main: t, edge: true)
        let size = EdgeLayout.panelSize(side, t, barWidth: w)
        TilesBar(side: side, edge: true, mainTheme: t, width: w)
            .padding(side == .left ? .leading : .trailing, EdgeLayout.sideMargin(side, t))
            .padding(.bottom, EdgeLayout.margin(t))
            .frame(width: size.width, height: size.height,
                   alignment: side == .left ? .bottomLeading : .bottomTrailing)
    }
}
