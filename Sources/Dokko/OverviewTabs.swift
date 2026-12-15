import SwiftUI
import AppKit

/// What a tab in the overview shows.
enum OverviewTabKind: String, Codable, CaseIterable, Identifiable {
    case dock, open, tiles, allApps, folder, group, custom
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

    init(tile: UUID) { self.tile = tile }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = c.get(.id, UUID())
        tile = try c.decode(UUID.self, forKey: .tile)
        span = min(max(c.get(.span, 1), 1), 6)
        scale = c.get(.scale, 1.5)
    }
}

/// Lays out views left to right and wraps to the next line, for elements of different widths.
struct FlowLayout: Layout {
    var spacing: CGFloat = 16

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0,
                      height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(bounds.width, subviews) {
            for (i, x) in zip(row.items, row.xs) {
                subviews[i].place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + row.y), proposal: .unspecified)
            }
        }
    }

    private struct Row { var items: [Int] = []; var xs: [CGFloat] = []; var y: CGFloat = 0
                         var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ maxWidth: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            if !rows[rows.count - 1].items.isEmpty, rows[rows.count - 1].width + size.width > maxWidth {
                let last = rows[rows.count - 1]
                rows.append(Row(y: last.y + last.height + spacing))
            }
            var r = rows[rows.count - 1]
            r.items.append(i)
            r.xs.append(r.width)
            r.width += size.width + spacing
            r.height = max(r.height, size.height)
            rows[rows.count - 1] = r
        }
        return rows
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
