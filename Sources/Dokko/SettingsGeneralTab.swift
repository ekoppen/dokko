import SwiftUI
import AppKit

extension SettingsView {
    // MARK: Tab: General (app)

    @ViewBuilder
    var generalTab: some View {
        Section {
            featureRow("dock.rectangle", "Use Dokko as my dock",
                       "While Dokko's dock is shown, the macOS Dock is hidden.", $store.dockEnabled)
        } header: {
            sectionHeader("Dokko", "dock.rectangle")
        }

        Section {
            featureRow("laptopcomputer", "Compact on the laptop screen and in Screen Sharing",
                       "When the main screen is a laptop's own display, or the virtual screen of a Screen Sharing session (High Performance), Dokko shows no dock. Use the overview hotkey instead; with a herdr agents tile, its status sits in the menu bar.",
                       $laptop.compactOnBuiltIn)
            note(LaptopMode.mainScreenIsScreenSharing
                 ? "This screen is a Screen Sharing screen: compact mode \(laptop.active ? "is on now" : "would apply here")."
                 : LaptopMode.mainScreenIsBuiltIn
                 ? "This screen is a built-in display: compact mode \(laptop.active ? "is on now" : "would apply here")."
                 : "This screen is not a built-in display: the dock stays as it is here.")
            HotKeyField(key: $laptop.overviewHotKey)
            note("The hotkey opens a large overview of your apps and tiles in the middle of the screen, on any Mac. Type to search, Enter opens, Esc closes. Also in the menu bar menu.")
        } header: {
            sectionHeader("Laptop and overview", "laptopcomputer")
        }

        overviewLookSection

        Section {
            featureRow("arrow.down.circle", "Downloads",
                       "Your Downloads folder at the end of the dock. Click to open it in Finder.",
                       $prefs.showDownloads)
            featureRow("list.clipboard", "Clipboard history",
                       "The last 20 texts you copied. Click to copy one again. Kept in memory only; secrets from password managers are skipped.",
                       $prefs.showClipboard)
            featureRow("trash", "Trash", "The Trash at the end of the dock.", $prefs.showTrash)
            note("Right-click Downloads, Clipboard or Trash for more. They are also available as tiles, so you can place and style them apart from the dock.")
            featureRow("clock.arrow.circlepath", "Recent apps",
                       "Apps you recently quit that aren't in the dock.", $prefs.showRecents)
            if prefs.showRecents {
                Stepper("Number of recent apps: \(prefs.recentCount)", value: $prefs.recentCount, in: 1...10)
            }
            note("Drag an app out of the dock to remove it.")
        } header: {
            sectionHeader("In the dock", "dock.arrow.down.rectangle")
        }

        Section {
            Picker("Windows", selection: $store.windowMode) {
                ForEach(WindowMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            switch store.windowMode {
            case .none:
                note("Windows can overlap the dock.")
            case .reserve:
                note("Windows are moved or shrunk so they stay clear of the dock.")
            case .smartHide:
                note("The dock hides when a window covers it. Move the pointer to that screen edge to bring it back.")
            }
            if !WindowAvoider.isTrusted {
                warning("Dokko needs Accessibility access to move other windows. Turn on Dokko in System Settings > Privacy & Security > Accessibility.")
                HStack {
                    Button("Request access") { WindowAvoider.requestTrust() }
                    Button("Open System Settings") { WindowAvoider.openSystemSettings() }
                    Button("Check again") { store.objectWillChange.send() }
                }
            }
        } header: {
            sectionHeader("Other windows", "macwindow")
        }

        Section {
            featureRow("photo", "Follow wallpaper",
                       "Take the dock colors from your wallpaper whenever it changes.", $store.followWallpaper)
            if store.followWallpaper {
                Picker("Apply colors to", selection: $store.followApplyToCurrent) {
                    Text("Selected theme").tag(true)
                    Text("A separate Wallpaper theme").tag(false)
                }
                if store.followApplyToCurrent {
                    note("When the wallpaper changes, its colors are applied to the selected theme; the style stays. Moving (Aerial) wallpapers can't be read.")
                } else {
                    Picker("Style", selection: $store.followStyle) {
                        ForEach(DockStyle.allCases) { Text($0.label).tag($0) }
                    }
                    note("When the wallpaper changes, the \"Wallpaper (auto)\" theme is rebuilt and selected, overwriting your edits. Duplicate it to keep them.")
                }
            }
        } header: {
            sectionHeader("Wallpaper", "photo")
        }

        DesktopsSection()

        Section {
            LabeledContent("Current version", value: updater.currentVersion)
            featureRow("arrow.down.circle", "Check for updates at launch",
                       "Looks for a new version on GitHub when Dokko starts.", $updater.autoCheck)
            HStack {
                Button("Check for updates") { Task { await updater.check() } }
                    .disabled(updater.busy)
                if let v = updater.availableVersion {
                    Button("Install \(v)") { Task { await updater.install() } }
                        .disabled(updater.busy)
                }
                if updater.busy { ProgressView().controlSize(.small) }
            }
            if !updater.status.isEmpty { note(updater.status) }
            DisclosureGroup("Private repository access") {
                SecureField("GitHub token", text: $updateTokenInput)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Button("Save token") { updater.saveToken(updateTokenInput); updateTokenInput = "" }
                        .disabled(updateTokenInput.isEmpty)
                    if updater.tokenSaved {
                        Button("Remove token") { updater.saveToken("") }
                    }
                }
                note(updater.tokenSaved ? "The token is stored in your Keychain."
                     : "Only needed if updates come from a private repository: a fine-grained token with read access (Contents).")
            }
        } header: {
            sectionHeader("Updates", "arrow.down.circle")
        }
    }

    // MARK: Overview look

    private var tintBinding: Binding<Color> {
        Binding(get: { laptop.overviewStyle.background },
                set: { laptop.overviewStyle.tint = RGBA(color: $0) })
    }

    @ViewBuilder
    var overviewLookSection: some View {
        Section {
            slider("Width", $laptop.overviewStyle.width, 400...1600)
            slider("Height", $laptop.overviewStyle.height, 300...1200)
            Stepper("Columns: \(laptop.overviewStyle.columns)", value: $laptop.overviewStyle.columns, in: 2...12)
            slider("Icon size", $laptop.overviewStyle.iconSize, 32...160)
            slider("Text size", $laptop.overviewStyle.textSize, 10...32)
            slider("Corner radius", $laptop.overviewStyle.cornerRadius, 0...60)
            Toggle("Blur the background behind it", isOn: $laptop.overviewStyle.blur)
            HStack {
                ColorPicker("Background color", selection: tintBinding, supportsOpacity: false)
                if laptop.overviewStyle.tint != nil {
                    Button("System color") { laptop.overviewStyle.tint = nil }
                }
            }
            if laptop.overviewStyle.blur {
                slider("Color strength", Binding(get: { laptop.overviewStyle.opacity * 100 },
                                                 set: { laptop.overviewStyle.opacity = $0 / 100 }),
                       0...100, unit: "%")
            }
            HStack {
                Button("Show overview") { Overview.shared.toggle() }
                Button("Reset") { laptop.overviewStyle = OverviewStyle() }
            }
            note("With blur off, the background color is solid. The system color follows light and dark mode.")
        } header: {
            sectionHeader("Overview look", "square.grid.3x3")
        }
    }
}

