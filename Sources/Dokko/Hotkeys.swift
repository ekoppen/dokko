import SwiftUI
import AppKit
import Carbon

// MARK: Hotkey (works everywhere, no Accessibility needed)

struct HotKey: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32   // Carbon-modifiers (cmdKey, optionKey, ...)
    var label: String       // e.g. "⌥⌘G"

    /// Creates a hotkey from a key press; nil without ⌘, ⌥ or ⌃.
    init?(event e: NSEvent) {
        let f = e.modifierFlags
        guard f.contains(.command) || f.contains(.option) || f.contains(.control) else { return nil }
        var m: UInt32 = 0
        var l = ""
        if f.contains(.control) { m |= UInt32(controlKey); l += "⌃" }
        if f.contains(.option) { m |= UInt32(optionKey); l += "⌥" }
        if f.contains(.shift) { m |= UInt32(shiftKey); l += "⇧" }
        if f.contains(.command) { m |= UInt32(cmdKey); l += "⌘" }
        keyCode = UInt32(e.keyCode)
        modifiers = m
        label = l + (e.charactersIgnoringModifiers ?? "?").uppercased()
    }
}

final class HotKeys: ObservableObject {
    static let shared = HotKeys()
    /// Labels of hotkeys that could not be registered (already taken by another app, or used twice).
    @Published private(set) var failed: Set<String> = []
    private var refs: [EventHotKeyRef] = []
    private var actions: [UInt32: () -> Void] = [:]
    private var handlerInstalled = false
    private var wanted: [(HotKey, () -> Void)] = []

    /// Remote desktop viewers: while one is in front, its keys go to the other Mac, Dokko's hotkeys included.
    static let remoteViewers: Set<String> = ["com.apple.ScreenSharing", "com.microsoft.rdc.macos"]

