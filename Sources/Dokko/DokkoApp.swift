import SwiftUI
import AppKit

/// Icon for Dokko in Cmd-Tab (drawn, no file needed).
enum AppIcon {
    static func make() -> NSImage {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        let size = NSSize(width: 512, height: 512)
        let img = NSImage(size: size)
        img.lockFocus()

        let bg = NSBezierPath(roundedRect: NSRect(x: 40, y: 40, width: 432, height: 432),
                              xRadius: 96, yRadius: 96)
        NSGradient(colors: [NSColor(srgbRed: 0.33, green: 0.25, blue: 0.88, alpha: 1),
                            NSColor(srgbRed: 0.92, green: 0.30, blue: 0.62, alpha: 1)])?
            .draw(in: bg, angle: -60)

        let bar = NSBezierPath(roundedRect: NSRect(x: 92, y: 118, width: 328, height: 104),
                               xRadius: 44, yRadius: 44)
        NSColor.white.withAlphaComponent(0.88).setFill()
        bar.fill()

        for i in 0..<4 {
            let tile = NSBezierPath(
                roundedRect: NSRect(x: 118 + CGFloat(i) * 76, y: 140, width: 60, height: 60),
                xRadius: 16, yRadius: 16)
            NSColor(srgbRed: 0.30, green: 0.20, blue: 0.70, alpha: 0.92).setFill()
            tile.fill()
        }

        img.unlockFocus()
        return img
    }
}

/// Helpers for the settings window.
enum SettingsWindow {
    static func isSettings(_ w: NSWindow) -> Bool {
        // Every other Dokko window is a panel (the welcome window counts as settings too).
        !(w is NSPanel) && w.styleMask.contains(.titled)
    }

    /// Applies "pin" and app-switch behavior to the settings window.
    static func apply() {
        let floating = UserDefaults.standard.bool(forKey: "dokko.settingsFloating")
        for w in NSApp.windows where isSettings(w) {
            w.hidesOnDeactivate = false
            w.level = floating ? .floating : .normal
            w.collectionBehavior = floating ? [.canJoinAllSpaces, .fullScreenAuxiliary] : []
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if let p = ProcessInfo.processInfo.environment["DOKKO_SNAPSHOT"] { OverviewSettingsSnapshot.run(to: p); exit(0) }
        if ProcessInfo.processInfo.environment["DOKKO_SELFTEST"] != nil { HerdrSelfTest.run(); StacksSelfTest.run(); TileGroupsSelfTest.run(); OverviewSelfTest.run(); DockOrderSelfTest.run(); BadgesSelfTest.run(); WidgetGridSelfTest.run(); WebTabSelfTest.run(); DockWatchdogSelfTest.run(); UpdaterSelfTest.run(); SpotifySelfTest.run(); exit(0) }
        #endif
        SystemDock.startWatchdog()   // before the Dock is hidden, so a crash never leaves it hidden
        ClipboardHistory.shared.sync()
        NSApp.setActivationPolicy(.accessory)   // no icon of its own in the Dock
        NSApp.applicationIconImage = AppIcon.make()

        // While the settings window is open, Dokko acts as a regular app
        // (Cmd-Tab, activation), so the window does not get lost when switching apps.
        let nc = NotificationCenter.default
        nc.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { n in
            guard let w = n.object as? NSWindow, SettingsWindow.isSettings(w) else { return }
            if NSApp.activationPolicy() != .regular {
                NSApp.setActivationPolicy(.regular)
                // Activate only after switching policy, otherwise the window won't get keyboard focus.
                DispatchQueue.main.async {
                    NSApp.applicationIconImage = AppIcon.make()
                    NSApp.activate(ignoringOtherApps: true)
                    w.makeKeyAndOrderFront(nil)
                }
            }
            SettingsWindow.apply()
        }
        nc.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { n in
            guard let w = n.object as? NSWindow, SettingsWindow.isSettings(w) else { return }
            DispatchQueue.main.async {
                let stillOpen = NSApp.windows.contains { SettingsWindow.isSettings($0) && $0.isVisible && $0 != w }
                if !stillOpen { NSApp.setActivationPolicy(.accessory) }
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        DockWindowController.shared.start()
        LaptopMode.shared.start()
        WindowAvoider.shared.start()
        WallpaperWatcher.shared.start()
        HAStore.shared.start()
        Updater.shared.checkOnLaunch()
        TileStore.shared.start()
        ConfigFile.start()
        Onboarding.showIfNeeded()
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Always restore the real Dock on quit.
        SystemDock.restore()
    }
}

@main
struct DokkoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @ObservedObject private var store: ThemeStore

    init() {
        ConfigFile.load()   // before any store reads its settings
        _store = ObservedObject(wrappedValue: ThemeStore.shared)
    }

    var body: some Scene {
        MenuBarExtra("Dokko", systemImage: "dock.rectangle") {
            MenuContent(store: store)
        }

        Window("Dokko", id: "settings") {
            SettingsView(store: store)
        }
    }
}

struct MenuContent: View {
    @ObservedObject var store: ThemeStore
    @ObservedObject var updater = Updater.shared
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Toggle("Use Dokko as my dock", isOn: $store.dockEnabled)
        Button("Show overview") { Overview.shared.toggle() }
        Button("Settings…") {
            openWindow(id: "settings")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("Welcome tour…") { Onboarding.show() }
        Button(updater.availableVersion.map { "Install update \($0)…" } ?? "Check for updates…") {
            Task {
                if updater.availableVersion != nil { await updater.install() }
                else { await updater.check() }
            }
        }
        Divider()
        Button("Restore real Dock") {
            DockWindowController.shared.restoreNow()
        }
        Button("Quit Dokko") {
            NSApp.terminate(nil)
        }
    }
}
