import AppKit
import SwiftUI
import Combine

struct DockItem: Identifiable {
    let id: String
    let name: String
    let url: URL
    let icon: NSImage
    let isRunning: Bool
    let isFolder: Bool
    var haEntity: String? = nil   // Home Assistant item
    var groupID: UUID? = nil      // group item
    var members: [DockItem] = []  // apps in the group
    var customSymbol: String? = nil   // custom SF Symbol / mdi icon instead of the app icon
}

/// Loads the apps in the real Dock, plus running apps.
final class DockModel: ObservableObject {
    static let shared = DockModel()

    @Published var items: [DockItem] = []
    @Published var bouncing: Set<String> = []
    private var bag = Set<AnyCancellable>()

    init() {
        reload()
        DockPrefs.shared.objectWillChange
            .merge(with: SpaceStore.shared.objectWillChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.reload() }
            .store(in: &bag)
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { n in
            guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.activationPolicy == .regular, let u = app.bundleURL else { return }
            DockPrefs.shared.noteQuit(u.standardizedFileURL.path)
        }
        for name in [NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.reload()
            }
        }
    }

    func reload() {
        let running = NSWorkspace.shared.runningApplications
        let runningURLs = Set(running.compactMap { $0.bundleURL?.standardizedFileURL.path })

        var urls: [URL] = [URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")]
        let hiddenPaths = Set(DockPrefs.shared.hidden).union(SpaceStore.shared.hiddenHere)
        urls += Self.pinnedAppURLs().filter { !hiddenPaths.contains($0.standardizedFileURL.path) }
        urls += DockPrefs.shared.extra.filter { !hiddenPaths.contains($0) }.map { URL(fileURLWithPath: $0) }
        // Apps that only live in a group
        for g in DockPrefs.shared.groups {
            for m in g.members where !m.hasPrefix("ha:") { urls.append(URL(fileURLWithPath: m)) }
        }

        // Running apps that are not pinned
        let known = Set(urls.map { $0.standardizedFileURL.path })
        for app in running where app.activationPolicy == .regular {
            guard let u = app.bundleURL, u.path != Bundle.main.bundleURL.path else { continue }
            if !known.contains(u.standardizedFileURL.path) { urls.append(u) }
        }

        // Recently quit apps that are not in the dock anyway
        let prefs = DockPrefs.shared
        if prefs.showRecents {
            let shown = Set(urls.map { $0.standardizedFileURL.path })
            urls += prefs.recent.filter { !shown.contains($0) && !hiddenPaths.contains($0) }
                .prefix(prefs.recentCount).map { URL(fileURLWithPath: $0) }
        }

        var seen = Set<String>()
        var result: [DockItem] = []
        for u in urls {
            let path = u.standardizedFileURL.path
            guard seen.insert(path).inserted,
                  FileManager.default.fileExists(atPath: path) else { continue }
            let custom = DockPrefs.shared.customIcons[path]
            let isFile = custom?.hasPrefix("/") == true
            let icon = (isFile ? custom.flatMap(NSImage.init(contentsOfFile:)) : nil)
                ?? NSWorkspace.shared.icon(forFile: path)
            result.append(DockItem(
                id: path,
                name: FileManager.default.displayName(atPath: path),
                url: u,
                icon: icon,
                isRunning: runningURLs.contains(path),
                isFolder: false,
                customSymbol: isFile ? nil : custom
            ))
        }

        // Home Assistant items
        let ha = HAStore.shared
        if ha.config.enabled {
            let referenced = Set(DockPrefs.shared.groups.flatMap { $0.members }.filter { $0.hasPrefix("ha:") })
            var haList = ha.config.dockEntities
            for e in ha.config.groupEntities ?? []
            where referenced.contains("ha:\(e.id)") && !haList.contains(where: { $0.id == e.id }) {
                haList.append(e)
            }
            for e in haList {
                let on = ha.isOn(e.id)
                result.append(DockItem(
                    id: "ha:\(e.id)", name: e.name, url: URL(fileURLWithPath: "/"),
                    icon: HAIcon.make(domain: e.domain, on: on, symbol: e.symbol, color: e.color),
                    isRunning: on, isFolder: false, haEntity: e.id
                ))
            }
        }

        // Groups: members leave the row and are replaced by a single group icon.
        var memberToGroup: [String: DockGroup] = [:]
        for g in DockPrefs.shared.groups {
            for p in g.members where memberToGroup[p] == nil { memberToGroup[p] = g }
        }
        if !memberToGroup.isEmpty {
            var emitted = Set<UUID>()
            var grouped: [DockItem] = []
            for it in result {
                if let g = memberToGroup[it.id] {
                    guard emitted.insert(g.id).inserted else { continue }
                    let mem = g.members.compactMap { p in result.first(where: { $0.id == p }) }
                    grouped.append(DockItem(
                        id: "group:\(g.id.uuidString)", name: g.name,
                        url: URL(fileURLWithPath: "/"),
                        icon: GroupIcon.make(members: mem.map { $0.renderedIcon }),
                        isRunning: mem.contains { $0.isRunning }, isFolder: false,
                        groupID: g.id, members: mem))
                } else {
                    grouped.append(it)
                }
            }
            result = grouped
        }

        result = Self.ordered(result, by: prefs.order)

        // Downloads, clipboard history and Trash (always at the end, like the macOS Dock)
        let home = FileManager.default.homeDirectoryForCurrentUser
        if prefs.showDownloads {
            let dl = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? home.appendingPathComponent("Downloads")
            result.append(DockItem(id: "downloads", name: "Downloads", url: dl,
                                   icon: NSWorkspace.shared.icon(forFile: dl.path),
                                   isRunning: false, isFolder: true))
        }
        if prefs.showClipboard {
            result.append(DockItem(id: StackKind.clipboard.rawValue, name: "Clipboard",
                                   url: URL(fileURLWithPath: "/"), icon: NSImage(),
                                   isRunning: false, isFolder: true, customSymbol: StackKind.clipboard.symbol))
        }
        if prefs.showTrash {
            let trash = home.appendingPathComponent(".Trash")
            result.append(DockItem(id: "trash", name: "Trash", url: trash,
                                   icon: NSWorkspace.shared.icon(forFile: trash.path),
                                   isRunning: false, isFolder: true))
        }

        items = result
        let runningIDs = Set(result.filter { $0.isRunning }.map { $0.id })
        bouncing = bouncing.subtracting(runningIDs)
    }

    /// Sorts items by the dragged order; items not in it keep their place after the ordered ones.
    static func ordered(_ items: [DockItem], by order: [String]) -> [DockItem] {
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return items.enumerated()
            .sorted { (rank[$0.element.id] ?? .max, $0.offset) < (rank[$1.element.id] ?? .max, $1.offset) }
            .map(\.element)
    }

    static let fixedIDs: Set<String> = ["downloads", "trash", StackKind.clipboard.rawValue]

    /// Moves a dragged icon into the place of `target` (live while dragging, like the macOS Dock).
    func move(_ id: String, onto target: String) {
        guard !Self.fixedIDs.contains(id), !Self.fixedIDs.contains(target) else { return }
        var ids = items.map(\.id).filter { !Self.fixedIDs.contains($0) }
        guard let from = ids.firstIndex(of: id), let to = ids.firstIndex(of: target), from != to else { return }
        ids.remove(at: from)
        ids.insert(id, at: to)
        // ponytail: ids of apps not shown right now (quit) keep their old rank after the visible ones.
        let prefs = DockPrefs.shared
        prefs.order = ids + prefs.order.filter { !ids.contains($0) }
        reload()   // now, inside the caller's withAnimation
    }

    /// Reads the pinned apps from the Dock preferences.
    static func pinnedAppURLs() -> [URL] {
        guard let apps = CFPreferencesCopyAppValue("persistent-apps" as CFString,
                                                   "com.apple.dock" as CFString) as? [[String: Any]]
        else { return [] }
        return apps.compactMap { entry in
            guard let tile = entry["tile-data"] as? [String: Any],
                  let file = tile["file-data"] as? [String: Any],
                  let str = file["_CFURLString"] as? String,
                  let url = URL(string: str) else { return nil }
            return url
        }
    }

    func open(_ item: DockItem) {
        if let entity = item.haEntity {
            HAStore.shared.activate(entity)
            return
        }
        if let kind = StackKind(rawValue: item.id) {
            Stacks.click(kind)
        } else if item.isFolder {
            NSWorkspace.shared.open(item.url)
        } else {
            if !item.isRunning && ThemeStore.shared.theme.launchBounce {
                bouncing.insert(item.id)
                DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
                    self?.bouncing.remove(item.id)
                }
            }
            NSWorkspace.shared.openApplication(at: item.url,
                                               configuration: NSWorkspace.OpenConfiguration())
        }
    }
}

