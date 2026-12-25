import SwiftUI
import AppKit

/// Notification badges of apps ("3", "!"), read from the macOS Dock through Accessibility.
/// Apps set their badge on the real Dock (which keeps running hidden); there is no public API to read it,
/// but each Dock item exposes it as AXStatusLabel.
final class Badges: ObservableObject {
    static let shared = Badges()
    /// UserDefaults key of "Notification badges" (on by default).
    static let key = "dokko.showBadges"

    /// App path -> badge text.
    @Published private(set) var labels: [String: String] = [:]
    private var timer: Timer?

    init() {
        // ponytail: polls every 2 s; an AXObserver on the Dock would be push-based if this ever costs too much
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        refresh()
    }

    func refresh() {
        let new = Self.read()
        if new != labels { labels = new }
    }

    /// The badge for a dock item; a group shows the sum of its members' numbers, or a dot.
    func label(for item: DockItem) -> String? {
        if item.groupID != nil {
            return Self.merged(item.members.compactMap { labels[$0.url.path] })
        }
        return labels[item.url.path]
    }

    static func merged(_ own: [String]) -> String? {
        guard !own.isEmpty else { return nil }
        let numbers = own.compactMap { Int($0) }
        return numbers.count == own.count ? String(numbers.reduce(0, +)) : "•"
    }

    static func read() -> [String: String] {
        guard AXIsProcessTrusted(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else { return [:] }
        var out: [String: String] = [:]
        for list in children(AXUIElementCreateApplication(dock.processIdentifier)) {
            for item in children(list) {
                guard let label = value(item, "AXStatusLabel") as? String, !label.isEmpty,
                      let url = value(item, kAXURLAttribute) as? URL else { continue }
                out[url.standardizedFileURL.path] = label
            }
        }
        return out
    }

    private static func children(_ e: AXUIElement) -> [AXUIElement] {
        value(e, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    private static func value(_ e: AXUIElement, _ attr: String) -> Any? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, attr as CFString, &v) == .success ? v : nil
    }
}

/// A red badge at the top right of an icon, like the macOS Dock.
struct BadgeOverlay: View {
    let item: DockItem
    let size: CGFloat
    @ObservedObject private var badges = Badges.shared
    @AppStorage(Badges.key) private var show = true

    var body: some View {
        if show, let label = badges.label(for: item) {
            // Laid out at one fixed size and scaled as a whole: with magnification the size changes on every
            // pointer move, and a new font size each frame made the number shift inside the badge.
            let h: CGFloat = 20
            Text(label)
                .font(.system(size: h * 0.62, weight: .bold))
                .foregroundColor(.white)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, h * 0.28)
                .frame(minWidth: h, minHeight: h)
                .background(Capsule().fill(Color.red))
                .overlay(Capsule().stroke(Color.white.opacity(0.8), lineWidth: 1))
                .shadow(color: .black.opacity(0.3), radius: 1, y: 1)
                .offset(x: h * 0.3, y: -h * 0.3)
                .scaleEffect(max(16, size * 0.32) / h, anchor: .topTrailing)
                .allowsHitTesting(false)
        }
    }
}

#if DEBUG
enum BadgesSelfTest {
    static func run() {
        assert(Badges.merged([]) == nil)
        assert(Badges.merged(["2", "3"]) == "5")
        assert(Badges.merged(["2", "!"]) == "•")
        print("BadgesSelfTest ok (\(Badges.read().count) badges in the Dock now)")
    }
}
#endif
