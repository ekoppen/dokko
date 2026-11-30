import AppKit
import SwiftUI
import Combine

struct DockItem: Identifiable {
    let id: String
    let name: String
    let url: URL
    let icon: NSImage
    let isRunning: Bool
    let isTrash: Bool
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
                isTrash: false,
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
                    isRunning: on, isTrash: false, haEntity: e.id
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
                        isRunning: mem.contains { $0.isRunning }, isTrash: false,
                        groupID: g.id, members: mem))
                } else {
                    grouped.append(it)
                }
            }
            result = grouped
        }

        // Trash
        let trash = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        result.append(DockItem(
            id: "trash", name: "Trash", url: trash,
            icon: NSWorkspace.shared.icon(forFile: trash.path),
            isRunning: false, isTrash: true
        ))

        items = result
        let runningIDs = Set(result.filter { $0.isRunning }.map { $0.id })
        bouncing = bouncing.subtracting(runningIDs)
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
        if item.isTrash {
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