// MARK: Dragging out

/// Dragging something out of Dokko's windows removes it, like the macOS Dock.
enum DragOut {
    private static var timer: Timer?
    /// The dock item being dragged right now, for live reordering.
    static var draggingID: String?

    /// Calls `removed` when the drag that just started ends outside all of Dokko's windows.
    // ponytail: polls the mouse button; a drag cancelled with Esc outside the windows also counts as removal.
    static func watch(_ removed: @escaping () -> Void) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { t in
            guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
            t.invalidate()
            timer = nil
            // after performDrop has seen it
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { draggingID = nil }
            let p = NSEvent.mouseLocation
            if !NSApp.windows.contains(where: { $0.isVisible && $0.frame.contains(p) }) { removed() }
        }
    }

    /// Removes a dock item that was dragged out of the dock.
    static func remove(_ item: DockItem) {
        let prefs = DockPrefs.shared
        guard item.groupID == nil, item.haEntity == nil else { return }
        switch item.id {
        case "downloads": prefs.showDownloads = false
        case "clipboard": prefs.showClipboard = false
        case "trash": prefs.showTrash = false
        default:
            if prefs.isInDock(item.id) { prefs.unpin(item.id) }
            prefs.recent.removeAll { $0 == item.id }
        }
    }
}

#if DEBUG
enum DockOrderSelfTest {
    static func run() {
        func item(_ id: String) -> DockItem {
            DockItem(id: id, name: id, url: URL(fileURLWithPath: "/"), icon: NSImage(), isRunning: false, isFolder: false)
        }
        let items = ["a", "b", "c", "d"].map(item)
        // Ordered ids first, in that order; unknown ones keep their natural order after them.
        assert(DockModel.ordered(items, by: ["c", "a", "gone"]).map(\.id) == ["c", "a", "b", "d"])
        assert(DockModel.ordered(items, by: []).map(\.id) == ["a", "b", "c", "d"])
        print("DockOrderSelfTest ok")
    }
}
#endif
