import SwiftUI
import AppKit

/// One agent pane in herdr (https://herdr.dev), from `herdr agent list`.
struct HerdrAgent: Equatable, Identifiable {
    let id: String          // pane_id, e.g. "w2G:p1"
    let title: String
    let status: String      // working, blocked, done, idle, unknown
    let seq: Int            // state_change_seq: higher = changed more recently
    var workspaceID = ""
    var workspace = ""      // the workspace's label, e.g. "dokko"

    var needsYou: Bool { status == "blocked" || status == "done" }
    var statusLabel: String {
        switch status {
        case "blocked": return "waiting for you"
        case "done": return "done"
        case "working": return "working"
        case "idle": return "idle"
        default: return status
        }
    }
}

enum Herdr {
    // ponytail: login shells don't always have ~/.local/bin (herdr's install folder) in PATH
    private static let cli = "PATH=\"$HOME/.local/bin:$PATH\" herdr"

    static func parse(_ data: Data) -> [HerdrAgent]? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = (obj["result"] as? [String: Any])?["agents"] as? [[String: Any]] else { return nil }
        return list.compactMap { a in
            guard let pane = a["pane_id"] as? String else { return nil }
            let cwd = (a["cwd"] as? String).map { ($0 as NSString).lastPathComponent } ?? pane
            let title = (a["terminal_title_stripped"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? cwd
            return HerdrAgent(id: pane, title: title, status: a["agent_status"] as? String ?? "unknown",
                              seq: (a["state_change_seq"] as? NSNumber)?.intValue ?? 0,
                              workspaceID: a["workspace_id"] as? String ?? "")
        }
    }

    /// workspace_id -> label, from `herdr workspace list`.
    static func parseWorkspaces(_ data: Data) -> [String: String] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = (obj["result"] as? [String: Any])?["workspaces"] as? [[String: Any]] else { return [:] }
        var map: [String: String] = [:]
        for w in list { if let id = w["workspace_id"] as? String { map[id] = w["label"] as? String ?? id } }
        return map
    }

    /// The conversation part of an agent's screen: drops the input box and status bar below it,
    /// empty lines and separators, and keeps the last `lines` lines.
    static func clean(_ screen: String, lines: Int) -> String {
        var rows = screen.components(separatedBy: "\n")
        if let prompt = rows.lastIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("❯") }) {
            var cut = prompt
            if cut > 0, rows[cut - 1].hasPrefix("──") { cut -= 1 }
            rows = Array(rows[..<cut])
        }
        let kept = rows.map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("──") }
        return kept.suffix(lines).joined(separator: "\n")
    }

    /// Agents that need you first (waiting, then done; longest waiting first), then the rest.
    static func sorted(_ agents: [HerdrAgent]) -> [HerdrAgent] {
        func rank(_ a: HerdrAgent) -> Int { ["blocked": 0, "done": 1, "working": 2][a.status] ?? 3 }
        return agents.sorted { (rank($0), $0.seq) < (rank($1), $1.seq) }
    }

    /// Number shown = agents that need you, else agents at work. Ring = share at work.
    static func value(_ agents: [HerdrAgent], _ t: TileConfig) -> TileValue {
        let blocked = agents.filter { $0.status == "blocked" }.count
        let done = agents.filter { $0.status == "done" }.count
        let working = agents.filter { $0.status == "working" }.count
        let frac = agents.isEmpty ? nil : Double(working) / Double(agents.count)
        if blocked > 0 {
            return TileValue(text: "\(blocked + done)", fraction: frac, ok: true,
                             symbol: "hand.raised.fill", tint: RGBA(1.0, 0.6, 0.15))
        }
        if done > 0 {
            return TileValue(text: "\(done)", fraction: frac, ok: true,
                             symbol: "checkmark.circle.fill", tint: RGBA(0.3, 0.8, 0.45))
        }
        if working > 0 { return TileValue(text: "\(working)", fraction: frac, ok: false) }
        return TileValue(text: agents.isEmpty ? "–" : "idle", fraction: frac, ok: false, symbol: "moon.zzz.fill")
    }

    static func fetch(_ t: TileConfig) -> TileValue {
        guard let out = TileProviders.shell("\(cli) agent list", timeout: 5),
              var agents = parse(Data(out.utf8)) else { return TileValue(text: "off", ok: false) }
        let names = parseWorkspaces(Data((TileProviders.shell("\(cli) workspace list", timeout: 5) ?? "").utf8))
        for i in agents.indices { agents[i].workspace = names[agents[i].workspaceID] ?? agents[i].workspaceID }
        let list = sorted(agents)
        let labels = Set(names.values).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        DispatchQueue.main.async {
            TileData.shared.herdr = list
            if TileData.shared.herdrWorkspaces != labels { TileData.shared.herdrWorkspaces = labels }
        }
        let ws = t.entity.trimmingCharacters(in: .whitespaces)
        guard !ws.isEmpty else { return value(list, t) }
        guard let a = list.first(where: { $0.workspace == ws }) else { return TileValue(text: "no agent", ok: false) }
        var v = value([a], t)
        v.text = ["blocked": "waiting", "working": "working", "done": "done", "idle": "idle"][a.status] ?? a.status
        v.fraction = nil
        if t.span > 1, let screen = TileProviders.shell("\(cli) agent read '\(a.id)' --lines 40", timeout: 5) {
            v.output = clean(screen, lines: 12)   // the view shows as many as fit
        }
        return v
    }

    /// The agent a tile stands for: in its workspace, or the one that needs you most.
    static func agent(for t: TileConfig) -> HerdrAgent? {
        let ws = t.entity.trimmingCharacters(in: .whitespaces)
        let list = TileData.shared.herdr
        return ws.isEmpty ? list.first(where: \.needsYou) : list.first(where: { $0.workspace == ws })
    }

    /// Click: go to the agent that needs you most (or just bring the terminal forward).
    static func open(_ t: TileConfig, agent: HerdrAgent? = nil) {
        let target = agent ?? Self.agent(for: t)
        let app = t.command.trimmingCharacters(in: .whitespaces).isEmpty ? "Terminal" : t.command
        DispatchQueue.global(qos: .userInitiated).async {
            if let target { _ = TileProviders.shell("\(cli) agent focus '\(target.id)'", timeout: 5) }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            p.arguments = ["-a", app]
            try? p.run()
            DispatchQueue.main.async { TileStore.shared.refreshAll() }
        }
    }
}

