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
    struct Folder: Identifiable { let id = UUID(); let name: String; let sites: [OverviewSite] }

    // ponytail: Chrome is read once per launch; new bookmarks show after a restart of Dokko
    static let chromeFolders = chrome()
    /// Safari is read again until it works, so access given in System Settings counts right away.
    static var safariFolders: [Folder]? {
        if cachedSafari == nil { cachedSafari = safari() }
        return cachedSafari
    }
    private static var cachedSafari: [Folder]?
    /// Why Safari's bookmarks couldn't be read, shown under the import buttons.
    private(set) static var safariError: String?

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
            if !sites.isEmpty { out.append(Folder(name: path, sites: sites)) }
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
        let data: Data
        do { data = try Data(contentsOf: safariFile) } catch {
            let e = error as NSError
            let reason = (e.userInfo[NSUnderlyingErrorKey] as? NSError)?.localizedDescription ?? e.localizedDescription
            if safariError != reason { NSLog("Dokko: can't read Safari bookmarks: \(error)") }
            safariError = reason
            return nil
        }
        guard let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            safariError = "Safari's bookmarks file has an unknown format."
            return nil
        }
        safariError = nil
        var out: [Folder] = []
        func walk(_ node: [String: Any], _ path: String) {
            let kids = node["Children"] as? [[String: Any]] ?? []
            let sites = kids.compactMap { k -> OverviewSite? in
                guard k["WebBookmarkType"] as? String == "WebBookmarkTypeLeaf", let u = k["URLString"] as? String
                else { return nil }
                let title = (k["URIDictionary"] as? [String: Any])?["title"] as? String
                return OverviewSite(title: title ?? u, url: u)
            }
            if !sites.isEmpty { out.append(Folder(name: path.isEmpty ? "Bookmarks" : path, sites: sites)) }
            for k in kids where k["WebBookmarkType"] as? String == "WebBookmarkTypeList" {
                let name = k["Title"] as? String ?? "?"
                guard name != "com.apple.ReadingList" else { continue }
                walk(k, path.isEmpty ? name : path + " › " + name)
            }
        }
        walk(root, "")
        return out
    }

    /// Folders of an exported bookmarks file (Safari: File > Export > Bookmarks; Chrome, Firefox the same):
    /// the Netscape HTML format every browser writes. Needs no extra access.
    static func html(_ text: String) -> [Folder] {
        var out: [Folder] = []
        var path: [String] = []      // open folders
        var pending = "Bookmarks"    // name of the folder whose <DL> comes next
        var sites: [[OverviewSite]] = [[]]
        let token = try! NSRegularExpression(
            pattern: #"<H3[^>]*>(.*?)</H3>|<A\s[^>]*HREF="([^"]*)"[^>]*>(.*?)</A>|<DL>|</DL>"#,
            options: [.caseInsensitive, .dotMatchesLineSeparators])
        let ns = text as NSString
        func str(_ m: NSTextCheckingResult, _ i: Int) -> String? {
            m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i))
        }
        func flush() {
            if let s = sites.popLast(), !s.isEmpty { out.append(Folder(name: path.joined(separator: " › "), sites: s)) }
        }
        for m in token.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let whole = ns.substring(with: m.range).uppercased()
            if let name = str(m, 1) { pending = unescape(name) }
            else if let href = str(m, 2) { sites[sites.count - 1].append(OverviewSite(title: unescape(str(m, 3) ?? href), url: href)) }
            else if whole == "<DL>" { path.append(pending); sites.append([]) }
            else if !path.isEmpty { flush(); path.removeLast() }
        }
        return out
    }

    private static func unescape(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'").trimmingCharacters(in: .whitespacesAndNewlines)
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
    /// Home Assistant: show only the dashboard, without HA's sidebar and top bar.
    let dashboardOnly: Bool

    private static var views: [String: WKWebView] = [:]
    private static var loaded: [String: URL] = [:]
    private var key: String { tab.uuidString + (dashboardOnly ? "-only" : "") }

    func makeNSView(context: Context) -> WKWebView {
        if let v = Self.views[key] { return v }
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        // HA keeps "hide the sidebar" per browser in local storage; set it before the page reads it.
        let sidebar = dashboardOnly ? "always_hidden" : "docked"
        cfg.userContentController.addUserScript(WKUserScript(
            source: "try{localStorage.setItem('dockedSidebar','\"\(sidebar)\"')}catch(e){}",
            injectionTime: .atDocumentStart, forMainFrameOnly: true))
        if dashboardOnly {
            cfg.userContentController.addUserScript(WKUserScript(
                source: Self.hideHeader, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        let v = WKWebView(frame: .zero, configuration: cfg)
        v.setValue(false, forKey: "drawsBackground")   // the overview's own background shows while loading
        Self.views[key] = v
        return v
    }

    func updateNSView(_ v: WKWebView, context: Context) {
        guard let url, Self.loaded[key] != url else { return }
        Self.loaded[key] = url
        v.load(URLRequest(url: url))
    }

    // ponytail: reaches into HA's shadow DOM; if a HA update renames these parts the top bar just shows again
    private static let hideHeader = """
    setInterval(function () { try {
      var main = document.querySelector('home-assistant').shadowRoot.querySelector('home-assistant-main').shadowRoot;
      var panel = main.querySelector('ha-panel-lovelace'); if (!panel) return;
      var root = panel.shadowRoot.querySelector('hui-root'); var s = root.shadowRoot;
      if (s.getElementById('dokko-only')) return;
      var st = document.createElement('style'); st.id = 'dokko-only';
      st.textContent = '.header, .toolbar { display: none !important } #view { padding-top: 0 !important; min-height: 100vh !important }';
      s.appendChild(st);
      root.style.setProperty('--header-height', '0px');
    } catch (e) {} }, 500);
    """
}

// MARK: Home Assistant dashboards

struct HADashboard: Identifiable, Hashable { let id: String; let title: String }   // id: url path

extension HAStore {
    /// The dashboards of Home Assistant, through its websocket API (REST has no list of them).
    func dashboards() async -> [HADashboard] {
        let base = config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let token = cachedToken, var c = URLComponents(string: base) else { return [] }
        c.scheme = c.scheme == "https" ? "wss" : "ws"
        c.path = "/api/websocket"
        guard let url = c.url else { return [] }
        let ws = URLSession.shared.webSocketTask(with: url)
        ws.resume()
        defer { ws.cancel(with: .normalClosure, reason: nil) }
        func next() async throws -> [String: Any] {
            guard case .string(let text) = try await ws.receive(),
                  let o = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return [:] }
            return o
        }
        func send(_ o: [String: Any]) async throws {
            try await ws.send(.string(String(decoding: try JSONSerialization.data(withJSONObject: o), as: UTF8.self)))
        }
        do {
            _ = try await next()   // auth_required
            try await send(["type": "auth", "access_token": token])
            guard try await next()["type"] as? String == "auth_ok" else { NSLog("Dokko: HA websocket login refused"); return [] }
            try await send(["id": 1, "type": "lovelace/dashboards/list"])
            let list = try await next()["result"] as? [[String: Any]] ?? []
            return [HADashboard(id: "lovelace", title: "Overview")] + list.compactMap { d in
                guard let path = d["url_path"] as? String else { return nil }
                return HADashboard(id: path, title: d["title"] as? String ?? path)
            }
        } catch {
            NSLog("Dokko: HA dashboards: \(error)")
            return []
        }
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
        // An exported bookmarks file (Safari's format): folders, nesting, escaped titles.
        let html = """
        <!DOCTYPE NETSCAPE-Bookmark-file-1><H1>Bookmarks</H1>
        <DL><p>
        <DT><H3 FOLDED>Favorieten</H3>
        <DL><p>
        <DT><A HREF="https://nos.nl/">NOS &amp; Sport</A>
        <DT><H3>Werk</H3>
        <DL><p><DT><A HREF="https://github.com">GitHub</A></DL><p>
        <DT><A HREF="https://ha.local">HA</A>
        </DL><p>
        </DL><p>
        """
        let f = Bookmarks.html(html)
        assert(f.map(\.name) == ["Bookmarks › Favorieten › Werk", "Bookmarks › Favorieten"], "\(f.map(\.name))")
        assert(f[1].sites.map(\.title) == ["NOS & Sport", "HA"] && f[0].sites.first?.url == "https://github.com")
        let chrome = Bookmarks.chrome()?.reduce(0) { $0 + $1.sites.count }
        let safari = Bookmarks.safari()?.reduce(0) { $0 + $1.sites.count }
        print("web tab selftest ok (Chrome \(chrome.map(String.init) ?? "-"), Safari \(safari.map(String.init) ?? "no access") bookmarks)")
    }
}
#endif
