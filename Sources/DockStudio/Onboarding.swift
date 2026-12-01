import SwiftUI
import AppKit
import Combine

// MARK: Welcome window (first launch, or from the menu bar)

enum Onboarding {
    private static let doneKey = "dockstudio.onboarded"
    private static var window: NSWindow?

    /// Shows the welcome window on a fresh install. Existing users (who already have settings) skip it.
    static func showIfNeeded() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: doneKey) else { return }
        if d.object(forKey: "dockstudio.enabled") != nil {   // used Dokko before this window existed
            d.set(true, forKey: doneKey)
            return
        }
        show()
    }

    static func show() {
        if let window { window.makeKeyAndOrderFront(nil); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 620),
                         styleMask: [.titled, .closable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = "Welcome to Dokko"
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: OnboardingView { finish() })
        w.center()
        window = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    static func finish() {
        UserDefaults.standard.set(true, forKey: doneKey)
        window?.close()
        window = nil
    }
}

struct OnboardingView: View {
    let done: () -> Void

    @ObservedObject var store = ThemeStore.shared
    @ObservedObject var prefs = DockPrefs.shared
    @State private var step = 0
    @State private var trusted = WindowAvoider.isTrusted
    @State private var otherOpen = false
    private let poll = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private let steps = 6

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                page
                    .frame(maxWidth: 480)
                    .padding(.horizontal, 40)
                    .padding(.top, 44)
                    .padding(.bottom, 20)
                    .frame(maxWidth: .infinity)
            }
            Divider()
            footer
        }
        .frame(width: 600, height: 620)
        .toggleStyle(.switch)
        .onReceive(poll) { _ in trusted = WindowAvoider.isTrusted }
    }

    // MARK: Footer: Back, step dots, Continue

    var footer: some View {
        HStack {
            Button("Back") { withAnimation { step -= 1 } }
                .opacity(step == 0 ? 0 : 1)
                .disabled(step == 0)
            Spacer()
            HStack(spacing: 6) {
                ForEach(0..<steps, id: \.self) { i in
                    Capsule()
                        .fill(i == step ? Color.accentColor : Color.secondary.opacity(0.3))
                        .frame(width: i == step ? 18 : 6, height: 6)
                }
            }
            Spacer()
            Button(step == 0 ? "Get started" : step == steps - 1 ? "Done" : "Continue") {
                if step == steps - 1 { done() } else { withAnimation { step += 1 } }
            }
            .keyboardShortcut(.defaultAction)
        }
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: Pages

    @ViewBuilder
    var page: some View {
        switch step {
        case 0: welcome
        case 1: dockPage
        case 2: themePage
        case 3: contentsPage
        case 4: permissionsPage
        default: donePage
        }
    }

    func header(_ symbol: String, _ title: String, _ text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(RoundedRectangle(cornerRadius: 13).fill(Color.accentColor.gradient))
            Text(title).font(.title2.weight(.bold))
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 20)
    }

    /// Rounded box around rows, like a grouped settings section.
    func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) { content() }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.08)))
    }

    var welcome: some View {
        VStack(spacing: 14) {
            Image(nsImage: AppIcon.make())
                .resizable()
                .frame(width: 112, height: 112)
                .padding(.top, 30)
            Text("Welcome to Dokko").font(.largeTitle.weight(.bold))
            Text("A dock for your Mac that you can style any way you like. Make a few choices and you're set; you can change everything later in Settings.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    var dockPage: some View {
        VStack(spacing: 16) {
            header("dock.rectangle", "Your dock",
                   "Turn Dokko on to see your choices right away. You can switch back to the macOS Dock at any time from the menu bar icon.")
            card {
                featureRow("dock.rectangle", "Use Dokko as my dock",
                           "While Dokko's dock is shown, the macOS Dock is hidden.", $store.dockEnabled)
            }
            card {
                Text("Screen edge").font(.headline)
                HStack(spacing: 12) {
                    ForEach(DockEdge.allCases) { e in edgeButton(e) }
                }
            }
        }
    }

    func edgeButton(_ e: DockEdge) -> some View {
        let on = store.theme.edge == e
        return Button { store.binding(\.edge).wrappedValue = e } label: {
            VStack(spacing: 8) {
                ZStack(alignment: e == .bottom ? .bottom : e == .left ? .leading : .trailing) {
                    RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.15))
                    RoundedRectangle(cornerRadius: 3)
                        .fill(on ? Color.accentColor : Color.secondary.opacity(0.5))
                        .frame(width: e == .bottom ? 60 : 9, height: e == .bottom ? 9 : 44)
                        .padding(5)
                }
                .frame(height: 70)
                Text(e.label).font(.callout)
            }
            .frame(maxWidth: .infinity)
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 10).stroke(on ? Color.accentColor : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var themePage: some View {
        VStack(spacing: 16) {
            header("paintpalette", "Pick a look",
                   "Each theme sets the shape, colors and effects of the dock. You can fine-tune or make your own in Settings.")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(store.themes) { t in
                    let on = t.id == store.selectedID
                    Button { store.selectedID = t.id } label: {
                        ThemeRow(theme: t)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(on ? 0.16 : 0.07)))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(on ? Color.accentColor : .clear, lineWidth: 2))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    var contentsPage: some View {
        VStack(spacing: 16) {
            header("square.grid.3x1.below.line.grid.1x2", "What's in the dock",
                   "Your apps from the macOS Dock are already there. Add a few extras if you like.")
            card {
                featureRow("arrow.down.circle", "Downloads", "Your Downloads folder at the end of the dock.",
                           $prefs.showDownloads)
                Divider()
                featureRow("trash", "Trash", "The Trash at the end of the dock.", $prefs.showTrash)
                Divider()
                featureRow("clock.arrow.circlepath", "Recent apps",
                           "Apps you recently quit that aren't in the dock.", $prefs.showRecents)
            }
            card {
                Text("When a window covers the dock").font(.headline)
                Picker("", selection: $store.windowMode) {
                    ForEach(WindowMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                note(windowModeText)
            }
        }
    }

    var windowModeText: String {
        switch store.windowMode {
        case .none: return "Windows can overlap the dock."
        case .reserve: return "Windows are moved or shrunk so they stay clear of the dock."
        case .smartHide: return "The dock hides when a window covers it. Move the pointer to that screen edge to bring it back."
        }
    }

    // MARK: Permissions

    /// Only Accessibility is used: to move other windows, needed for "Make room" and "Hide when covered".
    var needsAccessibility: Bool { store.windowMode != .none }

    var permissionsPage: some View {
        VStack(spacing: 16) {
            header("key.fill", "Permissions",
                   "What each permission does and which features use it. Other access is asked for only when you use it.")
            card {
                Text("Permissions for your choices").font(.headline)
                if needsAccessibility && !trusted {
                    accessibilityRow
                } else {
                    Label(needsAccessibility ? "Accessibility is granted. You're good to go."
                                             : "You don't need to grant any permission to finish setup.",
                          systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
            }
            if !needsAccessibility && !trusted {
                card {
                    DisclosureGroup(isExpanded: $otherOpen) {
                        accessibilityRow.padding(.top, 8)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Other permissions").font(.headline)
                            note("Optional. Grant these now or later, when a feature needs them.")
                        }
                    }
                }
            }
            note("macOS may ask you to reopen Dokko after granting.")
        }
    }

    var accessibilityRow: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "accessibility")
                .font(.system(size: 14))
                .foregroundStyle(Color.accentColor)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.accentColor.opacity(0.15)))
            VStack(alignment: .leading, spacing: 2) {
                Text("Accessibility")
                note("Lets Dokko move or shrink other windows so they don't cover the dock. Used by Make room and Hide when covered.")
            }
            Spacer()
            Button("Grant…") {
                WindowAvoider.requestTrust()
                WindowAvoider.openSystemSettings()
            }
        }
    }

    var donePage: some View {
        VStack(spacing: 16) {
            header("checkmark", "You're all set", "A few things that are handy to know:")
            card {
                tip("cursorarrow.click.2", "Right-click an icon to change its icon, put it in a group or remove it.")
                tip("hand.draw", "Drag an app out of the dock to remove it.")
                tip("menubar.rectangle", "Settings and the switch back to the macOS Dock are under the Dokko icon in the menu bar.")
                tip("rectangle.split.3x1", "Add tiles such as a clock, weather or Home Assistant buttons in Settings > Tiles.")
            }
        }
    }

    func tip(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(Color.accentColor).frame(width: 22)
        }
    }
}
