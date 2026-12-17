import SwiftUI
import AppKit

/// What a tab in the overview shows.
enum OverviewTabKind: String, Codable, CaseIterable, Identifiable {
    case dock, open, tiles, allApps, folder, group, custom, websites, web
    var id: String { rawValue }

    var label: String {
        switch self {
        case .dock: return "Dock apps"
        case .open: return "Open apps"
        case .tiles: return "Tiles"
        case .allApps: return "All apps"
        case .folder: return "Finder folder"
        case .group: return "Group"
        case .custom: return "Custom"
        case .websites: return "Websites"
        case .web: return "Web page"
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
        case .custom: return "square.grid.2x2"
        case .websites: return "globe"
        case .web: return "macwindow"
        }
    }
}

struct OverviewTabConfig: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: OverviewTabKind
    var title: String
    var path: String? = nil    // folder
    var group: UUID? = nil     // dock group
    var widgets: [OverviewWidget] = []   // custom tab
    var sites: [OverviewSite] = []       // websites tab
    var url: String? = nil               // web page tab
    var dashboardOnly = false            // web page tab with Home Assistant: no HA sidebar and top bar
    var tint: RGBA? = nil      // own background color; nil = the overview's
    var image: String? = nil   // own background picture; nil = the overview's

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
        widgets = c.get(.widgets, [OverviewWidget]())
        sites = c.get(.sites, [OverviewSite]())
        url = c.get(.url, String?.none)
        dashboardOnly = c.get(.dashboardOnly, false)
        tint = c.get(.tint, RGBA?.none)
        image = c.get(.image, String?.none)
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

/// A tile placed in a custom tab, with its own width (in tile units) and size.
struct OverviewWidget: Codable, Identifiable, Equatable {
    var id = UUID()
    var tile: UUID
    var span = 1        // 1...6 units wide
    var scale = 1.5     // times the overview's icon size
    var x: Int?         // place on the tab's grid, in cells; nil = first free spot
    var y: Int?

    init(tile: UUID) { self.tile = tile }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = c.get(.id, UUID())
        tile = try c.decode(UUID.self, forKey: .tile)
        span = min(max(c.get(.span, 1), 1), 6)
        scale = c.get(.scale, 1.5)
        x = c.get(.x, nil)
        y = c.get(.y, nil)
    }
}

enum OverviewImageMode: String, Codable, CaseIterable, Identifiable {
    case fill, fit, original
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum OverviewImageAlign: String, Codable, CaseIterable, Identifiable {
    case topLeading, top, topTrailing, leading, center, trailing, bottomLeading, bottom, bottomTrailing
    var id: String { rawValue }
    var label: String {
        switch self {
        case .topLeading: return "Top left"
        case .top: return "Top"
        case .topTrailing: return "Top right"
        case .leading: return "Left"
        case .center: return "Center"
        case .trailing: return "Right"
        case .bottomLeading: return "Bottom left"
        case .bottom: return "Bottom"
        case .bottomTrailing: return "Bottom right"
        }
    }
    var alignment: Alignment {
        switch self {
        case .topLeading: return .topLeading
        case .top: return .top
        case .topTrailing: return .topTrailing
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        case .bottomLeading: return .bottomLeading
        case .bottom: return .bottom
        case .bottomTrailing: return .bottomTrailing
        }
    }
}

/// The overview's background picture. Read from disk once per path.
struct OverviewBackgroundImage: View {
    let style: OverviewStyle
    private static var cache: [String: NSImage] = [:]

    static func image(_ path: String) -> NSImage? {
        if let i = cache[path] { return i }
        let i = NSImage(contentsOfFile: path)
        cache[path] = i
        return i
    }

    var body: some View {
        GeometryReader { geo in
            if let path = style.image, let img = Self.image(path) {
                Group {
                    switch style.imageMode {
                    case .fill: Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    case .fit: Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
                    case .original: Image(nsImage: img)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: style.imageAlign.alignment)
                .clipped()
                .opacity(style.imageOpacity)
            }
        }
    }
}
