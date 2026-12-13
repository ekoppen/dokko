import SwiftUI
import AppKit

/// The special folders: in the dock (as before) or as a tile.
enum StackKind: String, Codable, CaseIterable, Identifiable {
    case downloads, trash, clipboard
    var id: String { rawValue }
    var label: String {
        switch self {
        case .downloads: return "Downloads"
        case .trash: return "Trash"
        case .clipboard: return "Clipboard history"
        }
    }
    var symbol: String {
        switch self {
        case .downloads: return "arrow.down.circle.fill"
        case .trash: return "trash.fill"
        case .clipboard: return "list.clipboard.fill"
        }
    }
}

/// One line in a special folder's menu.
struct StackEntry: Identifiable {
    let id = UUID()
    let title: String
    var divider = false
    var run: () -> Void = {}

    static let separator = StackEntry(title: "", divider: true)
}

enum Stacks {
    static let recentDownloads = 10

    static var downloadsURL: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    }
    static var trashURL: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash") }

    /// Left click: folders open in Finder, the clipboard shows its history.
    static func click(_ kind: StackKind) {
        switch kind {
        case .downloads: NSWorkspace.shared.open(downloadsURL)
        case .trash: NSWorkspace.shared.open(trashURL)
        case .clipboard: popUpMenu(kind)
        }
    }

    /// The right-click menu (and the clipboard's click menu).
    static func entries(_ kind: StackKind) -> [StackEntry] {
        switch kind {
        case .downloads:
            let files = newestDownloads()
            var list = [StackEntry(title: "Open Downloads") { NSWorkspace.shared.open(downloadsURL) }]
            if !files.isEmpty {
                list.append(.separator)
                list += files.map { u in StackEntry(title: u.lastPathComponent) { NSWorkspace.shared.open(u) } }
                list.append(.separator)
                list.append(StackEntry(title: "Show newest in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([files[0]])
                })
            }
            return list
        case .trash:
            return [StackEntry(title: "Open Trash") { NSWorkspace.shared.open(trashURL) },
                    .separator,
                    StackEntry(title: "Empty Trash…") { emptyTrash() }]
        case .clipboard:
            let h = ClipboardHistory.shared
            guard !h.items.isEmpty else { return [StackEntry(title: "Nothing copied yet")] }
            var list = h.items.map { s in StackEntry(title: ClipboardHistory.preview(s)) { h.copy(s) } }
            list.append(.separator)
            list.append(StackEntry(title: "Clear history") { h.clear() })
            return list
        }
    }

    /// Newest files in Downloads, by the date they arrived there.
    static func newestDownloads() -> [URL] {
        let key = URLResourceKey.addedToDirectoryDateKey
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: downloadsURL, includingPropertiesForKeys: [key], options: [.skipsHiddenFiles]) else { return [] }
        func date(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [key]))?.addedToDirectoryDate ?? .distantPast }
        return Array(urls.map { ($0, date($0)) }.sorted { $0.1 > $1.1 }.prefix(recentDownloads).map(\.0))
    }

    static func emptyTrash() {
        let alert = NSAlert()
        alert.messageText = "Empty the Trash?"
        alert.informativeText = "The items in the Trash are deleted for good. This can't be undone."
        alert.addButton(withTitle: "Empty Trash")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        // Finder empties the Trash (Dokko itself may not read it); macOS asks once for permission.
        var error: NSDictionary?
        NSAppleScript(source: "tell application \"Finder\" to empty trash")?.executeAndReturnError(&error)
        if let error { NSLog("Dokko: empty trash failed: \(error)") }
    }

    /// A native menu at the mouse, for a click on the clipboard.
    static func popUpMenu(_ kind: StackKind) {
        let menu = NSMenu()
        for e in entries(kind) {
            if e.divider { menu.addItem(.separator()); continue }
            let item = NSMenuItem(title: e.title, action: #selector(MenuTarget.run(_:)), keyEquivalent: "")
            item.target = MenuTarget.shared
            item.representedObject = e.run
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

private final class MenuTarget: NSObject {
    static let shared = MenuTarget()
    @objc func run(_ sender: NSMenuItem) { (sender.representedObject as? () -> Void)?() }
}

/// Right-click menu for a special folder, in the dock or on a tile.
struct StackMenu: View {
    let kind: StackKind
    @ObservedObject var clipboard = ClipboardHistory.shared

    var body: some View {
        ForEach(Stacks.entries(kind)) { e in
            if e.divider { Divider() } else { Button(e.title, action: e.run) }
        }
    }
}

// MARK: Clipboard history

/// Text you copied, newest first. Kept in memory only: gone when Dokko quits.
final class ClipboardHistory: ObservableObject {
    static let shared = ClipboardHistory()
    static let limit = 20

    @Published private(set) var items: [String] = []
    private var timer: Timer?
    private var lastCount = NSPasteboard.general.changeCount

    /// Types that password managers set for secrets (nspasteboard.org): never kept.
    private static let secret: Set<String> = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType",
                                              "org.nspasteboard.AutoGeneratedType"]

    /// For didSet handlers: those also run while TileStore/DockPrefs are still being created,
    /// and reading `.shared` from there would wait on itself.
    static func syncLater() { DispatchQueue.main.async { shared.sync() } }

    /// Watches the clipboard only while a clipboard item is in the dock or on a tile.
    func sync() {
        let wanted = DockPrefs.shared.showClipboard
            || TileStore.shared.tiles.contains { $0.kind == .stack && $0.stack == .clipboard }
        if wanted, timer == nil {
            lastCount = NSPasteboard.general.changeCount
            // ponytail: macOS has no clipboard notification; checking a counter twice a second is cheap
            timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.check() }
        } else if !wanted, timer != nil {
            timer?.invalidate()
            timer = nil
            items = []
        }
    }

    private func check() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastCount else { return }
        lastCount = pb.changeCount
        let types = Set((pb.types ?? []).map(\.rawValue))
        guard types.isDisjoint(with: Self.secret), let s = pb.string(forType: .string) else { return }
        add(s)
    }

    func add(_ s: String) {
        guard !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        items.removeAll { $0 == s }
        items.insert(s, at: 0)
        if items.count > Self.limit { items.removeLast(items.count - Self.limit) }
    }

    /// Puts an older item back on the clipboard (it moves to the top).
    func copy(_ s: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(s, forType: .string)
        lastCount = pb.changeCount
        add(s)
    }

    func clear() { items = [] }

    /// One line, at most 60 characters.
    static func preview(_ s: String) -> String {
        let line = s.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: " ⏎ ")
        return line.count > 60 ? String(line.prefix(59)) + "…" : line
    }
}

#if DEBUG
enum StacksSelfTest {
    static func run() {
        let h = ClipboardHistory()
        for i in 0..<25 { h.add("item \(i)") }
        assert(h.items.count == ClipboardHistory.limit && h.items.first == "item 24")
        h.add("item 10")
        assert(h.items.first == "item 10" && h.items.filter { $0 == "item 10" }.count == 1)
        h.add("   \n")
        assert(h.items.first == "item 10")
        assert(ClipboardHistory.preview("a\n\n  b  ") == "a ⏎ b")
        assert(ClipboardHistory.preview(String(repeating: "x", count: 80)).count == 60)
        print("stacks selftest ok")
    }
}
#endif
