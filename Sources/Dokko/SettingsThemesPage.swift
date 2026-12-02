import SwiftUI
import AppKit

extension SettingsView {
    // MARK: Page: Themes (all theme management lives here)

    @ViewBuilder
    var themesTab: some View {
        Section {
            ForEach(store.themes) { t in
                Button { store.selectedID = t.id } label: {
                    HStack {
                        ThemeRow(theme: t)
                        Spacer()
                        if t.id == store.selectedID {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } header: {
            sectionHeader("Your themes", "rectangle.stack")
        } footer: {
            note("Click a theme to use it. The pages under Appearance change the selected theme.")
        }

        Section {
            TextField("Name", text: store.binding(\.name))
            HStack {
                Button("Duplicate") { store.duplicateSelected() }
                Button("Delete…", role: .destructive) { pendingDelete = .theme }
                    .disabled(store.themes.count <= 1)
            }
        } header: {
            sectionHeader("Selected theme", "checkmark.circle")
        }

        Section {
            Menu("New from a palette") {
                ForEach(Palettes.all, id: \.name) { np in
                    Menu(np.name) { styleButtons { store.createFromPalette(np, style: $0) } }
                }
            }
            Menu("New from my wallpaper") {
                styleButtons { style in
                    if let p = wallpaperPalette() {
                        store.createFromPalette(NamedPalette(name: "Wallpaper", palette: p), style: style)
                    }
                }
            }
        } header: {
            sectionHeader("New theme", "plus.circle")
        }

        Section {
            HStack {
                Button("Import…") { store.importTheme() }
                Button("Export \"\(store.theme.name)\"…") { store.exportSelected() }
            }
            HStack {
                Button("Open themes folder") { store.openThemesFolder() }
                Button("Reload from folder") { store.loadFromFolder() }
                Button("Save all to folder") { store.saveAllToFolder() }
            }
            Button("Restore default themes…", role: .destructive) { pendingDelete = .restoreThemes }
            if !store.status.isEmpty { note(store.status) }
        } header: {
            sectionHeader("Files", "folder")
        }
    }

    @ViewBuilder
    func styleButtons(_ action: @escaping (DockStyle) -> Void) -> some View {
        ForEach(DockStyle.allCases) { s in Button(s.label) { action(s) } }
    }

    /// Reads the palette of the current wallpaper; shows a message in the status line if that fails.
    func wallpaperPalette() -> Palette? {
        if let url = WallpaperPalette.currentWallpaperURL(), let p = WallpaperPalette.extract(from: url) {
            return p
        }
        store.status = "Couldn't read your wallpaper. Moving (Aerial) wallpapers aren't supported."
        return nil
    }
}

/// Row in the theme list: small preview of the theme with name and style.
struct ThemeRow: View {
    let theme: DockTheme

    var body: some View {
        HStack(spacing: 10) {
            preview
                .frame(width: 46, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(theme.name).lineLimit(1)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }

    var subtitle: String {
        if !theme.showBackground { return "Icons only" }
        let fill = theme.useBlur ? "glass" : (theme.useGradient ? "gradient" : "solid")
        return "\(theme.shape.label.lowercased()) · \(fill)"
    }

    var preview: some View {
        let shape = theme.makeShape()
        return ZStack {
            RoundedRectangle(cornerRadius: 5).fill(Color.gray.opacity(0.28))
            if theme.showBackground {
                shape
                    .fill(LinearGradient(
                        colors: [theme.colorA.color, (theme.useGradient ? theme.colorB : theme.colorA).color],
                        startPoint: .top, endPoint: .bottom))
                    .overlay(shape.stroke(theme.borderColor.color, lineWidth: 1))
                    .padding(2)
            }
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .fill(i == 1 && theme.glowEnabled ? theme.glowColor.color : theme.indicatorColor.color)
                        .frame(width: 6, height: 6)
                }
            }
        }
    }
}