/// A wide herdr tile with a workspace: status line on top, the latest output below.
struct HerdrOutputContent: View {
    let tile: TileConfig
    let value: TileValue
    let output: String
    let size: CGFloat
    let fg: Color
    let accent: Color

    private var pad: CGFloat { size * 0.1 }
    private var header: CGFloat { size * 0.13 }
    private var font: CGFloat { size * 0.1 * CGFloat(tile.textScale) }

    /// Lines that fit below the header; bigger text = fewer lines.
    private var lines: [String] {
        let room: CGFloat = size - pad * 2 - header * 1.3
        let fit: Int = max(1, Int(room / (font * 1.2)))
        return output.split(separator: "\n").suffix(fit).map(String.init)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: size * 0.03) {
            HStack(spacing: size * 0.05) {
                TileGlyph(name: value.symbol ?? tile.symbol, size: header, color: accent)
                Text(tile.title.isEmpty ? tile.entity : tile.title)
                    .font(.system(size: header, weight: .semibold))
                    .foregroundColor(fg)
                Spacer(minLength: 2)
                Text(value.text)
                    .font(.system(size: size * 0.11, weight: .medium))
                    .foregroundColor(accent)
            }
            .lineLimit(1)
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line).lineLimit(1)
                }
            }
            .font(.system(size: font))
            .foregroundColor(fg.opacity(0.8))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .padding(pad)
    }
}

/// Right-click menu on a herdr tile: every agent, the ones that need you first.
struct HerdrMenu: View {
    let tile: TileConfig
    @ObservedObject var data = TileData.shared

    var body: some View {
        if data.herdr.isEmpty { Text("No agents (is herdr running?)") }
        ForEach(data.herdr) { a in
            Button("\(a.needsYou ? "● " : "")\(a.title) — \(a.statusLabel)") { Herdr.open(tile, agent: a) }
        }
        Divider()
        Button("Open \(tile.command.isEmpty ? "Terminal" : tile.command)") { Herdr.open(tile, agent: nil) }
    }
}

#if DEBUG
/// Run with `DOKKO_SELFTEST=herdr swift run` to check the parser and summary.
enum HerdrSelfTest {
    static func run() {
        let json = """
        {"result":{"agents":[
          {"pane_id":"a","agent_status":"done","state_change_seq":5,"terminal_title_stripped":"A"},
          {"pane_id":"b","agent_status":"working","state_change_seq":9,"cwd":"/x/dokko"},
          {"pane_id":"c","agent_status":"blocked","state_change_seq":7,"terminal_title_stripped":""},
          {"pane_id":"d","agent_status":"done","state_change_seq":2}]}}
        """
        let list = Herdr.sorted(Herdr.parse(Data(json.utf8))!)
        assert(list.map(\.id) == ["c", "d", "a", "b"], "order: \(list.map(\.id))")
        assert(list[3].title == "dokko" && list[0].title == "c")
        let v = Herdr.value(list, TileConfig())
        assert(v.text == "3" && v.symbol == "hand.raised.fill" && v.fraction == 0.25)
        assert(Herdr.value([], TileConfig()).text == "–")
        assert(Herdr.parse(Data("nope".utf8)) == nil)
        let screen = "old\n\n✻ Crunched for 1m\n\nrecap line\n────────\n❯ \n────────\n  [Opus] gfx | main\n  status"
        assert(Herdr.clean(screen, lines: 2) == "✻ Crunched for 1m\nrecap line", Herdr.clean(screen, lines: 2))
        assert(Herdr.clean("a\nb", lines: 5) == "a\nb")
        let ws = Herdr.parseWorkspaces(Data(#"{"result":{"workspaces":[{"workspace_id":"w1","label":"dokko"}]}}"#.utf8))
        assert(ws == ["w1": "dokko"])
        print("herdr selftest ok")
    }
}
#endif
