import SwiftUI
import AppKit

/// One agent pane in herdr (https://herdr.dev), from `herdr agent list`.
struct HerdrAgent: Equatable, Identifiable {
    let id: String          // pane_id, e.g. "w2G:p1"
    let title: String
    let status: String      // working, blocked, done, idle, unknown
    let seq: Int            // state_change_seq: higher = changed more recently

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
                              seq: (a["state_change_seq"] as? NSNumber)?.intValue ?? 0)
        }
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
              let agents = parse(Data(out.utf8)) else { return TileValue(text: "off", ok: false) }
        let list = sorted(agents)
        DispatchQueue.main.async { TileData.shared.herdr = list }
        return value(list, t)
    }

    /// Click: go to the agent that needs you most (or just bring the terminal forward).
    static func open(_ t: TileConfig, agent: HerdrAgent? = nil) {
        let target = agent ?? TileData.shared.herdr.first(where: \.needsYou)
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
        print("herdr selftest ok")
    }
}
#endif
