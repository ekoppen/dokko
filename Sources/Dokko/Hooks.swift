import Foundation

/// Runs scripts from ~/.config/dokko/hooks when the theme changes.
/// Only executable files (chmod +x) are run, in alphabetical order.
enum HookRunner {
    static var folder: URL {
        ConfigFile.folder.appendingPathComponent("hooks", isDirectory: true)
    }

    /// Creates the folder with a (non-executable) example script.
    static func ensureFolder() {
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let example = folder.appendingPathComponent("00-example.sh")
        if !fm.fileExists(atPath: example.path) {
            let text = """
            #!/bin/bash
            # Example hook. Make it executable with: chmod +x 00-example.sh
            # Runs on every theme change, with these variables:
            #   DOKKO_THEME      theme name
            #   DOKKO_BG         background color   (#rrggbb)
            #   DOKKO_SURFACE    surface color
            #   DOKKO_FG         foreground color
            #   DOKKO_ACCENT     accent color
            #   DOKKO_SECONDARY  secondary accent color
            #   DOKKO_WALLPAPER  path to the wallpaper (only when following the wallpaper)

            echo "$(date): $DOKKO_THEME accent=$DOKKO_ACCENT" >> /tmp/dokko-hook.log
            """
            try? text.write(to: example, atomically: true, encoding: .utf8)
        }
    }

    static func run(theme: DockTheme, wallpaper: URL? = nil, force: Bool = false) {
        HAStore.shared.applyTheme(theme)
        guard force || ThemeStore.shared.hooksEnabled else { return }

        let p = theme.effectivePalette
        var env = ProcessInfo.processInfo.environment
        let vars = ["THEME": theme.name, "BG": p.background, "SURFACE": p.surface, "FG": p.foreground,
                    "ACCENT": p.accent, "SECONDARY": p.secondary, "WALLPAPER": wallpaper?.path ?? ""]
        for (k, v) in vars {
            env["DOKKO_\(k)"] = v
            env["DOCKSTUDIO_\(k)"] = v   // old name, for existing scripts
        }

        let dir = folder
        DispatchQueue.global(qos: .utility).async {
            let fm = FileManager.default
            guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            else { return }
            for f in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
            where fm.isExecutableFile(atPath: f.path) {
                let proc = Process()
                proc.executableURL = f
                proc.environment = env
                proc.currentDirectoryURL = dir
                proc.standardOutput = FileHandle.nullDevice
                proc.standardError = FileHandle.nullDevice
                do { try proc.run() } catch { continue }
                DispatchQueue.global().asyncAfter(deadline: .now() + 15) {
                    if proc.isRunning { proc.terminate() }
                }
                proc.waitUntilExit()
            }
        }
    }
}

extension DockTheme {
    /// This theme's palette; derived from the theme colors if none is stored.
    var effectivePalette: Palette {
        if let p = palette { return p }
        return Palette(background: colorA.hex,
                       surface: (useGradient ? colorB : colorA).hex,
                       foreground: "#ffffff",
                       accent: indicatorColor.hex,
                       secondary: glowColor.hex)
    }
}
