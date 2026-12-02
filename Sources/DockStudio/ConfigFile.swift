import AppKit

/// Mirrors Dokko's settings to ~/.config/dockstudio/settings.json, so they can be backed up,
/// kept in a dotfiles repo or synced between Macs.
///
/// The app keeps using UserDefaults; this file follows every change. At launch the file wins
/// (it is read before anything else loads its settings). When another program changes the file
/// while Dokko runs, Dokko asks whether to load it (and restarts) or keep its own settings.
/// Tokens stay in the Keychain and are never written here. Values Dokko changes by itself
/// (selected theme, recent apps) stay local, so two synced Macs don't keep prompting each other.
enum ConfigFile {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/dockstudio/settings.json")

    /// Stored as JSON-encoded Data in UserDefaults; written as readable JSON in the file.
    private static let dataKeys: Set<String> = [
        "dockstudio.themes", "dockstudio.dockprefs", "dockstudio.ha", "dockstudio.spaces", "dockstudio.tiles",
    ]
    /// Per-Mac state that should not travel with the settings.
    private static let localKeys: Set<String> = [
        "dockstudio.onboarded", "dockstudio.didModifyDock", "dockstudio.prevAutohide", "dockstudio.settingsFloating",
        "dockstudio.selected",
    ]
    /// Local fields inside a data key.
    private static let localFields: [String: [String]] = ["dockstudio.dockprefs": ["recent"]]
    private static var asking = false

    private static var lastText: String?
    private static var pending: DispatchWorkItem?
    private static var timer: Timer?

    // MARK: File -> UserDefaults

    /// Call before any store reads UserDefaults.
    static func load() {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        guard apply(text) else {
            NSLog("Dokko: \(url.path) is not valid JSON; keeping the current settings")
            return
        }
        lastText = text
    }

    /// Copies the file's values into UserDefaults. False if the text is not a JSON object.
    @discardableResult
    static func apply(_ text: String) -> Bool {
        guard let obj = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else { return false }
        let d = UserDefaults.standard
        for (key, value) in obj where key.hasPrefix("dockstudio.") && !localKeys.contains(key) {
            if dataKeys.contains(key) {
                var value = value
                // Keep this Mac's local fields.
                if let fields = localFields[key], var dict = value as? [String: Any],
                   let old = d.data(forKey: key).flatMap({ try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any] {
                    for f in fields { dict[f] = old[f] }
                    value = dict
                }
                if let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]) {
                    d.set(data, forKey: key)
                }
            } else if !(value is NSNull) {
                d.set(value, forKey: key)
            }
        }
        return true
    }

    // MARK: UserDefaults -> file

    /// The settings as pretty, sorted JSON (nil if nothing can be written).
    static func render() -> String? {
        var out: [String: Any] = [:]
        for (key, value) in UserDefaults.standard.dictionaryRepresentation()
        where key.hasPrefix("dockstudio.") && !localKeys.contains(key) {
            if dataKeys.contains(key) {
                if let data = value as? Data,
                   var json = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
                    if let fields = localFields[key], var dict = json as? [String: Any] {
                        for f in fields { dict[f] = nil }
                        json = dict
                    }
                    out[key] = json
                }
            } else if JSONSerialization.isValidJSONObject([value]) {
                out[key] = value
            }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: out,
                                                     options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    private static func save() {
        guard !asking, let text = render(), text != lastText else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
            lastText = text
        } catch {
            NSLog("Dokko: couldn't write \(url.path): \(error)")
        }
    }

    // MARK: Watching

    static func start() {
        save()   // creates the file the first time
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                               object: nil, queue: .main) { _ in
            pending?.cancel()
            let work = DispatchWorkItem { save() }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
        }
        // ponytail: polls every 2 s; a file-system watcher if this ever matters.
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in checkFile() }
    }

    /// Someone else changed the file (sync, git pull, editor): ask whether to load it.
    /// Loading restarts Dokko, because the settings are only read at launch.
    private static func checkFile() {
        guard !asking, let text = try? String(contentsOf: url, encoding: .utf8), text != lastText,
              (try? JSONSerialization.jsonObject(with: Data(text.utf8))) is [String: Any]
        else { return }   // unchanged, or half-written/broken: wait for the next change
        asking = true
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Dokko's settings file was changed"
        alert.informativeText = "\(url.path) was changed by another program, for example a sync or a restore. Load these settings? Dokko restarts to apply them."
        alert.addButton(withTitle: "Load and restart")
        alert.addButton(withTitle: "Keep my settings")
        let load = alert.runModal() == .alertFirstButtonReturn
        asking = false
        if load {
            apply(text)
            lastText = text
            UserDefaults.standard.synchronize()
            restart()
        } else {
            lastText = nil
            save()   // write this Mac's settings back over the file
        }
    }

    private static func restart() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; open \"$0\"", Bundle.main.bundlePath]
        try? task.run()
        NSApp.terminate(nil)
    }
}
