import Foundation
import AppKit
import CryptoKit

/// Looks for new releases on GitHub and installs them (replaces the app and relaunches).
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    static let repo = "ekoppen/dokko"
    private let autoKey = "dokko.autoCheckUpdates"
    private let betaKey = "dokko.betaUpdates"
    /// Releases are signed in CI with the matching private key (scripts/sign-update.swift);
    /// an update whose signature doesn't match is never installed.
    nonisolated static let publicKey = "1LpzfCCCL3oGMtiwCCT7boptOC8YUFohTbnyJAb0A/M="
    private let tokenAccount = "github"

    @Published var status = ""
    @Published var busy = false
    @Published var availableVersion: String?
    @Published var tokenSaved: Bool
    @Published var autoCheck: Bool {
        didSet { UserDefaults.standard.set(autoCheck, forKey: autoKey) }
    }
    /// Also offer test versions (pre-releases), not only stable ones.
    @Published var beta: Bool {
        didSet { UserDefaults.standard.set(beta, forKey: betaKey); availableVersion = nil; notes = nil
                Task { await check() } }   // the other channel may have a newer version
    }
    /// What's new in the available version.
    @Published var notes: String?

    private var assetURL: URL?
    private var signatureURL: URL?
    private var cachedToken: String?

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    private init() {
        let d = UserDefaults.standard
        autoCheck = d.object(forKey: autoKey) == nil ? true : d.bool(forKey: autoKey)
        beta = d.bool(forKey: betaKey)
        let t = Keychain.get(account: tokenAccount)
        cachedToken = t
        tokenSaved = t != nil
    }

    func saveToken(_ token: String) {
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        Keychain.set(t, account: tokenAccount)
        cachedToken = t.isEmpty ? nil : t
        tokenSaved = cachedToken != nil
        status = tokenSaved ? "GitHub token saved." : "GitHub token removed."
    }

    func checkOnLaunch() {
        guard autoCheck else { return }
        Task { await check(silent: true) }
    }

    // MARK: Checking

    private struct Release: Decodable {
        struct Asset: Decodable { let name: String; let url: String }
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
        let body: String?
        let assets: [Asset]
    }

    private func makeRequest(_ url: URL, accept: String) -> URLRequest {
        var r = URLRequest(url: url)
        r.setValue(accept, forHTTPHeaderField: "Accept")
        r.setValue("Dokko", forHTTPHeaderField: "User-Agent")
        if let t = cachedToken { r.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }
        r.timeoutInterval = 20
        return r
    }

    func check(silent: Bool = false) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        if !silent { status = "Checking for updates…" }
        do {
            let url = URL(string: "https://api.github.com/repos/\(Self.repo)/releases?per_page=10")!
            let (data, resp) = try await URLSession.shared.data(
                for: makeRequest(url, accept: "application/vnd.github+json"))
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 else {
                if !silent {
                    status = (code == 404 || code == 401 || code == 403)
                        ? "No access to GitHub (\(code)). The repo is private: enter a token below."
                        : "GitHub returned error \(code)."
                }
                return
            }
            let releases = try JSONDecoder().decode([Release].self, from: data)
            let arch = Self.arch
            guard let rel = Self.pick(releases.map { ($0.draft, $0.prerelease) }, beta: beta).map({ releases[$0] }),
                  let asset = rel.assets.first(where: { $0.name.hasSuffix(".zip") && $0.name.contains(arch) })
                        ?? rel.assets.first(where: { $0.name.hasSuffix(".zip") }) else {
                if !silent { status = "No release found." }
                return
            }
            let latest = rel.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            if Self.isNewer(latest, than: currentVersion) {
                availableVersion = latest
                assetURL = URL(string: asset.url)
                signatureURL = rel.assets.first { $0.name == asset.name + ".sig" }.flatMap { URL(string: $0.url) }
                notes = rel.body.map(Self.plainNotes)
                status = "Version \(latest) is available (you have \(currentVersion))."
            } else {
                availableVersion = nil
                assetURL = nil
                notes = nil
                if !silent { status = "You're up to date (\(currentVersion))." }
            }
        } catch {
            if !silent { status = "Check failed: \(error.localizedDescription)" }
        }
    }

    /// Index of the newest release to offer: no drafts, and pre-releases only on the beta channel.
    static func pick(_ releases: [(draft: Bool, prerelease: Bool)], beta: Bool) -> Int? {
        releases.firstIndex { !$0.draft && (beta || !$0.prerelease) }
    }

    /// Release notes without Markdown headings and the "Full Changelog" link.
    static func plainNotes(_ body: String) -> String {
        body.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("**Full Changelog") }
            .map { $0.hasPrefix("#") ? $0.trimmingCharacters(in: CharacterSet(charactersIn: "# ")) : $0 }
            .joined(separator: "\n")
    }

    /// The unpacked app's version must be the one offered, and newer than the running one (no downgrades).
    static func acceptable(_ inside: String, offered: String, current: String) -> Bool {
        !isNewer(inside, than: offered) && !isNewer(offered, than: inside) && isNewer(inside, than: current)
    }

    static func verify(_ data: Data, signature: String, publicKey: String = publicKey) -> Bool {
        guard let sig = Data(base64Encoded: signature.trimmingCharacters(in: .whitespacesAndNewlines)),
              let raw = Data(base64Encoded: publicKey),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw) else { return false }
        return key.isValidSignature(sig, for: data)
    }

    static var arch: String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }

    /// "0.64" is newer than "0.64-beta.3": the part after "-" marks a test version of that same release.
    static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: Substring) -> [Int] {
            s.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        }
        func compare(_ x: [Int], _ y: [Int]) -> Bool? {
            for i in 0..<max(x.count, y.count) {
                let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
                if l != r { return l > r }
            }
            return nil
        }
        let sa = a.split(separator: "-", maxSplits: 1), sb = b.split(separator: "-", maxSplits: 1)
        guard let ca = sa.first, let cb = sb.first else { return false }
        if let r = compare(parts(ca), parts(cb)) { return r }
        switch (sa.count > 1, sb.count > 1) {
        case (false, true): return true      // release after its test versions
        case (true, true): return compare(parts(sa[1]), parts(sb[1])) ?? false
        default: return false
        }
    }

    // MARK: Installing

    func install() async {
        guard !busy, let assetURL, let version = availableVersion else { return }
        busy = true
        defer { busy = false }
        let appURL = Bundle.main.bundleURL
        guard appURL.pathExtension == "app" else {
            status = "Updating only works from an app bundle (not with swift run)."
            return
        }
        do {
            status = "Downloading \(version)…"
            let (tmp, resp) = try await URLSession.shared.download(
                for: makeRequest(assetURL, accept: "application/octet-stream"))
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 else { status = "Download failed (error \(code))."; return }

            status = "Checking the signature…"
            guard let signatureURL else {
                status = "This release isn't signed, so it isn't installed. Download it from GitHub yourself if you trust it."
                return
            }
            let (sig, sigResp) = try await URLSession.shared.data(
                for: makeRequest(signatureURL, accept: "application/octet-stream"))
            guard (sigResp as? HTTPURLResponse)?.statusCode == 200,
                  Self.verify(try Data(contentsOf: tmp), signature: String(decoding: sig, as: UTF8.self)) else {
                NSLog("Dokko: update \(version) has no valid signature; not installed")
                status = "The download's signature doesn't match. It may be damaged or not from Dokko, so it isn't installed."
                return
            }

            status = "Unpacking…"
            let work = FileManager.default.temporaryDirectory
                .appendingPathComponent("dokko-update-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            let zip = work.appendingPathComponent("update.zip")
            try FileManager.default.moveItem(at: tmp, to: zip)
            let out = work.appendingPathComponent("out")
            try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            guard run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path]) == 0 else {
                status = "Unpacking failed."
                return
            }
            let found = (try? FileManager.default.contentsOfDirectory(atPath: out.path))?
                .first(where: { $0.hasSuffix(".app") })
            guard let appName = found else {
                status = "No app found in the download."
                return
            }
            let newApp = out.appendingPathComponent(appName)
            // The signature proves the zip is Dokko's, not which version: an older signed release could be
            // offered as newer. So the app inside must be the offered version, and newer than this one.
            let inside = Bundle(url: newApp)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            guard let inside, Self.acceptable(inside, offered: version, current: currentVersion) else {
                NSLog("Dokko: update offered as \(version) contains \(inside ?? "no version"); not installed")
                status = "The download holds version \(inside ?? "?"), not \(version). It isn't installed."
                return
            }
            guard FileManager.default.isWritableFile(atPath: appURL.deletingLastPathComponent().path) else {
                status = "No write permission for \(appURL.deletingLastPathComponent().path)."
                return
            }

            // The new app takes the name from the download (Dokko.app), even if the old one was named differently.
            let target = appURL.deletingLastPathComponent().appendingPathComponent(appName)

            // Helper script: waits for this app to quit, replaces it and launches the new one.
            let script = """
            while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.3; done
            rm -rf "\(appURL.path)" "\(target.path)"
            ditto "\(newApp.path)" "\(target.path)"
            xattr -dr com.apple.quarantine "\(target.path)" 2>/dev/null
            open "\(target.path)"
            rm -rf "\(work.path)"
            """
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", script]
            try p.run()
            status = "Relaunching…"
            NSApp.terminate(nil)
        } catch {
            status = "Update failed: \(error.localizedDescription)"
        }
    }

    @discardableResult
    private func run(_ path: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        try? p.run()
        p.waitUntilExit()
        return p.terminationStatus
    }
}

