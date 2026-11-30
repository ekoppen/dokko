import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension SettingsView {
    // MARK: Tab: Dock

    @ViewBuilder
    var dockTab: some View {
        Section {
            Picker("Screen edge", selection: store.binding(\.edge)) {
                ForEach(DockEdge.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            let vertical = store.theme.edge.isVertical
            slider(vertical ? "Distance to screen edge" : "Vertical (distance to bottom edge)",
                   store.binding(\.bottomMargin), -150...300)
            slider(vertical ? "Along the edge (0 = center, + = down)" : "Horizontal (0 = center)",
                   store.binding(\.offsetX), -1000...1000)
            note("A negative distance lets the dock sink partly past the screen edge. You can also type an exact value in the boxes, even outside the slider range.")
            if vertical {
                note("Width, padding and background settings work along the dock, as if it were lying at the bottom. Tiles next to the dock are not shown on a vertical dock; tiles at the screen edge are.")
            }
        } header: {
            sectionHeader("Position", "arrow.up.and.down.and.arrow.left.and.right")
        }

        Section {
            Toggle("Fixed width", isOn: Binding(
                get: { store.theme.fixedWidth > 0 },
                set: { on in store.binding(\.fixedWidth).wrappedValue = on ? 700 : 0 }
            ))
            if store.theme.fixedWidth > 0 {
                slider("Width", store.binding(\.fixedWidth), 200...3000)
                note("If everything doesn't fit, scroll the dock horizontally with two fingers or the mouse wheel.")
            }
        } header: {
            sectionHeader("Width", "arrow.left.and.right")
        }

        Section {
            Toggle("Show dock background", isOn: store.binding(\.showBackground))
            note("Off = icons only, without bar, border and shadow.")
            if store.theme.showBackground {
                DisclosureGroup("Size, position and shape of the background") {
                    slider("Extra width", store.binding(\.bgExtraWidth), -400...800)
                    slider("Extra height", store.binding(\.bgExtraHeight), -60...300)
                    slider("Move left/right", store.binding(\.bgOffsetX), -600...600)
                    slider("Move up/down", store.binding(\.bgOffsetY), -100...300)
                    note("Only the background changes; the icons stay where they are. Extra height grows upward. Tilt makes the top narrower, like a shelf.")
                    slider("Skew (°)", store.binding(\.bgSkew), -45...45)
                    slider("Tilt back (°)", store.binding(\.bgTilt), 0...75)
                    slider("Rotation (°)", store.binding(\.bgRotation), -15...15, decimals: 1)
                    Button("Reset") {
                        for kp in [\DockTheme.bgExtraWidth, \.bgExtraHeight, \.bgOffsetX, \.bgOffsetY,
                                   \.bgSkew, \.bgTilt, \.bgRotation] {
                            store.binding(kp).wrappedValue = 0
                        }
                    }
                }
            }
        } header: {
            sectionHeader("Background", "rectangle.dashed")
        }

        Section {
            Picker("Shape", selection: store.binding(\.shape)) {
                ForEach(DockShape.allCases) { Text($0.label).tag($0) }
            }
            slider("Corner radius", store.binding(\.cornerRadius), 0...50)
        } header: {
            sectionHeader("Shape", "square.on.circle")
        }
        .disabled(!store.theme.showBackground)

        Section {
            ColorPicker("Color", selection: store.colorBinding(\.colorA), supportsOpacity: true)
            Toggle("Gradient", isOn: store.binding(\.useGradient))
            if store.theme.useGradient {
                ColorPicker("Second color", selection: store.colorBinding(\.colorB), supportsOpacity: true)
            }
            Toggle("Translucent blur (glass)", isOn: store.binding(\.useBlur))
        } header: {
            sectionHeader("Color", "paintbrush")
        }
        .disabled(!store.theme.showBackground)

        Section {
            ColorPicker("Border color", selection: store.colorBinding(\.borderColor), supportsOpacity: true)
            slider("Border width", store.binding(\.borderWidth), 0...8, decimals: 1)
            slider("Shadow", store.binding(\.shadowRadius), 0...40)
        } header: {
            sectionHeader("Border and shadow", "square.dashed")
        }
        .disabled(!store.theme.showBackground)
    }

    // MARK: Tab: Icons

    @ViewBuilder
    var iconsTab: some View {
        Section {
            slider("Icon size", store.binding(\.iconSize), 24...96)
            slider("Space between icons", store.binding(\.spacing), 0...30)
        } header: {
            sectionHeader("Sizes", "arrow.up.left.and.arrow.down.right")
        }

        Section {
            slider("Top", store.binding(\.paddingTop), 0...40)
            slider("Bottom", store.binding(\.paddingBottom), 0...40)
            slider("Left", store.binding(\.paddingLeft), 0...60)
            slider("Right", store.binding(\.paddingRight), 0...60)
        } header: {
            sectionHeader("Padding inside the dock", "rectangle.inset.filled")
        }

        Section {
            Picker("Icon shape", selection: store.binding(\.iconShape)) {
                ForEach(IconShape.allCases) { Text($0.label).tag($0) }
            }
            Toggle("Background behind icons", isOn: store.binding(\.iconBackgroundEnabled))
            if store.theme.iconBackgroundEnabled {
                ColorPicker("Background color", selection: store.colorBinding(\.iconBackgroundColor), supportsOpacity: true)
            }
            slider("Icon inset", store.binding(\.iconInset), 0...20)
            slider("Shadow under icons", store.binding(\.iconShadow), 0...20)
            slider("Tint with theme color", store.binding(\.iconTint), 0...1, decimals: 2)
            Toggle("Also color tiles", isOn: store.binding(\.tintTiles))
            note("Uses the accent color of the theme (Themes tab > Colors of this theme). Right-click an app in the dock > Change icon for a custom image or symbol.")
        } header: {
            sectionHeader("Icon shape", "app")
        }

        Section {
            Toggle("Show name on hover", isOn: store.binding(\.showLabels))
            ColorPicker("Running indicator color", selection: store.colorBinding(\.indicatorColor), supportsOpacity: true)
        } header: {
            sectionHeader("Labels and indicator", "tag")
        }
    }

    // MARK: Tab: Behavior

    @ViewBuilder
    var behaviorTab: some View {
        Section {
            slider("Magnification (1 = off)", store.binding(\.magnification), 1...2.5, decimals: 2)
            slider("Magnification range", store.binding(\.magnificationRange), 0.5...4, decimals: 1)
        } header: {
            sectionHeader("Magnification", "plus.magnifyingglass")
        }

        Section {
            Toggle("Glow behind the icon", isOn: store.binding(\.glowEnabled))
            if store.theme.glowEnabled {
                ColorPicker("Glow color", selection: store.colorBinding(\.glowColor), supportsOpacity: true)
                slider("Glow size", store.binding(\.glowSize), 0.6...2.5, decimals: 1)
                slider("Glow intensity", store.binding(\.glowIntensity), 0...1, decimals: 2)
            }
            Toggle("Dim other icons", isOn: store.binding(\.dimOthers))
            if store.theme.dimOthers {
                slider("Dim amount", store.binding(\.dimAmount), 0...0.95, decimals: 2)
                Toggle("Also desaturate", isOn: store.binding(\.dimDesaturate))
            }
        } header: {
            sectionHeader("Hover effects", "sparkles")
        }

        Section {
            slider("Response", store.binding(\.animResponse), 0.05...0.8, decimals: 2)
            slider("Damping (low = more wobble)", store.binding(\.animDamping), 0.3...1, decimals: 2)
            Toggle("Bounce when opening an app", isOn: store.binding(\.launchBounce))
            slider("Hide/show duration (sec)", store.binding(\.fadeDuration), 0...1, decimals: 2)
        } header: {
            sectionHeader("Animation", "waveform.path")
        }

        Section {
            Picker("Behavior", selection: $store.windowMode) {
                ForEach(WindowMode.allCases) { Text($0.label).tag($0) }
            }
            switch store.windowMode {
            case .none:
                note("Windows can overlap the dock.")
            case .reserve:
                note("Windows are shrunk or moved up so they stay clear of the dock.")
            case .smartHide:
                note("The dock hides when a window covers it. Move the mouse to the bottom of the screen to bring it back.")
            }
            if !WindowAvoider.isTrusted {
                Text("Access needed: enable Dokko (or Terminal, if you started it with swift run) under Privacy & Security > Accessibility.")
                    .font(.caption).foregroundStyle(.orange)
                HStack {
                    Button("Request access") { WindowAvoider.requestTrust() }
                    Button("Open System Settings") { WindowAvoider.openSystemSettings() }
                    Button("Check again") { store.objectWillChange.send() }
                }
            }
        } header: {
            sectionHeader("Other apps' windows", "macwindow")
        }

        DesktopsSection()

        Section {
            updatesSection
        } header: {
            sectionHeader("Updates", "arrow.down.circle")
        }
    }

    @ViewBuilder
    var updatesSection: some View {
        LabeledContent("Current version", value: updater.currentVersion)
        Toggle("Check for updates at launch", isOn: $updater.autoCheck)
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
        SecureField("GitHub token (only needed for a private repo)", text: $updateTokenInput)
            .textFieldStyle(.roundedBorder)
        HStack {
            Button("Save token") { updater.saveToken(updateTokenInput); updateTokenInput = "" }
                .disabled(updateTokenInput.isEmpty)
            if updater.tokenSaved {
                Button("Remove token") { updater.saveToken("") }
            }
        }
        note(updater.tokenSaved ? "The token is stored in your keychain."
             : "Create a fine-grained token with read access (Contents) for this repo only.")
    }
}
