import SwiftUI
import AppKit

// MARK: Custom icons per app and theme tinting

extension DockPrefs {
    /// Sets a custom icon for an app: an image file path, an SF Symbol name or "mdi:name". nil resets it.
    func setIcon(_ spec: String?, for path: String) {
        customIcons[path] = spec
    }
}

enum IconChooser {
    static func chooseImage(for path: String) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = "Choose an image for this app"
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            DockPrefs.shared.setIcon(url.path, for: path)
        }
    }

    private static var panel: KeyPanel?

    static func chooseSymbol(for path: String) {
        panel?.close()
        let p = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 420),
                         styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        p.title = "Choose a symbol"
        p.level = .floating
        p.isReleasedWhenClosed = false
        let current = DockPrefs.shared.customIcons[path] ?? ""
        p.contentView = NSHostingView(rootView: IconPickerView(current: current) { [weak p] name in
            DockPrefs.shared.setIcon(name, for: path)
            p?.close()
        })
        p.center()
        panel = p
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
    }
}

extension DockTheme {
    /// Color for tinting icons and (optionally) tiles: the accent of the theme palette.
    var tintColor: Color { effectivePalette.ac.color }

    /// Puts a whole palette on this theme, keeping its style: every theme color that matches
    /// a color of the current palette gets the matching new color (alpha is kept).
    mutating func applyPalette(_ new: Palette) {
        let old = effectivePalette
        let map: [(String, String)] = [(old.accent, new.accent), (old.secondary, new.secondary),
                                       (old.background, new.background), (old.surface, new.surface),
                                       (old.foreground, new.foreground)]
        let fields: [WritableKeyPath<DockTheme, RGBA>] =
            [\.colorA, \.colorB, \.borderColor, \.indicatorColor, \.iconBackgroundColor, \.glowColor]
        for f in fields {
            let c = self[keyPath: f]
            if let hit = map.first(where: { $0.0 == c.hex }) {
                self[keyPath: f] = RGBA(hex: hit.1).withAlpha(c.a)
            }
        }
        palette = new
    }

    /// Changes one palette color and every theme color that used the old value (alpha is kept),
    /// so the dock follows the palette whatever style the theme was made with.
    mutating func setPaletteColor(_ kp: WritableKeyPath<Palette, String>, to new: RGBA) {
        var p = effectivePalette
        let old = p[keyPath: kp]
        p[keyPath: kp] = new.hex
        palette = p
        let fields: [WritableKeyPath<DockTheme, RGBA>] =
            [\.colorA, \.colorB, \.borderColor, \.indicatorColor, \.iconBackgroundColor, \.glowColor]
        for f in fields where self[keyPath: f].hex == old {
            self[keyPath: f] = new.withAlpha(self[keyPath: f].a)
        }
    }
}

/// The picture of a dock item: custom symbol or (custom) image, optionally tinted with the theme accent.
struct DockIconImage: View {
    let item: DockItem
    let theme: DockTheme
    let size: CGFloat

    var body: some View {
        let accent = theme.tintColor
        if let symbol = item.customSymbol {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                    .fill(theme.effectivePalette.sf.color)
                TileGlyph(name: symbol, size: size * 0.5, color: accent)
            }
        } else {
            let image = Image(nsImage: item.icon).resizable().interpolation(.high)
            ZStack {
                image
                if theme.iconTint > 0, item.haEntity == nil {
                    // ponytail: grayscale × accent; a per-pixel recolor (Core Image) looks better if this is too flat
                    image.saturation(0).colorMultiply(accent).opacity(theme.iconTint)
                }
            }
        }
    }
}

extension DockItem {
    /// The icon as a flat image, with a custom symbol drawn in (for the composite group icon).
    var renderedIcon: NSImage {
        guard customSymbol != nil else { return icon }
        return MainActor.assumeIsolated {
            let r = ImageRenderer(content: DockIconImage(item: self, theme: ThemeStore.shared.theme, size: 128))
            r.scale = 2
            return r.nsImage ?? icon
        }
    }
}
