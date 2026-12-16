import SwiftUI
import AppKit
import WebKit

/// A website in a "Websites" tab.
struct OverviewSite: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var url: String

    init(title: String, url: String) { self.title = title; self.url = url }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = c.get(.id, UUID())
        url = c.get(.url, "")
        title = c.get(.title, url)
    }

    /// The address as typed, with https:// added when the scheme is missing.
    var link: URL? {
        let s = url.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return nil }
        return URL(string: s.contains("://") ? s : "https://" + s)
    }
}

// MARK: Site icons

/// Website icons, fetched from the site itself (apple-touch-icon, then favicon.ico).
/// Nothing is sent to a third party.
final class SiteIcons: ObservableObject {
    static let shared = SiteIcons()
    @Published private(set) var icons: [String: NSImage] = [:]
    private var asked = Set<String>()

    // ponytail: memory only, fetched again after a restart; a disk cache if that's noticeably slow
    func icon(for url: URL?) -> NSImage? {
        guard let url, let host = url.host else { return nil }
        if let i = icons[host] { return i }
        if asked.insert(host).inserted { Task { await load(url, host) } }
        return nil
    }

    private func load(_ url: URL, _ host: String) async {
        let root = "\(url.scheme ?? "https")://\(host)\(url.port.map { ":\($0)" } ?? "")"
        for path in ["/apple-touch-icon.png", "/favicon.ico"] {
            guard let u = URL(string: root + path),
                  let (data, resp) = try? await URLSession.shared.data(for: URLRequest(url: u, timeoutInterval: 6)),
                  (resp as? HTTPURLResponse)?.statusCode == 200, let img = NSImage(data: data), img.isValid
            else { continue }
            await MainActor.run { icons[host] = img }
            return
        }
    }
}

struct SiteIconView: View {
    let site: OverviewSite
    let size: CGFloat
    @ObservedObject private var icons = SiteIcons.shared

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.225, style: .continuous).fill(Color.primary.opacity(0.1))
            if let img = icons.icon(for: site.link) {
                Image(nsImage: img).resizable().interpolation(.high).scaledToFit()
                    .frame(width: size * 0.7, height: size * 0.7)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.12, style: .continuous))
            } else {
                Text(String(site.title.prefix(1)).uppercased())
                    .font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: Bookmarks

/// Bookmark folders of Chrome and Safari, to import into a Websites tab.
enum Bookmarks {
    struct Folder: Identifiable { let id: String; let sites: [OverviewSite] }

    // ponytail: read once per launch; new bookmarks show after a restart of Dokko
    static let chromeFolders = chrome()
    static let safariFolders = safari()

    /// nil: no Chrome bookmarks found.
    static func chrome() -> [Folder]? {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Google/Chrome/Default/Bookmarks")
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let roots = json["roots"] as? [String: Any] else { return nil }
        var out: [Folder] = []
        func walk(_ node: [String: Any], _ path: String) {
            let kids = node["children"] as? [[String: Any]] ?? []
            let sites = kids.compactMap { k -> OverviewSite? in
                guard k["type"] as? String == "url", let u = k["url"] as? String else { return nil }
                return OverviewSite(title: k["name"] as? String ?? u, url: u)
            }
            if !sites.isEmpty { out.append(Folder(id: path, sites: sites)) }
            for k in kids where k["type"] as? String == "folder" {
                walk(k, path + " › " + (k["name"] as? String ?? "?"))
            }
        }
        for key in ["bookmark_bar", "other", "synced"] {
            if let r = roots[key] as? [String: Any] { walk(r, r["name"] as? String ?? key) }
        }
        return out
    }

    static let safariFile = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Safari/Bookmarks.plist")

    /// nil: not readable (Dokko needs Full Disk Access for Safari's bookmarks).
    static func safari() -> [Folder]? {
        guard let data = try? Data(contentsOf: safariFile),
              let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        var out: [Folder] = []
        func walk(_ node: [String: Any], _ path: String) {
            let kids = node["Children"] as? [[String: Any]] ?? []
            let sites = kids.compactMap { k -> OverviewSite? in
                guard k["WebBookmarkType"] as? String == "WebBookmarkTypeLeaf", let u = k["URLString"] as? String
                else { return nil }
                let title = (k["URIDictionary"] as? [String: Any])?["title"] as? String
                return OverviewSite(title: title ?? u, url: u)
            }
            if !sites.isEmpty { out.append(Folder(id: path.isEmpty ? "Bookmarks" : path, sites: sites)) }
            for k in kids where k["WebBookmarkType"] as? String == "WebBookmarkTypeList" {
                let name = k["Title"] as? String ?? "?"
                guard name != "com.apple.ReadingList" else { continue }
                walk(k, path.isEmpty ? name : path + " › " + name)
            }
        }
        walk(root, "")
        return out
    }

    static func openFullDiskAccess() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
    }
}

// MARK: Web page tab

/// A web page in a tab, such as a Home Assistant dashboard. The page stays loaded between openings,
/// and its login is kept (cookies and local storage in Dokko's own web data).
struct OverviewWebPage: NSViewRepresentable {
    let tab: UUID
    let url: URL?

    private static var views: [UUID: WKWebView] = [:]
    private static var loaded: [UUID: URL] = [:]

    func makeNSView(context: Context) -> WKWebView {
        if let v = Self.views[tab] { return v }
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        let v = WKWebView(frame: .zero, configuration: cfg)
        v.setValue(false, forKey: "drawsBackground")   // the overview's own background shows while loading
        Self.views[tab] = v
        return v
    }

    func updateNSView(_ v: WKWebView, context: Context) {
        guard let url, Self.loaded[tab] != url else { return }
        Self.loaded[tab] = url
        v.load(URLRequest(url: url))
    }

    /// True when a key press should go to the page, not to the overview's arrows and Tab.
    static func hasFocus(in window: NSWindow?) -> Bool {
        var r = window?.firstResponder as? NSView
        while let v = r { if v is WKWebView { return true }; r = v.superview }
        return false
    }
}

#if DEBUG
enum WebTabSelfTest {
    static func run() {
        assert(OverviewSite(title: "a", url: "example.com").link?.absoluteString == "https://example.com")
        assert(OverviewSite(title: "a", url: "http://ha.local:8123/x").link?.port == 8123)
        assert(OverviewSite(title: "a", url: " ").link == nil)
        let t = try? JSONDecoder().decode(OverviewTabConfig.self,
                                          from: Data(#"{"kind":"websites","sites":[{"url":"x.nl"}]}"#.utf8))
        assert(t?.kind == .websites && t?.sites.first?.title == "x.nl" && t?.url == nil)
        let w = try? JSONDecoder().decode(OverviewTabConfig.self, from: Data(#"{"kind":"web","url":"http://h"}"#.utf8))
        assert(w?.title == "Web page" && w?.url == "http://h")
        let chrome = Bookmarks.chrome()?.reduce(0) { $0 + $1.sites.count }
        let safari = Bookmarks.safari()?.reduce(0) { $0 + $1.sites.count }
        print("web tab selftest ok (Chrome \(chrome.map(String.init) ?? "-"), Safari \(safari.map(String.init) ?? "no access") bookmarks)")
    }
}
#endif
