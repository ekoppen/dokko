import SwiftUI
import AppKit

/// What a tab in the overview shows.
enum OverviewTabKind: String, Codable, CaseIterable, Identifiable {
    case dock, open, tiles, allApps, folder, group
    var id: String { rawValue }

    var label: String {
        switch self {
        case .dock: return "Dock apps"
        case .open: return "Open apps"
        case .tiles: return "Tiles"
        case .allApps: return "All apps"
        case .folder: return "Finder folder"
        case .group: return "Group"
        }
    }

    var symbol: String {
        switch self {
        case .dock: return "dock.rectangle"
        case .open: return "app.badge.checkmark"
        case .tiles: return "rectangle.split.3x1"
        case .allApps: return "square.grid.3x3"
        case .folder: return "folder"
        case .group: return "square.stack"
        }
    }
}

struct OverviewTabConfig: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: OverviewTabKind
    var title: String
    var path: String? = nil    // folder
    var group: UUID? = nil     // dock group

    init(_ kind: OverviewTabKind, _ title: String? = nil) {
        self.kind = kind
        self.title = title ?? kind.label
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = c.get(.id, UUID())
        kind = c.get(.kind, OverviewTabKind.dock)
        title = c.get(.title, kind.label)
        path = c.get(.path, String?.none)
        group = c.get(.group, UUID?.none)
    }

    /// The tabs before they could be chosen: the overview looks the same after the update.
    static let defaults = [OverviewTabConfig(.dock, "Apps"), OverviewTabConfig(.open, "Open"),
                           OverviewTabConfig(.tiles, "Tiles")]
}

/// Items for tabs that are not in the dock: every installed app, or the contents of a folder.
enum OverviewSources {
    static func allApps() -> [DockItem] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let dirs = ["/Applications", "/Applications/Utilities", "/System/Applications",
                    "/System/Applications/Utilities", home + "/Applications"]
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleURL?.standardizedFileURL.path })
        var seen = Set<String>()
        var items: [DockItem] = []
        for d in dirs {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: d)) ?? [] where name.hasSuffix(".app") {
                let path = URL(fileURLWithPath: d).appendingPathComponent(name).standardizedFileURL.path
                guard seen.insert(path).inserted else { continue }
                items.append(DockItem(id: path, name: String(name.dropLast(4)), url: URL(fileURLWithPath: path),
                                      icon: NSWorkspace.shared.icon(forFile: path),
                                      isRunning: running.contains(path), isFolder: false))
            }
        }
        return items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Files and folders in `path`, by name. Opening one goes through Finder (isFolder).
    // ponytail: first 500 entries; a paged or lazy icon load if huge folders matter.
    static func folder(_ path: String) -> [DockItem] {
        let url = URL(fileURLWithPath: path)
        let urls = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil,
                                                                 options: .skipsHiddenFiles)) ?? []
        return urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .prefix(500)
            .map { u in
                DockItem(id: u.path, name: FileManager.default.displayName(atPath: u.path), url: u,
                         icon: NSWorkspace.shared.icon(forFile: u.path), isRunning: false, isFolder: true)
            }
    }
}
