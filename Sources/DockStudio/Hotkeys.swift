import SwiftUI
import AppKit
import Carbon

// MARK: Sneltoets (werkt overal, zonder Toegankelijkheid)

struct HotKey: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32   // Carbon-modifiers (cmdKey, optionKey, ...)
    var label: String       // bijv. "⌥⌘G"

    /// Maakt een sneltoets van een toetsaanslag; nil zonder ⌘, ⌥ of ⌃.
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

final class HotKeys {
    static let shared = HotKeys()
    private var refs: [EventHotKeyRef] = []
    private var actions: [UInt32: () -> Void] = [:]
    private var handlerInstalled = false

    /// Vervangt alle geregistreerde sneltoetsen.
    func register(_ list: [(HotKey, () -> Void)]) {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        actions = [:]
        installHandler()
        for (i, (key, action)) in list.enumerated() {
            let id = EventHotKeyID(signature: OSType(0x444B4B4F), id: UInt32(i + 1))   // 'DKKO'
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(key.keyCode, key.modifiers, id, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                refs.append(ref)
                actions[id.id] = action
            } else {
                NSLog("Dokko: sneltoets %@ niet beschikbaar (fout %d)", key.label, status)
            }
        }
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

/// Knop in de instellingen: klik en druk een toetscombinatie in. Esc annuleert.
struct HotKeyField: View {
    @Binding var key: HotKey?
    @State private var monitor: Any?

    var body: some View {
        HStack {
            Text("Sneltoets")
            Spacer()
            Button(monitor != nil ? "Druk een toetscombinatie…" : (key?.label ?? "Instellen")) {
                monitor == nil ? start() : stop()
            }
            if key != nil {
                Button { key = nil } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless)
                    .help("Sneltoets wissen")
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

// MARK: Invoerveld (ga naar map / verbind met server)

private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }
    override func resignKey() { super.resignKey(); close() }
}

final class InputPopup {
    static let shared = InputPopup()
    private var panel: KeyPanel?

    func show(_ tile: TileConfig) {
        panel?.close()
        let p = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 64),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .floating
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = NSHostingView(rootView: InputPopupView(tile: tile) { [weak p] in p?.close() })
        if let s = NSScreen.main?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: s.midX - 280, y: s.minY + s.height * 0.66))
        }
        panel = p
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        // SwiftUI's @FocusState komt te vroeg (venster nog niet key): zet de focus zelf zodra het venster key is.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak p] in
            guard let p, let content = p.contentView, let field = Self.textField(in: content) else { return }
            p.makeKey()
            p.makeFirstResponder(field)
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
    @FocusState private var focused: Bool

    init(tile: TileConfig, close: @escaping () -> Void) {
        self.tile = tile
        self.close = close
        _text = State(initialValue: tile.actionTarget)
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: tile.action == .connect ? "server.rack" : "folder")
                .font(.system(size: 20))
                .foregroundColor(.secondary)
            TextField(tile.action.placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 20))
                .focused($focused)
                .onSubmit(submit)
                .onChange(of: text) { _ in error = false }
        }
        .padding(.horizontal, 18)
        .frame(width: 560, height: 64)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(error ? Color.red : .clear, lineWidth: 2))
        .onAppear { focused = true }
    }

    private func submit() {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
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
        TileStore.shared.perform(t)
        close()
    }
}
