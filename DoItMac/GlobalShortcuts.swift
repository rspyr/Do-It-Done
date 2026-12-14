import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Carbon owns key combinations. A modifier-only gesture tracks changes to
/// flags and cancels on other input. Never read a key code or characters from
/// another app. SelectionReader runs only after invoking contextual capture.
@MainActor
final class GlobalShortcuts: ObservableObject {
    static let storageKey = "keyboard-bindings-v2"
    @Published private(set) var bindings: ShortcutMap
    @Published private(set) var problems: [CaptureCommand: String] = [:]
    @Published private(set) var recording: ShortcutID?
    @Published private(set) var preview = ""
    @Published private(set) var issue: String?
    @Published private(set) var issueID: ShortcutID?
    private var firstInSequence: KeyStroke?
    private var recordSequence = false
    private weak var recordingWindow: NSWindow?
    private var recordingGesture = ModifierGesture()
    private var gesture = ModifierGesture()
    private var references: [CaptureCommand: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var cancellationMonitor: Any?
    private static let cancellationEvents: NSEvent.EventTypeMask = [
        .keyDown, .keyUp, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel,
        .leftMouseDragged, .rightMouseDragged, .otherMouseDragged
    ]
    private var observers: [NSObjectProtocol] = []
    private var recentEnabled = false
    private var trusted = AXIsProcessTrusted()
    private let responders = NSHashTable<ScopedShortcutView>.weakObjects()
    var perform: ((CaptureCommand) -> Void)?
    var workspace: ((KeyStroke, Bool, NSWindow?) -> Bool)?

    init() {
        bindings = Self.load(UserDefaults.standard)
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, data in
            guard let event, let data else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard status == noErr, key.signature == 0x44494454, let command = CaptureCommand(rawValue: key.id) else {
                return OSStatus(eventNotHandledErr)
            }
            let registry = Unmanaged<GlobalShortcuts>.fromOpaque(data).takeUnretainedValue()
            MainActor.assumeIsolated { registry.trigger(command) }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        if status != noErr { handler = nil }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: Self.cancellationEvents.union(.flagsChanged)) { [weak self] event in
            self?.local(event) == true ? nil : event
        }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                if let self, self.recording != nil, note.object as? NSWindow === self.recordingWindow { self.stopRecording() }
            }
        })
        observers.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self, self.trusted != AXIsProcessTrusted() { self.register() }
            }
        })
        register()
    }

    static func load(_ defaults: UserDefaults) -> ShortcutMap {
        if let data = defaults.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode([String: KeyCombo].self, from: data) {
            return ShortcutMap(saved)
        }
        var map = ShortcutMap()
        for command in CaptureCommand.allCases {
            if let label = defaults.string(forKey: "hotkey-\(command.id)"), let value = KeyCombo.legacy(label) {
                map[.global(command)] = value
            }
        }
        return map
    }

    deinit {
        for ref in references.values { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let cancellationMonitor { NSEvent.removeMonitor(cancellationMonitor) }
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    func label(_ command: CaptureCommand) -> String? {
        problems[command] == nil ? label(.global(command)) : nil
    }

    func label(_ id: ShortcutID) -> String? { bindings[id].label }

    func title(_ id: ShortcutID, _ name: String? = nil) -> String {
        (name ?? id.name) + (label(id).map { "  " + $0 } ?? "")
    }

    func begin(_ id: ShortcutID, in window: NSWindow?, sequence: Bool = false) {
        guard let window else { return }
        window.makeFirstResponder(nil)
        unregisterKeys()
        stopWatchingForCancellation()
        issue = nil
        issueID = nil
        recordingWindow = window
        gesture = ModifierGesture()
        recordingGesture = ModifierGesture()
        recording = id
        recordSequence = sequence
        firstInSequence = nil
        preview = sequence ? "First key…" : "Press keys…"
    }

    func stopRecording() {
        guard recording != nil else { return }
        finishRecording()
        register()
    }

    private func finishRecording() {
        recording = nil
        firstInSequence = nil
        recordingWindow = nil
        preview = ""
        recordingGesture = ModifierGesture()
    }

    func reset() {
        finishRecording()
        issueID = nil
        issue = nil
        bindings = ShortcutMap()
        register()
        persist()
    }

    func set(_ combo: KeyCombo, for id: ShortcutID) {
        issueID = nil
        issue = nil
        if let problem = bindings.problem(combo, for: id) {
            stopRecording()
            report(problem, for: id)
            return
        }
        let wasRecording = recording != nil
        if wasRecording { finishRecording() }
        let previous = bindings
        bindings[id] = combo
        if wasRecording || id.scope == .global { register() }
        if case .global(let command) = id, let error = problems[command], combo.first.code != nil {
            bindings = previous
            register()
            report(error, for: id)
            return
        }
        persist()
    }

    private func report(_ error: String, for id: ShortcutID) {
        issueID = id
        issue = error
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: error, .priority: NSAccessibilityPriorityLevel.high.rawValue
        ])
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(bindings.overrides) { UserDefaults.standard.set(data, forKey: Self.storageKey) }
    }

    private func record(_ stroke: KeyStroke, for id: ShortcutID) {
        if recordSequence && firstInSequence == nil {
            firstInSequence = stroke
            preview = stroke.label + "  …"
            recordingGesture = ModifierGesture()
            recordingGesture.ignoreRemainder(of: stroke)
            return
        }
        let combo = firstInSequence.map { KeyCombo($0, then: stroke) } ?? KeyCombo(stroke)
        set(combo, for: id)
        gesture.ignoreRemainder(of: stroke)
    }

    private func local(_ event: NSEvent) -> Bool {
        if let id = recording {
            if [.keyUp, .scrollWheel].contains(event.type) { return false }
            // A sheet's keyboard event may refer to its parent. Use the actual
            // editor window as the owner, including for accessibility presses.
            guard let owner = recordingWindow, owner.isVisible,
                  let target = event.window ?? NSApp.keyWindow ?? NSApp.mainWindow,
                  target === owner || target.attachedSheet === owner,
                  event.type == .flagsChanged || event.type == .keyDown else {
                stopRecording()
                return false
            }
            if event.type == .keyDown {
                guard !event.isARepeat else { return true }
                let stroke = KeyStroke(event)
                if stroke.isEscape { stopRecording() } else { record(stroke, for: id) }
            } else {
                let flags = event.modifierFlags.intersection(KeyStroke.mask)
                if let stroke = recordingGesture.change(to: event.modifierFlags) {
                    record(stroke, for: id)
                } else {
                    let prefix = firstInSequence.map { $0.label + "  " } ?? ""
                    preview = prefix + (flags.isEmpty ? "Press keys…" : KeyStroke(nil, flags).label)
                }
            }
            return true
        }
        if event.type == .flagsChanged {
            modifiersChanged(event, local: true)
            return false
        }
        gesture.cancel()
        guard event.type == .keyDown else { return false }
        return route(KeyStroke(event), repeating: event.isARepeat, in: event.window ?? NSApp.keyWindow ?? NSApp.mainWindow)
    }

    func attach(_ view: ScopedShortcutView) { responders.add(view) }
    func detach(_ view: ScopedShortcutView) { responders.remove(view) }

    private func route(_ stroke: KeyStroke, repeating: Bool, in window: NSWindow?) -> Bool {
        guard let window, window.attachedSheet == nil else { return false }
        if let responder = responders.allObjects.first(where: { $0.window === window && !$0.isHiddenOrHasHiddenAncestor }) {
            if responder.scope == .palette, bindings[.commands] == KeyCombo(stroke),
               !stroke.canType || !stroke.modifiers.intersection([.control, .command]).isEmpty {
                if !repeating { responder.perform(.closePalette) }
                return true
            }
            if let id = bindings.matches(stroke, scope: responder.scope).first {
                if !repeating || id.repeats { responder.perform(id) }
                return true
            }
            return false
        }
        return workspace?(stroke, repeating, window) ?? false
    }

    // Watch for competing input only during a gesture. The callback discards
    // the event itself. Aggregate hardware counters can lag a rapid selection
    // followed by capture, and can miss events from assistive tools entirely.
    private func stopWatchingForCancellation() {
        if let cancellationMonitor { NSEvent.removeMonitor(cancellationMonitor) }
        cancellationMonitor = nil
    }

    private func modifiersChanged(_ event: NSEvent, local: Bool) {
        guard recording == nil else { return }
        let flags = event.modifierFlags
        if flags.intersection(KeyStroke.mask).isEmpty {
            stopWatchingForCancellation()
        } else if !local, cancellationMonitor == nil {
            cancellationMonitor = NSEvent.addGlobalMonitorForEvents(matching: Self.cancellationEvents) { [weak self] _ in
                self?.gesture.cancel()
            }
        }
        guard let stroke = gesture.change(to: flags) else { return }
        if let command = CaptureCommand.allCases.first(where: { bindings[.global($0)] == KeyCombo(stroke) }) {
            trigger(command)
        } else if local {
            _ = route(stroke, repeating: false, in: NSApp.keyWindow)
        }
    }

    private func trigger(_ command: CaptureCommand) {
        gesture.cancel()
        guard recording == nil, command != .recent || recentEnabled else { return }
        perform?(command)
    }

    func enableRecent(_ value: Bool) {
        recentEnabled = value
        if let reference = references.removeValue(forKey: .recent) { UnregisterEventHotKey(reference) }
        if value && recording == nil { register(.recent) }
    }

    private func unregisterKeys() {
        for ref in references.values { UnregisterEventHotKey(ref) }
        references.removeAll()
    }

    func register() {
        guard recording == nil else { return }
        unregisterKeys()
        stopWatchingForCancellation()
        problems.removeAll()
        gesture = ModifierGesture()
        trusted = AXIsProcessTrusted()
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor); self.globalMonitor = nil }
        if CaptureCommand.allCases.contains(where: {
            let key = bindings[.global($0)]
            return key != .off && key.first.code == nil
        }) {
            globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                self?.modifiersChanged(event, local: false)
            }
        }
        for command in CaptureCommand.allCases { register(command) }
    }

    private func register(_ command: CaptureCommand) {
        let id = ShortcutID.global(command)
        let combo = bindings[id]
        guard combo != .off else { return }
        if let message = bindings.problem(combo, for: id) { problems[command] = message; return }
        guard let code = combo.first.code else {
            if !trusted || globalMonitor == nil {
                problems[command] = "Allow Accessibility for modifier-only shortcuts outside Do It Done, then retry."
            }
            return
        }
        var ref: EventHotKeyRef?
        let status = handler == nil ? OSStatus(eventNotHandledErr) :
            RegisterEventHotKey(UInt32(code), combo.first.carbonFlags, EventHotKeyID(signature: 0x44494454, id: command.id),
                                GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref {
            problems[command] = nil
            if command == .recent && !recentEnabled { UnregisterEventHotKey(ref) }
            else { references[command] = ref }
        } else {
            problems[command] = "Unavailable. Another app or macOS may use \(combo.label ?? "this shortcut")."
        }
    }
}

/// A transient scope follows its window. Editing a reminder or a capture must
/// never invoke task commands in the main workspace behind it.
final class ScopedShortcutView: NSView {
    var scope: ShortcutScope = .editor
    var perform: (ShortcutID) -> Void = { _ in }
    weak var registry: GlobalShortcuts?
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { registry?.detach(self) }
        else { registry?.attach(self) }
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

struct ShortcutResponder: NSViewRepresentable {
    @EnvironmentObject private var shortcuts: GlobalShortcuts
    let scope: ShortcutScope
    let perform: (ShortcutID) -> Void
    func makeNSView(context: Context) -> ScopedShortcutView {
        let view = ScopedShortcutView()
        view.registry = shortcuts
        return view
    }
    func updateNSView(_ view: ScopedShortcutView, context: Context) {
        view.scope = scope
        view.perform = perform
    }
    static func dismantleNSView(_ view: ScopedShortcutView, coordinator: Void) {
        view.registry?.detach(view)
        view.perform = { _ in }
    }
}
