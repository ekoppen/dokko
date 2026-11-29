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

/// The picture of a dock item: custom symbol or (custom) image, optionally tinted with the theme accent.
struct DockIconImage: View {
    let item: DockItem
    let theme: DockTheme
    let size: CGFloat

    var body: some View {
        let accent = theme.effectivePalette.ac.color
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
