import AppKit
import SwiftUI

/// Spotify tile: what's playing, with previous / play-pause / next.
/// Talks to Spotify through its own AppleScript support: macOS' Now Playing info is closed to
/// non-Apple apps since macOS 15.4. The first use asks "Dokko wants to control Spotify" (Automation).
enum Spotify {
    static let bundleID = "com.spotify.client"
    static let green = Color(red: 0.11, green: 0.73, blue: 0.33)

    static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    /// Messages shown instead of a track (TileValue with ok == nil).
    static let notOpen = "Not open"
    static let noAccess = "No access"
    static let nothing = "Nothing playing"

    private static let query = """
    tell application id "com.spotify.client"
        set t to current track
        return (player state as text) & linefeed & (name of t) & linefeed & (artist of t) & linefeed & (artwork url of t)
    end tell
    """

    /// Polled by TileStore; never starts Spotify.
    static func fetch() -> TileValue {
        guard isRunning else { return TileValue(text: notOpen) }
        let (out, err) = osascript(query)
        // -1743: the user said no to Automation for Spotify.
        if err.contains("-1743") { return TileValue(text: noAccess) }
        return parse(out)
    }

    /// osascript's output: state, title, artist, artwork URL, one per line.
    static func parse(_ out: String) -> TileValue {
        let l = out.components(separatedBy: "\n")
        guard l.count >= 2, !l[1].trimmingCharacters(in: .whitespaces).isEmpty else { return TileValue(text: nothing) }
        let art = l.count > 3 ? l[3].trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return TileValue(text: l[1], ok: l[0] == "playing", output: l.count > 2 ? l[2] : "",
                         art: art.isEmpty ? nil : art)
    }

    /// command: "playpause", "next track" or "previous track". Updates the tile right after.
    static func send(_ command: String, tile: UUID) {
        DispatchQueue.global(qos: .userInitiated).async {
            guard isRunning else { return }
            _ = osascript("tell application id \"\(bundleID)\" to \(command)")
            let v = fetch()
            DispatchQueue.main.async { TileData.shared.values[tile] = v }
        }
    }

    static func open() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    static func openAutomationSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
    }

    // ponytail: osascript per poll (every 5 s) instead of NSAppleScript, which isn't safe off the main
    // thread and would freeze the dock while macOS shows the permission prompt.
    private static func osascript(_ script: String) -> (out: String, err: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script]
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        do { try p.run() } catch { return ("", "") }
        DispatchQueue.global().asyncAfter(deadline: .now() + 10) { if p.isRunning { p.terminate() } }
        let o = out.fileHandleForReading.readDataToEndOfFile()
        let e = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (String(decoding: o, as: UTF8.self).trimmingCharacters(in: .newlines),
                String(decoding: e, as: UTF8.self))
    }
}

/// Spotify tile content: cover, title and artist, controls; narrow: cover with play-pause.
struct SpotifyTileContent: View {
    let tile: TileConfig
    let value: TileValue
    let size: CGFloat
    let fg: Color

    var body: some View {
        if value.ok == nil {
            message
        } else if tile.span > 1 {
            HStack(spacing: size * 0.1) {
                cover.frame(width: size * 0.78, height: size * 0.78)
                VStack(alignment: .leading, spacing: 1) {
                    Text(value.text).font(.system(size: size * 0.17, weight: .bold)).foregroundColor(fg)
                    Text(value.output ?? "").font(.system(size: size * 0.14)).foregroundColor(fg.opacity(0.7))
                    HStack(spacing: size * 0.12) {
                        control("backward.fill", "previous track")
                        control(value.ok == true ? "pause.fill" : "play.fill", "playpause")
                        control("forward.fill", "next track")
                        Spacer(minLength: 0)
                        label
                    }
                    .padding(.top, 2)
                }
                .lineLimit(1)
            }
            .padding(.horizontal, size * 0.11)
        } else {
            ZStack {
                cover.opacity(0.55)
                control(value.ok == true ? "pause.fill" : "play.fill", "playpause", scale: 0.34)
            }
            .overlay(alignment: .bottom) { label.padding(.bottom, size * 0.04) }
            .padding(size * 0.08)
        }
    }

    /// Not open, no access or nothing playing: the Spotify name and what to do.
    private var message: some View {
        VStack(spacing: 2) {
            Image(systemName: "music.note").font(.system(size: size * 0.26, weight: .semibold)).foregroundColor(Spotify.green)
            Text("Spotify").font(.system(size: size * 0.16, weight: .bold)).foregroundColor(fg)
            Text(value.text).font(.system(size: size * 0.13)).foregroundColor(fg.opacity(0.7))
        }
        .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 3)
        .help(value.text == Spotify.noAccess ? "Allow Dokko under Privacy & Security > Automation > Spotify"
              : "Click to open Spotify")
    }

    private var label: some View {
        Text("Spotify").font(.system(size: size * 0.11, weight: .semibold)).foregroundColor(Spotify.green)
    }

    private var cover: some View {
        AsyncImage(url: value.art.flatMap(URL.init(string:))) { img in
            img.resizable().scaledToFill()
        } placeholder: {
            Image(systemName: "music.note").font(.system(size: size * 0.3)).foregroundColor(Spotify.green)
        }
        .clipShape(RoundedRectangle(cornerRadius: size * 0.08))
    }

    private func control(_ symbol: String, _ command: String, scale: CGFloat = 0.17) -> some View {
        Button { Spotify.send(command, tile: tile.id) } label: {
            Image(systemName: symbol).font(.system(size: size * scale, weight: .bold)).foregroundColor(fg)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

#if DEBUG
enum SpotifySelfTest {
    static func run() {
        let v = Spotify.parse("playing\nForgotten\nSome Artist\nhttps://i.scdn.co/image/x")
        assert(v.text == "Forgotten" && v.ok == true && v.output == "Some Artist" && v.art == "https://i.scdn.co/image/x")
        let p = Spotify.parse("paused\nSong\nArtist\n")
        assert(p.ok == false && p.art == nil)
        assert(Spotify.parse("").ok == nil && Spotify.parse("").text == Spotify.nothing)
        assert(Spotify.parse("stopped\n\n\n").text == Spotify.nothing)
        print("spotify selftest ok")
    }
}
#endif