    init() {
        // Also when Dokko starts (or updates) while the viewer is already in front.
        paused = Self.isRemoteViewer(NSWorkspace.shared.frontmostApplication)
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let paused = Self.isRemoteViewer(app)
            guard let self, paused != self.paused else { return }
            NSLog("Dokko: hotkeys %@ (%@ in front)", paused ? "paused" : "resumed", app?.bundleIdentifier ?? "?")
            self.paused = paused
            self.apply()
        }
    }

    private var paused: Bool

    static func isRemoteViewer(_ app: NSRunningApplication?) -> Bool {
        remoteViewers.contains(app?.bundleIdentifier ?? "")
    }

    /// Replaces all registered hotkeys.
    func register(_ list: [(HotKey, () -> Void)]) {
        wanted = list
        apply()
    }

    private func apply() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        actions = [:]
        guard !paused else { return }   // keep `failed` as it was: the keys are only paused
        var failed: Set<String> = []
        installHandler()
        for (i, (key, action)) in wanted.enumerated() {
            let id = EventHotKeyID(signature: OSType(0x444B4B4F), id: UInt32(i + 1))   // 'DKKO'
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(key.keyCode, key.modifiers, id, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                refs.append(ref)
                actions[id.id] = action
            } else {
                NSLog("Dokko: hotkey %@ unavailable (error %d)", key.label, status)
                failed.insert(key.label)
            }
        }
        self.failed = failed
    }

    private func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            DispatchQueue.main.async { HotKeys.shared.actions[id.id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}

/// Settings button: click, then press a key combination. Esc cancels.
struct HotKeyField: View {
    @Binding var key: HotKey?
    @State private var monitor: Any?
    @ObservedObject private var hotKeys = HotKeys.shared

    var body: some View {
        HStack {
            Text("Hotkey")
            Spacer()
            if let key, hotKeys.failed.contains(key.label) {
                Label("Already in use", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .help("Another app (or another tile) uses this combination. Choose a different one.")
            }
            Button(monitor != nil ? "Press a key combination…" : (key?.label ?? "Set")) {
                monitor == nil ? start() : stop()
            }
            if key != nil {
                Button { key = nil } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless)
                    .help("Clear hotkey")
            }
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == UInt16(kVK_Escape) { stop(); return nil }
            if let k = HotKey(event: e) { key = k; stop() }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

// MARK: Input field (go to folder / connect to server)

final class KeyPanel: NSPanel {
    /// Sees each key press before the focused field; returns true when it used the key.
    var onKey: ((NSEvent) -> Bool)?
    override var canBecomeKey: Bool { true }
    override func sendEvent(_ e: NSEvent) {
        if e.type == .keyDown, onKey?(e) == true { return }
        super.sendEvent(e)
    }
    override func cancelOperation(_ sender: Any?) { close() }
    override func resignKey() { super.resignKey(); close() }
}

final class InputPopup {
    static let shared = InputPopup()
    /// Room for the field plus the recent list.
    static let height: CGFloat = 64 + 6 + CGFloat(Recents.limit) * 32 + 12
    private var panel: KeyPanel?

    func show(_ tile: TileConfig) {
        panel?.close()
        let p = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: Self.height),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .floating
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = NSHostingView(rootView: InputPopupView(tile: tile) { [weak p] in p?.close() })
        if let s = NSScreen.main?.visibleFrame {
            // The field sits at the top of the (transparent) panel; the recent list hangs below it.
            p.setFrameOrigin(NSPoint(x: s.midX - 280, y: s.minY + s.height * 0.66 + 64 - Self.height))
        }
        panel = p
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        Self.focusField(in: p)
    }

    /// SwiftUI's @FocusState fires too early (window not key yet): set focus ourselves once the window is key.
    static func focusField(in p: NSPanel) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak p] in
            guard let p, let content = p.contentView, let field = Self.textField(in: content) else { return }
            p.makeKey()
            p.makeFirstResponder(field)
            // AppKit selects all text on focus; put the cursor at the end so you can keep typing.
            let end = (field.stringValue as NSString).length
            field.currentEditor()?.selectedRange = NSRange(location: end, length: 0)
        }
    }

    private static func textField(in view: NSView) -> NSTextField? {
        if let f = view as? NSTextField, f.isEditable { return f }
        for sub in view.subviews { if let f = textField(in: sub) { return f } }
        return nil
    }
}

private struct InputPopupView: View {
    let tile: TileConfig
    let close: () -> Void
    @State private var text: String
    @State private var error = false
    @State private var selected: Int?
    @State private var keyMonitor: Any?
    @FocusState private var focused: Bool
    private let initial: String
    private let recents: [String]

    init(tile: TileConfig, close: @escaping () -> Void) {
        self.tile = tile
        self.close = close
        initial = tile.actionTarget
        recents = Recents.list(tile.action)
        _text = State(initialValue: tile.actionTarget)
    }

