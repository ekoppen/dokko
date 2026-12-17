import Foundation

/// Hides the real Dock (autohide with a huge delay) and restores it.
enum SystemDock {
    private static let modifiedKey = "dokko.didModifyDock"
    private static let prevAutohideKey = "dokko.prevAutohide"

    static func hide() {
        let d = UserDefaults.standard
        if !d.bool(forKey: modifiedKey) {
            let prev = CFPreferencesCopyAppValue("autohide" as CFString,
                                                 "com.apple.dock" as CFString) as? Bool ?? false
            d.set(prev, forKey: prevAutohideKey)
            d.set(true, forKey: modifiedKey)
        }
        defaults(["write", "com.apple.dock", "autohide", "-bool", "true"])
        defaults(["write", "com.apple.dock", "autohide-delay", "-float", "1000"])
        defaults(["write", "com.apple.dock", "autohide-time-modifier", "-float", "0"])
        restartDock()
    }

    static func restore() {
        let d = UserDefaults.standard
        guard d.bool(forKey: modifiedKey) else { return }
        defaults(["delete", "com.apple.dock", "autohide-delay"])
        defaults(["delete", "com.apple.dock", "autohide-time-modifier"])
        if d.bool(forKey: prevAutohideKey) {
            defaults(["write", "com.apple.dock", "autohide", "-bool", "true"])
        } else {
            defaults(["delete", "com.apple.dock", "autohide"])
        }
        d.set(false, forKey: modifiedKey)
        restartDock()
    }

    /// Puts the real Dock back if Dokko stops without doing so (crash, force quit, deleted while running):
    /// a small shell script waits for this process to end, and restores the Dock unless Dokko did,
    /// or another Dokko (an update, a restart) is already running.
    static func startWatchdog() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", watchdogScript, "watchdog", String(ProcessInfo.processInfo.processIdentifier),
                       Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName,
                       "com.apple.dock", ProcessInfo.processInfo.processName]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { NSLog("Dokko: couldn't start the Dock watchdog: \(error)") }
    }

    /// $1 pid to wait for, $2 Dokko's defaults domain, $3 the Dock's domain, $4 Dokko's process name.
    static let watchdogScript = """
    while kill -0 "$1" 2>/dev/null; do sleep 2; done
    [ "$(defaults read "$2" dokko.didModifyDock 2>/dev/null)" = "1" ] || exit 0
    pgrep -x "$4" >/dev/null && exit 0
    defaults delete "$3" autohide-delay 2>/dev/null
    defaults delete "$3" autohide-time-modifier 2>/dev/null
    if [ "$(defaults read "$2" dokko.prevAutohide 2>/dev/null)" = "1" ]; then
      defaults write "$3" autohide -bool true
    else
      defaults delete "$3" autohide 2>/dev/null
    fi
    defaults write "$2" dokko.didModifyDock -bool false
    [ "$3" = "com.apple.dock" ] && killall Dock
    logger "Dokko stopped without restoring the Dock; the watchdog restored it"
    exit 0
    """

    private static func defaults(_ args: [String]) {
        run("/usr/bin/defaults", args)
    }

    private static func restartDock() {
        run("/usr/bin/killall", ["Dock"])
    }

    private static func run(_ path: String, _ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
    }
}

#if DEBUG
/// Runs the watchdog on test domains (not the real Dock): a "crashed" Dokko must get its Dock settings restored.
enum DockWatchdogSelfTest {
    static func run() {
        let app = "nl.doorkoppen.dokko.selftest", dock = "nl.doorkoppen.dokko.selftest.dock"
        func sh(_ args: [String]) -> String {
            let p = Process(), out = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
            p.arguments = args
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            try? p.run(); p.waitUntilExit()
            return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        _ = sh(["write", app, "dokko.didModifyDock", "-bool", "true"])
        _ = sh(["write", app, "dokko.prevAutohide", "-bool", "false"])
        _ = sh(["write", dock, "autohide", "-bool", "true"])
        _ = sh(["write", dock, "autohide-delay", "-float", "1000"])
        func watchdog(running name: String) {
            let w = Process()
            w.executableURL = URL(fileURLWithPath: "/bin/sh")
            // pid 999999 is not running: the "app" is already gone.
            w.arguments = ["-c", SystemDock.watchdogScript, "watchdog", "999999", app, dock, name]
            try? w.run(); w.waitUntilExit()
        }
        // Another Dokko runs (this self-test is one): it owns the Dock now, so nothing is touched.
        watchdog(running: ProcessInfo.processInfo.processName)
        assert(sh(["read", dock, "autohide-delay"]) == "1000", "restored while another Dokko runs")
        // No Dokko left: restore.
        watchdog(running: "dokko-selftest-none")
        assert(sh(["read", dock, "autohide-delay"]).isEmpty, "delay not removed")
        assert(sh(["read", dock, "autohide"]).isEmpty, "autohide not restored")
        assert(sh(["read", app, "dokko.didModifyDock"]) == "0", "flag not cleared")
        _ = sh(["delete", app]); _ = sh(["delete", dock])
        print("dock watchdog selftest ok")
    }
}
#endif
