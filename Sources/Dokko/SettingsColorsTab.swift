import SwiftUI
import AppKit

extension SettingsView {
    // MARK: Tab: Colors (theme)

    @ViewBuilder
    var colorsTab: some View {
        Section {
            ColorPicker("Background", selection: paletteColor(\.background), supportsOpacity: false)
            ColorPicker("Surface", selection: paletteColor(\.surface), supportsOpacity: false)
            ColorPicker("Text", selection: paletteColor(\.foreground), supportsOpacity: false)
            ColorPicker("Accent", selection: paletteColor(\.accent), supportsOpacity: false)
            ColorPicker("Second accent", selection: paletteColor(\.secondary), supportsOpacity: false)
            Menu("Apply a palette") {
                ForEach(Palettes.all, id: \.name) { np in
                    Button(np.name) { applyPalette(np.palette) }
                }
                Divider()
                Button("Colors from my wallpaper") {
                    if let p = wallpaperPalette() { applyPalette(p) }
                }
            }
            note("Dock colors that match a palette color change with it. The accent is also used for tinted icons, tiles, Home Assistant lights and theme scripts.")
            if !store.status.isEmpty { note(store.status) }
        } header: {
            sectionHeader("Palette", "paintpalette")
        }
    }

    func applyPalette(_ p: Palette) {
        if let i = store.selectedIndex { store.themes[i].applyPalette(p) }
    }

    func paletteColor(_ kp: WritableKeyPath<Palette, String>) -> Binding<Color> {
        Binding(get: { RGBA(hex: store.theme.effectivePalette[keyPath: kp]).color },
                set: { c in
                    if let i = store.selectedIndex { store.themes[i].setPaletteColor(kp, to: RGBA(color: c)) }
                })
    }
}
