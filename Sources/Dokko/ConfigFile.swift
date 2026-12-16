import AppKit

/// Mirrors Dokko's settings to ~/.config/dokko/settings.json, so they can be backed up,
/// kept in a dotfiles repo or synced between Macs.
///
/// The app keeps using UserDefaults; this file follows every change. At launch the file wins
/// (it is read before anything else loads its settings). When another program changes the file
/// while Dokko runs, Dokko asks whether to load it (and restarts) or keep its own settings.
/// Tokens stay in the Keychain and are never written here. Values Dokko changes by itself
/// (selected theme, recent apps) stay local, so two synced Macs don't keep prompting each other.
enum ConfigFile {
    /// ~/.config/dokko, unless another folder was chosen: settings file, themes and hooks.
    static let defaultFolder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/dokko", isDirectory: true)
    /// UserDefaults key of a chosen folder (per Mac, not in the file itself).
    static let folderKey = "dokko.configFolder"
    /// Read once at launch; changing it restarts Dokko.
    static let folder = UserDefaults.standard.string(forKey: folderKey)
        .map { URL(fileURLWithPath: $0, isDirectory: true) } ?? defaultFolder
    static let url = folder.appendingPathComponent("settings.json")
    /// Prefix of Dokko's UserDefaults keys; the file leaves it out.
    private static let prefix = "dokko."
    private static let oldPrefix = "dockstudio."   // before v0.37
    private static let oldDomain = "nl.doorkoppen.dockstudio"   // bundle id before v0.37

    /// Takes over the settings of versions before v0.37 (other bundle id, keys starting with "dockstudio.").
    static func migrateDefaults() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: "dokko.migrated") else { return }
        var old = d.dictionaryRepresentation()   // `swift run` builds used this domain with the old names
        if let o = UserDefaults(suiteName: oldDomain)?.dictionaryRepresentation() {
            old.merge(o) { _, fromOldApp in fromOldApp }
        }
        for (k, v) in old where k.hasPrefix(oldPrefix) {
            let nk = prefix + k.dropFirst(oldPrefix.count)
            if d.object(forKey: nk) == nil { d.set(v, forKey: nk) }
        }
        d.set(true, forKey: "dokko.migrated")
    }

    /// Moves the folder of older versions (~/.config/dockstudio) to ~/.config/dokko.
    static func migrateFolder() {
        let fm = FileManager.default
        let old = defaultFolder.deletingLastPathComponent().appendingPathComponent("dockstudio", isDirectory: true)
        guard folder == defaultFolder, fm.fileExists(atPath: old.path), !fm.fileExists(atPath: folder.path) else { return }
        do { try fm.moveItem(at: old, to: folder) } catch { NSLog("Dokko: couldn't move \(old.path): \(error)") }
    }

    /// Stored as JSON-encoded Data in UserDefaults; written as readable JSON in the file.
    private static let dataKeys: Set<String> = [
        "dokko.themes", "dokko.dockprefs", "dokko.ha", "dokko.spaces", "dokko.tiles",
        "dokko.laptop",
    ]
    /// Per-Mac state that should not travel with the settings.
    private static let localKeys: Set<String> = [
        "dokko.onboarded", "dokko.didModifyDock", "dokko.prevAutohide", "dokko.settingsFloating",
        "dokko.selected", "dokko.migrated", folderKey,
    ]
    /// Local fields inside a data key.
    private static let localFields: [String: [String]] = ["dokko.dockprefs": ["recent"]]
    private static var asking = false

    private static var lastText: String?
    private static var pending: DispatchWorkItem?
    private static var timer: Timer?

    // MARK: File -> UserDefaults

    /// Call before any store reads UserDefaults.
    static func load() {
        migrateFolder()
        migrateDefaults()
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
        for (name, value) in obj {
            // Files from v0.36 still have the old prefix.
            let bare = name.hasPrefix(oldPrefix) ? String(name.dropFirst(oldPrefix.count)) : name
            let key = bare.hasPrefix(prefix) ? bare : prefix + bare
            guard !localKeys.contains(key) else { continue }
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
        where key.hasPrefix(prefix) && !localKeys.contains(key) {
            let name = String(key.dropFirst(prefix.count))
            if dataKeys.contains(key) {
                if let data = value as? Data,
                   var json = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
                    if let fields = localFields[key], var dict = json as? [String: Any] {
                        for f in fields { dict[f] = nil }
                        json = dict
                    }
                    out[name] = json
                }
            } else if JSONSerialization.isValidJSONObject([value]) {
                out[name] = value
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

    /// Uses another folder (nil: back to ~/.config/dokko) and restarts.
    /// A folder that already holds a settings file is loaded at launch (the file wins);
    /// otherwise this Mac's settings, themes and hooks are copied there first.
    static func moveFolder(to new: URL?) {
        let target = new ?? defaultFolder
        guard target.standardizedFileURL != folder.standardizedFileURL else { return }
        let fm = FileManager.default
        if !fm.fileExists(atPath: target.appendingPathComponent("settings.json").path) {
            try? fm.createDirectory(at: target, withIntermediateDirectories: true)
            for name in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] {
                let src = folder.appendingPathComponent(name), dest = target.appendingPathComponent(name)
                // Skip what exists there, and the new folder itself when it lies inside the old one.
                guard !fm.fileExists(atPath: dest.path), !(target.path + "/").hasPrefix(src.path + "/") else { continue }
                do { try fm.copyItem(at: src, to: dest) }
                catch { NSLog("Dokko: couldn't copy \(name) to \(target.path): \(error)") }
            }
        }
        if let new { UserDefaults.standard.set(new.path, forKey: folderKey) }
        else { UserDefaults.standard.removeObject(forKey: folderKey) }
        UserDefaults.standard.synchronize()
        NSLog("Dokko: settings folder is now \(target.path)")
        restart()
    }

    private static func restart() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; open \"$0\"", Bundle.main.bundlePath]
        try? task.run()
        NSApp.terminate(nil)
    }
}
