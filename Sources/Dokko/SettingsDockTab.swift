import SwiftUI
import AppKit

extension SettingsView {
    // MARK: Tab: Dock (theme)

    @ViewBuilder
    var dockTab: some View {
        Section {
            Picker("Screen edge", selection: store.binding(\.edge)) {
                ForEach(DockEdge.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            slider("Distance from edge", store.binding(\.bottomMargin), -150...300)
            slider("Offset along edge", store.binding(\.offsetX), -1000...1000)
            note("0 is centered. A negative distance lets the dock sink partly past the edge. Type in the box for values beyond the slider.")
            if store.theme.edge.isVertical {
                note("On a side edge, a positive offset moves the dock down. Tiles next to the dock are hidden there; tiles at the screen edge still show.")
            }
        } header: {
            sectionHeader("Position", "arrow.up.and.down.and.arrow.left.and.right")
        }

        Section {
            slider("Icon size", store.binding(\.iconSize), 24...96)
            slider("Space between icons", store.binding(\.spacing), 0...30)
            Toggle("Fixed width", isOn: Binding(
                get: { store.theme.fixedWidth > 0 },
                set: { on in store.binding(\.fixedWidth).wrappedValue = on ? 700 : 0 }
            ))
            if store.theme.fixedWidth > 0 {
                slider("Width", store.binding(\.fixedWidth), 200...3000)
                note("If the icons don't fit, scroll the dock with two fingers or the mouse wheel.")
            }
            DisclosureGroup("Padding") {
                slider("Top", store.binding(\.paddingTop), 0...40)
                slider("Bottom", store.binding(\.paddingBottom), 0...40)
                slider("Left", store.binding(\.paddingLeft), 0...60)
                slider("Right", store.binding(\.paddingRight), 0...60)
                if store.theme.edge.isVertical {
                    note("Padding is measured as if the dock sat at the bottom: Bottom faces the screen edge.")
                }
                Button("Reset") {
                    for kp in [\DockTheme.paddingTop, \.paddingBottom, \.paddingLeft, \.paddingRight] {
                        store.binding(kp).wrappedValue = 10
                    }
                }
            }
        } header: {
            sectionHeader("Size", "arrow.left.and.right")
        }

        Section {
            featureRow("rectangle.fill", "Show background",
                       "A bar behind the icons. Off: only the icons show.", store.binding(\.showBackground))
            if store.theme.showBackground {
                Picker("Shape", selection: store.binding(\.shape)) {
                    ForEach(DockShape.allCases) { Text($0.label).tag($0) }
                }
                slider("Corner radius", store.binding(\.cornerRadius), 0...50)
                DisclosureGroup("Fine-tune background") {
                    slider("Extra width", store.binding(\.bgExtraWidth), -400...800)
                    slider("Extra height", store.binding(\.bgExtraHeight), -60...300)
                    slider("Horizontal offset", store.binding(\.bgOffsetX), -600...600)
                    slider("Vertical offset", store.binding(\.bgOffsetY), -100...300)
                    slider("Skew", store.binding(\.bgSkew), -45...45, unit: "°")
                    slider("Tilt back", store.binding(\.bgTilt), 0...75, unit: "°")
                    slider("Rotation", store.binding(\.bgRotation), -15...15, unit: "°", decimals: 1)
                    note("Only the background changes; icons stay put. Extra height grows upward. Tilt narrows the top, like a shelf.")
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

        if store.theme.showBackground {
            Section {
                ColorPicker("Color", selection: store.colorBinding(\.colorA), supportsOpacity: true)
                Toggle("Gradient", isOn: store.binding(\.useGradient))
                if store.theme.useGradient {
                    ColorPicker("Second color", selection: store.colorBinding(\.colorB), supportsOpacity: true)
                }
                featureRow("drop.halffull", "Glass blur",
                           "Blurs whatever is behind the dock.", store.binding(\.useBlur))
            } header: {
                sectionHeader("Fill", "paintbrush")
            }

            Section {
                ColorPicker("Border color", selection: store.colorBinding(\.borderColor), supportsOpacity: true)
                slider("Border width", store.binding(\.borderWidth), 0...8, decimals: 1)
                slider("Shadow size", store.binding(\.shadowRadius), 0...40)
            } header: {
                sectionHeader("Border and shadow", "square.dashed")
            }
        }
    }

    // MARK: Tab: Icons (theme)

    @ViewBuilder
    var iconsTab: some View {
        Section {
            Picker("Shape", selection: store.binding(\.iconShape)) {
                ForEach(IconShape.allCases) { Text($0.label).tag($0) }
            }
            featureRow("square.fill", "Icon background",
                       "A colored plate behind each icon.", store.binding(\.iconBackgroundEnabled))
            if store.theme.iconBackgroundEnabled {
                ColorPicker("Icon background color", selection: store.colorBinding(\.iconBackgroundColor),
                            supportsOpacity: true)
            }
            slider("Icon inset", store.binding(\.iconInset), 0...20)
            slider("Icon shadow", store.binding(\.iconShadow), 0...20)
            note("For your own image or symbol, right-click an app in the dock and choose Change icon.")
        } header: {
            sectionHeader("Icon style", "app")
        }

        Section {
            slider("Tint amount", percent(store.binding(\.iconTint)), 0...100, unit: "%")
            Toggle("Tint tiles too", isOn: store.binding(\.tintTiles))
            note("Uses this theme's accent color (Colors tab).")
        } header: {
            sectionHeader("Tint", "drop")
        }

        Section {
            featureRow("character.bubble", "Show app names on hover",
                       "The name appears next to the icon under the pointer.", store.binding(\.showLabels))
            ColorPicker("Running indicator color", selection: store.colorBinding(\.indicatorColor), supportsOpacity: true)
        } header: {
            sectionHeader("Labels and indicators", "tag")
        }
    }

    // MARK: Tab: Effects (theme)

    @ViewBuilder
    var effectsTab: some View {
        Section {
            slider("Magnification", store.binding(\.magnification), 1...2.5, unit: "×", decimals: 1)
            slider("Reach", store.binding(\.magnificationRange), 0.5...4, unit: "icons", decimals: 1)
            note("1.0× turns magnification off. Reach is how many icons around the pointer grow.")
        } header: {
            sectionHeader("Magnification", "plus.magnifyingglass")
        }

        Section {
            featureRow("sun.max", "Glow behind icon",
                       "A soft light behind the icon under the pointer.", store.binding(\.glowEnabled))
            if store.theme.glowEnabled {
                ColorPicker("Glow color", selection: store.colorBinding(\.glowColor), supportsOpacity: true)
                slider("Glow size", store.binding(\.glowSize), 0.6...2.5, unit: "×", decimals: 1)
                slider("Glow strength", percent(store.binding(\.glowIntensity)), 0...100, unit: "%")
            }
            featureRow("circle.lefthalf.filled", "Dim other icons",
                       "The icons you don't point at fade back.", store.binding(\.dimOthers))
            if store.theme.dimOthers {
                slider("Dim amount", percent(store.binding(\.dimAmount)), 0...95, unit: "%")
                Toggle("Also desaturate", isOn: store.binding(\.dimDesaturate))
            }
        } header: {
            sectionHeader("Hover", "sparkles")
        }

        Section {
            slider("Spring duration", store.binding(\.animResponse), 0.05...0.8, unit: "s", decimals: 2)
            slider("Wobble", Binding(get: { (1 - store.theme.animDamping) * 100 },
                                     set: { store.binding(\.animDamping).wrappedValue = 1 - $0 / 100 }),
                   0...70, unit: "%")
            featureRow("arrow.up.and.down", "Bounce when opening an app",
                       "The icon bounces until the app has started.", store.binding(\.launchBounce))
            slider("Show/hide fade", store.binding(\.fadeDuration), 0...1, unit: "s", decimals: 2)
        } header: {
            sectionHeader("Animation", "waveform.path")
        }
    }
}
