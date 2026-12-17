import SwiftUI
import AppKit

extension SettingsView {
    // MARK: Tab: General (app)

    @ViewBuilder
    var generalTab: some View {
        Section {
            featureRow("dock.rectangle", "Use Dokko as my dock",
                       "While Dokko's dock is shown, the macOS Dock is hidden.", $store.dockEnabled)
            featureRow("lightbulb", "Show tips",
                       "Key help in the overview and the extra explanations under settings.", $showHints)
            featureRow("app.badge", "Notification badges",
                       WindowAvoider.isTrusted
                       ? "Badges (like unread mail) on icons in the dock and the overview."
                       : "Badges (like unread mail) are read from the macOS Dock: this needs Accessibility access, see Other windows below.",
                       $showBadges)
        } header: {
            sectionHeader("Dokko", "dock.rectangle")
        }

        Section {
            featureRow("laptopcomputer", "Compact on the laptop screen and in Screen Sharing",
                       "When the main screen is a laptop's own display, or the virtual screen of a Screen Sharing session (High Performance), Dokko hides its dock. Use the overview hotkey, or bring the dock in with the options below; with a herdr agents tile, its status sits in the menu bar.",
                       $laptop.compactOnBuiltIn)
            if laptop.compactOnBuiltIn {
                featureRow("cursorarrow.and.square.on.square.dashed", "Show the dock at the screen edge",
                           "In compact mode, push the pointer against the bottom of the screen to bring the dock in. It hides again when the pointer moves away.",
                           $laptop.revealAtEdge)
                HotKeyField(key: $laptop.dockHotKey)
                note("In compact mode this hotkey shows the dock, and hides it again.")
            }
            note(LaptopMode.mainScreenIsScreenSharing
                 ? "This screen is a Screen Sharing screen: compact mode \(laptop.active ? "is on now" : "would apply here")."
                 : LaptopMode.mainScreenIsBuiltIn
                 ? "This screen is a built-in display: compact mode \(laptop.active ? "is on now" : "would apply here")."
                 : "This screen is not a built-in display: the dock stays as it is here.")
            note("Set the overview and its hotkey on the Overview page.")
        } header: {
            sectionHeader("Laptop", "laptopcomputer")
        }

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
            HStack {
                Text((ConfigFile.folder.path as NSString).abbreviatingWithTildeInPath)
                    .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                Spacer()
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([ConfigFile.url]) }
                Button("Change…") { chooseConfigFolder() }
                if ConfigFile.folder != ConfigFile.defaultFolder {
                    Button("Use ~/.config/dokko") { ConfigFile.moveFolder(to: nil) }
                }
            }
            note("Dokko keeps a copy of its settings in settings.json here, next to the themes and hooks folders. Put it in a synced folder or a dotfiles repo to share settings between Macs. Changing the folder restarts Dokko: a folder that already has a settings file is loaded, otherwise your settings are copied there. Tokens stay in the Keychain.")
        } header: {
            sectionHeader("Settings file", "doc.text")
        }

        Section {
            LabeledContent("Current version", value: updater.currentVersion)
            featureRow("arrow.down.circle", "Check for updates at launch",
                       "Looks for a new version on GitHub when Dokko starts.", $updater.autoCheck)
            featureRow("testtube.2", "Test versions",
                       "Also offer pre-releases with the newest features. They are tested less; stable versions are recommended.",
                       $updater.beta)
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
            if let notes = updater.notes, !notes.isEmpty, let v = updater.availableVersion {
                VStack(alignment: .leading, spacing: 4) {
                    Text("What's new in \(v)").font(.headline)
                    Text(notes).font(.callout).textSelection(.enabled)
                }
            }
            note("Updates are only installed when their signature matches Dokko's, so a damaged or false download is refused.")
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

    private func chooseConfigFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.prompt = "Use this folder"
        p.directoryURL = ConfigFile.folder.deletingLastPathComponent()
        guard p.runModal() == .OK, let url = p.url else { return }
        ConfigFile.moveFolder(to: url)
    }
}