    /// Recent entries matching what was typed (all of them while the field still holds the preset text).
    private var matches: [String] {
        let q = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard text != initial, !q.isEmpty else { return recents }
        return recents.filter { $0.lowercased().contains(q) }
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                Image(systemName: tile.action == .connect ? "server.rack" : "folder")
                    .font(.system(size: 20))
                    .foregroundColor(.secondary)
                TextField(tile.action.placeholder, text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 20))
                    .focused($focused)
                    .onSubmit { submit(selected.flatMap { matches.indices.contains($0) ? matches[$0] : nil } ?? text) }
                    .onChange(of: text) { _ in error = false; selected = nil }
            }
            .padding(.horizontal, 18)
            .frame(width: 560, height: 64)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(error ? Color.red : .clear, lineWidth: 2))

            if !matches.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(matches.enumerated()), id: \.element) { i, entry in
                        HStack(spacing: 8) {
                            Image(systemName: "clock.arrow.circlepath").foregroundColor(.secondary)
                            Text(entry).lineLimit(1).truncationMode(.middle)
                            Spacer()
                        }
                        .font(.system(size: 14))
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(RoundedRectangle(cornerRadius: 8)
                            .fill(i == selected ? Color.accentColor.opacity(0.25) : .clear))
                        .contentShape(Rectangle())
                        .onTapGesture { submit(entry) }
                    }
                }
                .padding(6)
                .frame(width: 560)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .frame(width: 560, height: InputPopup.height, alignment: .top)
        .onAppear { focused = true; startKeys() }
        .onDisappear { if let keyMonitor { NSEvent.removeMonitor(keyMonitor) } }
    }

    /// Tab completes a path, the arrow keys walk through the recent list.
    private func startKeys() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            switch Int(e.keyCode) {
            case kVK_Tab where tile.action == .goTo:
                if let done = PathCompletion.complete(text), done != text {
                    text = done
                    DispatchQueue.main.async { (NSApp.keyWindow?.firstResponder as? NSTextView)?.moveToEndOfDocument(nil) }
                } else {
                    NSSound.beep()
                }
                return nil
            case kVK_DownArrow where !matches.isEmpty:
                selected = min((selected ?? -1) + 1, matches.count - 1)
                return nil
            case kVK_UpArrow where !matches.isEmpty:
                selected = (selected ?? 0) > 0 ? selected! - 1 : nil
                return nil
            default:
                return e
            }
        }
    }

    private func submit(_ input: String) {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        var t = tile
        t.actionTarget = s
        if tile.action == .goTo {
            let path = (s as NSString).expandingTildeInPath
            guard FileManager.default.fileExists(atPath: path) else { error = true; NSSound.beep(); return }
            t.action = .folder
        } else {
            t.action = .server
        }
        Recents.add(s, for: tile.action)
        TileStore.shared.perform(t)
        close()
    }
}

/// The last places opened via an input field, per action.
enum Recents {
    static let limit = 8
    private static func key(_ a: TileAction) -> String { "dokko.recent.\(a.rawValue)" }

    static func list(_ a: TileAction) -> [String] {
        UserDefaults.standard.stringArray(forKey: key(a)) ?? []
    }

    static func add(_ entry: String, for a: TileAction) {
        let l = [entry] + list(a).filter { $0 != entry }
        UserDefaults.standard.set(Array(l.prefix(limit)), forKey: key(a))
    }
}

/// Shell-style path completion: one match is completed fully (folders get a "/"),
/// several matches are completed up to their common part.
enum PathCompletion {
    static func complete(_ input: String, fm: FileManager = .default) -> String? {
        let expanded = (input as NSString).expandingTildeInPath
        let dir: String, prefix: String
        if input.hasSuffix("/") || input.isEmpty {
            dir = input.isEmpty ? "/" : expanded
            prefix = ""
        } else {
            dir = (expanded as NSString).deletingLastPathComponent
            prefix = (expanded as NSString).lastPathComponent
        }
        guard let names = try? fm.contentsOfDirectory(atPath: dir) else { return nil }
        let hits = names
            .filter { $0.lowercased().hasPrefix(prefix.lowercased()) && (prefix.hasPrefix(".") || !$0.hasPrefix(".")) }
            .sorted()
        guard let first = hits.first else { return nil }
        var common = first
        for h in hits.dropFirst() {
            common = String(zip(common, h).prefix { $0.lowercased() == $1.lowercased() }.map { $0.0 })
        }
        guard common.count >= prefix.count else { return nil }
        // Keep what was typed before the last part (so "~" stays "~").
        let base = input.hasSuffix("/") || input.isEmpty
            ? (input.isEmpty ? "/" : input)
            : String(input.dropLast((input as NSString).lastPathComponent.count))
        var isDir: ObjCBool = false
        let full = (dir as NSString).appendingPathComponent(common)
        let slash = hits.count == 1 && fm.fileExists(atPath: full, isDirectory: &isDir) && isDir.boolValue ? "/" : ""
        return base + common + slash
    }
}