#if DEBUG
@MainActor
enum UpdaterSelfTest {
    static func run() {
        // A signature made like scripts/sign-update.swift does is accepted; other data or keys are not.
        let key = Curve25519.Signing.PrivateKey()
        let pub = key.publicKey.rawRepresentation.base64EncodedString()
        let zip = Data("Dokko.app".utf8)
        let sig = (try? key.signature(for: zip))?.base64EncodedString() ?? ""
        assert(Updater.verify(zip, signature: sig + "\n", publicKey: pub))
        assert(!Updater.verify(Data("other".utf8), signature: sig, publicKey: pub))
        assert(!Updater.verify(zip, signature: sig))   // Dokko's own key didn't make it
        assert(!Updater.verify(zip, signature: "not base64!", publicKey: pub))
        assert(Data(base64Encoded: Updater.publicKey)?.count == 32)
        // Channels: stable skips pre-releases and drafts; beta takes the newest.
        let list = [(draft: true, prerelease: false), (draft: false, prerelease: true), (draft: false, prerelease: false)]
        assert(Updater.pick(list, beta: false) == 2 && Updater.pick(list, beta: true) == 1)
        assert(Updater.pick([(draft: false, prerelease: true)], beta: false) == nil)
        // No downgrade: the app inside must be the offered version and newer than the running one.
        assert(Updater.acceptable("0.61", offered: "0.61", current: "0.60"))
        assert(!Updater.acceptable("0.58", offered: "0.61", current: "0.60"))
        assert(!Updater.acceptable("0.60", offered: "0.60", current: "0.60"))
        // Test versions: older than their release, newer than the one before, in order among themselves.
        assert(Updater.isNewer("0.64", than: "0.64-beta.3") && !Updater.isNewer("0.64-beta.3", than: "0.64"))
        assert(Updater.isNewer("0.64-beta.1", than: "0.63") && Updater.isNewer("0.64-beta.3", than: "0.64-beta.2"))
        assert(Updater.isNewer("0.64.1", than: "0.64-beta.3") && Updater.isNewer("0.65", than: "0.64"))
        assert(!Updater.isNewer("0.64", than: "0.64") && Updater.isNewer("0.17", than: "0.5"))
        assert(Updater.acceptable("0.64", offered: "0.64", current: "0.64-beta.3"))
        assert(Updater.plainNotes("## What's new\n\n- Badges\n**Full Changelog**: x") == "What's new\n- Badges")
        print("updater selftest ok")
    }
}
#endif
