import AppKit
import SwiftUI
import Combine

// MARK: Desktops (Spaces): own theme and apps per desktop

// Private but long-stable CoreGraphics calls (also used by yabai, Hammerspoon and others).
// There is no public API that tells which Space is active.
@_silgen_name("CGSMainConnectionID") private func CGSMainConnectionID() -> Int32
@_silgen_name("CGSCopyManagedDisplaySpaces") private func CGSCopyManagedDisplaySpaces(_ cid: Int32) -> CFArray?

final class SpaceStore: ObservableObject {
    static let shared = SpaceStore()

    struct Profile: Codable, Equatable {
        var theme: UUID?          // nil: same theme as all desktops
        var hidden: [String] = [] // apps not shown on this desktop
    }

    /// Per desktop number ("1", "2", ...).
    @Published var profiles: [String: Profile] { didSet { save() } }
    /// Number of the active desktop on the main display; nil on a full-screen app.
    @Published private(set) var current: Int?
    @Published private(set) var count = 1

    /// The theme of desktops without a theme of their own.
    private var mainTheme: UUID? { didSet { save() } }
    private var switching = false
    private var bag = Set<AnyCancellable>()
    private let key = "dockstudio.spaces"

    private struct Blob: Codable {
        var profiles: [String: Profile]
        var mainTheme: UUID?
    }

    init() {
        let b = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Blob.self, from: $0) }
        profiles = b?.profiles ?? [:]
        mainTheme = b?.mainTheme
        refresh()

        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &bag)

        // Choosing a theme changes the theme of this desktop if it has its own, otherwise of all desktops.
        ThemeStore.shared.$selectedID
            .dropFirst()
            .sink { [weak self] id in
                guard let self, !self.switching else { return }
                if let c = self.current, self.profiles["\(c)"]?.theme != nil {
                    self.profiles["\(c)"]?.theme = id
                } else {
                    self.mainTheme = id
                }
            }
            .store(in: &bag)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(Blob(profiles: profiles, mainTheme: mainTheme)) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func profile(_ desktop: Int) -> Profile { profiles["\(desktop)"] ?? Profile() }

    func setTheme(_ id: UUID?, for desktop: Int) {
        if mainTheme == nil { mainTheme = ThemeStore.shared.selectedID }
        profiles["\(desktop)", default: Profile()].theme = id
        if desktop == current { applyTheme() }
    }

    func isHidden(_ path: String, on desktop: Int) -> Bool { profile(desktop).hidden.contains(path) }

    func setHidden(_ path: String, _ hide: Bool, on desktop: Int) {
        var p = profile(desktop)
        p.hidden.removeAll { $0 == path }
        if hide { p.hidden.append(path) }
        profiles["\(desktop)"] = p
    }

    /// Apps hidden on the active desktop.
    var hiddenHere: Set<String> { current.map { Set(profile($0).hidden) } ?? [] }

    // MARK: Active desktop

    private func refresh() {
        let (desktop, total) = Self.activeDesktop()
        count = max(total, 1)
        guard let desktop else { return }   // full screen app: keep everything as it is
        if desktop != current { current = desktop }
        applyTheme()
    }

    private func applyTheme() {
        guard let c = current else { return }
        let store = ThemeStore.shared
        let target = profile(c).theme ?? mainTheme
        guard let target, target != store.selectedID, store.themes.contains(where: { $0.id == target }) else { return }
        switching = true
        store.selectedID = target
        switching = false
    }

    /// The desktop number (1-based, full-screen apps not counted) on the main display, and the number of desktops.
    static func activeDesktop() -> (Int?, Int) {
        guard let displays = CGSCopyManagedDisplaySpaces(CGSMainConnectionID()) as? [[String: Any]] else { return (nil, 1) }
        let mainUUID = CFUUIDCreateString(nil, CGDisplayCreateUUIDFromDisplayID(CGMainDisplayID()).takeRetainedValue()) as String
        // "Main" when all displays share Spaces, otherwise the display UUID.
        let display = displays.first { ($0["Display Identifier"] as? String).map { $0 == "Main" || $0 == mainUUID } ?? false }
            ?? displays.first
        guard let display,
              let spaces = display["Spaces"] as? [[String: Any]],
              let cur = display["Current Space"] as? [String: Any] else { return (nil, 1) }
        let desktops = spaces.filter { ($0["type"] as? Int) == 0 }   // 0 = desktop, 4 = full-screen app
        let id = cur["ManagedSpaceID"] as? Int
        let index = desktops.firstIndex { ($0["ManagedSpaceID"] as? Int) == id }
        return (index.map { $0 + 1 }, desktops.count)
    }
}

// MARK: Settings

struct DesktopsSection: View {
    @ObservedObject var spaces = SpaceStore.shared
    @ObservedObject var store = ThemeStore.shared
    @ObservedObject var prefs = DockPrefs.shared
    @State private var desktop: Int?

    private var shown: Int { desktop ?? spaces.current ?? 1 }

    private var apps: [String] {
        var seen = Set<String>()
        let all = DockModel.pinnedAppURLs().map { $0.standardizedFileURL.path } + prefs.extra
        return all.filter { seen.insert($0).inserted && !prefs.hidden.contains($0) }
    }

    var body: some View {
        Section {
            Picker("Desktop", selection: Binding(get: { shown }, set: { desktop = $0 })) {
                ForEach(1...max(spaces.count, shown), id: \.self) { n in
                    Text(n == spaces.current ? "Desktop \(n) (current)" : "Desktop \(n)").tag(n)
                }
            }
            Picker("Theme", selection: Binding(get: { spaces.profile(shown).theme },
                                               set: { spaces.setTheme($0, for: shown) })) {
                Text("Same as all desktops").tag(UUID?.none)
                ForEach(store.themes) { th in Text(th.name).tag(UUID?.some(th.id)) }
            }
            DisclosureGroup("Apps on this desktop") {
                ForEach(apps, id: \.self) { path in
                    Toggle(isOn: Binding(get: { !spaces.isHidden(path, on: shown) },
                                         set: { spaces.setHidden(path, !$0, on: shown) })) {
                        HStack {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                                .resizable().frame(width: 18, height: 18)
                            Text(FileManager.default.displayName(atPath: path))
                        }
                    }
                }
            }
            Text("Every desktop starts with the same theme and apps. Choosing a theme in the list changes the current desktop if it has a theme of its own. Hidden apps still appear while they are running.")
                .font(.caption).foregroundStyle(.secondary)
        } header: {
            Label("Desktops (Spaces)", systemImage: "rectangle.3.group")
                .font(.subheadline.weight(.semibold))
        }
    }
}
