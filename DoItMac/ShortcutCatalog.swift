import AppKit
import Carbon.HIToolbox

enum DesktopAction: String, Identifiable, CaseIterable {
    case capture = "Quick Capture", new = "New reminder", edit = "Edit task", complete = "Complete"
    case pin = "Pin", file = "File in list", later = "Later", schedule = "Schedule"
    case snooze = "Snooze one hour", inbox = "Move to Inbox", restore = "Restore", trash = "Move to Trash"
    case hold = "Hold reference", select = "Toggle selection", all = "Select all visible"
    case undo = "Undo", redo = "Redo", search = "Find tasks", keys = "Keyboard shortcuts"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .capture: "tray.and.arrow.down.fill"
        case .new: "plus"
        case .edit: "pencil"
        case .complete: "checkmark.circle"
        case .pin: "pin"
        case .file: "tray.full"
        case .later: "moon"
        case .schedule: "calendar"
        case .snooze: "clock.arrow.circlepath"
        case .inbox: "tray.and.arrow.down"
        case .restore: "arrow.uturn.backward.circle"
        case .trash: "trash"
        case .hold: "sidebar.right"
        case .select: "checkmark.square"
        case .all: "checklist"
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        case .search: "magnifyingglass"
        case .keys: "keyboard"
        }
    }
}

enum CaptureCommand: UInt32, CaseIterable, Identifiable {
    case contextual = 1, blank, recent
    var id: UInt32 { rawValue }
    var name: String {
        switch self {
        case .contextual: "Capture selection"
        case .blank: "Blank capture"
        case .recent: "Open last capture"
        }
    }
}

/// Shortcuts are tied to physical keys. Display the current layout's unmodified
/// character, even when Option or Shift would have produced a different glyph.
struct KeyStroke: Codable, Hashable {
    let code: Int?
    private let flags: UInt
    static let mask: NSEvent.ModifierFlags = [.command, .control, .option, .shift]
    var modifiers: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: flags).intersection(Self.mask) }

    init(_ code: Int?, _ modifiers: NSEvent.ModifierFlags = []) {
        self.code = code == kVK_ANSI_KeypadEnter ? kVK_Return : code
        flags = modifiers.intersection(Self.mask).rawValue
    }

    init(_ event: NSEvent) { self.init(Int(event.keyCode), event.modifierFlags) }

    var carbonFlags: UInt32 {
        var value = 0
        if modifiers.contains(.command) { value |= cmdKey }
        if modifiers.contains(.option) { value |= optionKey }
        if modifiers.contains(.control) { value |= controlKey }
        if modifiers.contains(.shift) { value |= shiftKey }
        return UInt32(value)
    }

    var isEscape: Bool { code == kVK_Escape && modifiers.isEmpty }
    var isFunction: Bool { code.map { Self.functionKeys.contains($0) } ?? false }
    var canType: Bool {
        guard let code else { return false }
        return !isFunction && ![kVK_Escape, kVK_Return, kVK_UpArrow, kVK_DownArrow, kVK_LeftArrow, kVK_RightArrow,
                               kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown].contains(code)
    }

    var label: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        guard let code else { return text }
        if let name = Self.special[code] { return text + name }
        if let index = Self.functionKeys.firstIndex(of: code) { return text + "F\(index + 1)" }
        return text + (Self.character(code) ?? "Key \(code)")
    }

    private static let functionKeys = [
        kVK_F1,kVK_F2,kVK_F3,kVK_F4,kVK_F5,kVK_F6,kVK_F7,kVK_F8,kVK_F9,kVK_F10,
        kVK_F11,kVK_F12,kVK_F13,kVK_F14,kVK_F15,kVK_F16,kVK_F17,kVK_F18,kVK_F19,kVK_F20
    ]
    private static let special = [
        kVK_Return:"↵", kVK_Tab:"⇥", kVK_Space:"Space", kVK_Delete:"⌫", kVK_Escape:"Esc",
        kVK_ForwardDelete:"⌦", kVK_Home:"↖", kVK_End:"↘", kVK_PageUp:"⇞", kVK_PageDown:"⇟",
        kVK_UpArrow:"↑", kVK_DownArrow:"↓", kVK_LeftArrow:"←", kVK_RightArrow:"→",
        kVK_ANSI_KeypadClear:"Clear", kVK_Help:"Help", kVK_ANSI_Keypad0:"Num 0", kVK_ANSI_Keypad1:"Num 1",
        kVK_ANSI_Keypad2:"Num 2", kVK_ANSI_Keypad3:"Num 3", kVK_ANSI_Keypad4:"Num 4", kVK_ANSI_Keypad5:"Num 5",
        kVK_ANSI_Keypad6:"Num 6", kVK_ANSI_Keypad7:"Num 7", kVK_ANSI_Keypad8:"Num 8", kVK_ANSI_Keypad9:"Num 9",
        kVK_ANSI_KeypadDecimal:"Num .", kVK_ANSI_KeypadPlus:"Num +", kVK_ANSI_KeypadMinus:"Num −",
        kVK_ANSI_KeypadMultiply:"Num ×", kVK_ANSI_KeypadDivide:"Num ÷", kVK_ANSI_KeypadEquals:"Num ="
    ]

    private static func character(_ code: Int) -> String? {
        guard (0...127).contains(code), let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        var deadKey: UInt32 = 0
        var count = 0
        var characters = [UniChar](repeating: 0, count: 8)
        let result = UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                    OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKey, characters.count, &count, &characters)
        guard result == noErr, count > 0 else { return nil }
        return String(utf16CodeUnits: characters, count: count).uppercased()
    }
}

struct KeyCombo: Codable, Equatable, Hashable {
    let first: KeyStroke
    let second: KeyStroke?
    init(_ first: KeyStroke, then second: KeyStroke? = nil) {
        self.first = first
        self.second = second
    }
    init(_ code: Int?, _ modifiers: NSEvent.ModifierFlags = []) { self.init(KeyStroke(code, modifiers)) }
    static let off = KeyCombo(nil)
    var label: String? {
        guard self != .off else { return nil }
        return first.label + (second.map { " " + $0.label } ?? "")
    }

    var searchTerms: String {
        guard let label else { return "unassigned" }
        return [("⌃", "control "), ("⌥", "option "), ("⇧", "shift "), ("⌘", "command "),
                ("↵", "return"), ("⌫", "delete"), ("⇥", "tab"), ("↓", "down"), ("↑", "up")]
            .reduce(label) { $0.replacingOccurrences(of: $1.0, with: $1.1) }.lowercased()
    }

    /// Keep choices made with the old preset menu. Unset entries get the new defaults.
    static func legacy(_ label: String) -> Self? {
        switch label {
        case "Off": .off
        case "⌃⇧Space": KeyCombo(kVK_Space, [.control, .shift])
        case "⌃⇧D": KeyCombo(kVK_ANSI_D, [.control, .shift])
        case "⌃⇧I": KeyCombo(kVK_ANSI_I, [.control, .shift])
        case "⌃⇧L": KeyCombo(kVK_ANSI_L, [.control, .shift])
        case "⇧⌘Space": KeyCombo(kVK_Space, [.shift, .command])
        case "⌥⌘J": KeyCombo(kVK_ANSI_J, [.option, .command])
        case "⇧⌘L": KeyCombo(kVK_ANSI_L, [.shift, .command])
        case "⌘L": KeyCombo(kVK_ANSI_L, .command)
        case "⌘I": KeyCombo(kVK_ANSI_I, .command)
        default: nil
        }
    }
}

enum ShortcutScope {
    case global, workspace, capture, captureTitle, editor, schedule, palette

    func includes(_ scope: Self) -> Bool {
        self == scope || (self == .captureTitle && scope == .capture)
    }
}

enum ShortcutID: Hashable, Identifiable {
    case global(CaptureCommand), task(DesktopAction), go(AppViewMode), direct(AppViewMode)
    case commands, sync, syncSettings, transfer, inspector, down, up, next, previous, clear
    case saveCapture, alsoSaveCapture, saveFromTitle, cancelCapture, saveEditor, cancelEditor, setDate, cancelDate
    case choose, closePalette, nextResult, previousResult

    static let groups: [(title: String, rows: [Self])] = [
        ("From any app", CaptureCommand.allCases.map(Self.global)),
        ("Workspace", [.commands, .task(.capture), .task(.new), .task(.search), .task(.keys),
                       .inspector, .sync, .syncSettings, .transfer]),
        ("Review tasks", [.down, .up, .next, .previous, .task(.select), .task(.all), .clear,
                          .task(.edit), .task(.hold), .task(.complete), .task(.pin), .task(.file),
                          .task(.later), .task(.schedule), .task(.snooze), .task(.inbox), .task(.trash),
                          .task(.restore), .task(.undo), .task(.redo)]),
        ("Go to", AppViewMode.allCases.map(Self.go) + [.direct(.inbox), .direct(.today), .direct(.upcoming)]),
        ("Quick Capture", [.saveCapture, .alsoSaveCapture, .saveFromTitle, .cancelCapture]),
        ("Reminder editor", [.saveEditor, .cancelEditor]),
        ("Scheduling", [.setDate, .cancelDate]),
        ("Command palette", [.previousResult, .nextResult, .choose, .closePalette])
    ]
    static let all = groups.flatMap(\.rows)

    var id: String {
        switch self {
        case .global(let command): "global.\(command.id)"
        case .task(let action): "task.\(String(describing: action))"
        case .go(let mode): "go.\(mode.id)"
        case .direct(let mode): "direct.\(mode.id)"
        default: String(describing: self)
        }
    }

    var scope: ShortcutScope {
        switch self {
        case .global: .global
        case .saveCapture, .alsoSaveCapture, .cancelCapture: .capture
        case .saveEditor, .cancelEditor: .editor
        case .saveFromTitle: .captureTitle
        case .setDate, .cancelDate: .schedule
        case .nextResult, .previousResult, .choose, .closePalette: .palette
        default: .workspace
        }
    }

    var name: String {
        switch self {
        case .global(let command): command.name
        case .task(let action): action.rawValue
        case .go(let mode): "Go to \(mode.title)"
        case .direct(let mode): "\(mode.title) · alternate"
        case .commands: "Command palette"
        case .sync: "Sync now"
        case .syncSettings: "Device sync"
        case .transfer: "Transfer tasks"
        case .inspector: "Show or hide task details"
        case .down: "Move down"
        case .up: "Move up"
        case .next: "Move down · alternate"
        case .previous: "Move up · alternate"
        case .clear: "Clear selection"
        case .saveCapture: "Save capture"
        case .alsoSaveCapture: "Save capture · alternate"
        case .saveFromTitle: "Save from title field"
        case .cancelCapture: "Cancel capture"
        case .saveEditor: "Save reminder"
        case .cancelEditor: "Cancel editing"
        case .setDate: "Confirm schedule"
        case .cancelDate: "Cancel scheduling"
        case .choose: "Choose command"
        case .closePalette: "Dismiss palette"
        case .nextResult: "Next result"
        case .previousResult: "Previous result"
        }
    }

    var standard: KeyCombo {
        switch self {
        case .global(.blank): KeyCombo(nil, [.option, .command])
        case .global(.contextual): KeyCombo(nil, [.control, .option, .command])
        case .global(.recent): KeyCombo(kVK_ANSI_I, [.control, .shift])
        case .commands: KeyCombo(kVK_ANSI_K, .command)
        case .sync: KeyCombo(kVK_ANSI_R, .command)
        case .down: KeyCombo(kVK_ANSI_J)
        case .up: KeyCombo(kVK_ANSI_K)
        case .next, .nextResult: KeyCombo(kVK_DownArrow)
        case .previous, .previousResult: KeyCombo(kVK_UpArrow)
        case .clear, .cancelCapture, .cancelEditor, .cancelDate, .closePalette: KeyCombo(kVK_Escape)
        case .saveCapture: KeyCombo(kVK_Return, .option)
        case .alsoSaveCapture, .saveEditor: KeyCombo(kVK_Return, .command)
        case .setDate, .choose, .saveFromTitle, .task(.edit), .task(.restore): KeyCombo(kVK_Return)
        case .task(.capture): KeyCombo(kVK_ANSI_N, .command)
        case .task(.new): KeyCombo(kVK_ANSI_N, [.shift, .command])
        case .task(.complete): KeyCombo(kVK_ANSI_E)
        case .task(.pin): KeyCombo(kVK_ANSI_P)
        case .task(.file): KeyCombo(kVK_ANSI_M)
        case .task(.later): KeyCombo(kVK_ANSI_L)
        case .task(.schedule): KeyCombo(kVK_ANSI_S)
        case .task(.snooze): KeyCombo(kVK_ANSI_Z)
        case .task(.inbox): KeyCombo(kVK_ANSI_I)
        case .task(.trash): KeyCombo(kVK_Delete, .command)
        case .task(.hold): KeyCombo(kVK_Return, .shift)
        case .task(.select): KeyCombo(kVK_ANSI_X)
        case .task(.all): KeyCombo(kVK_ANSI_A, .command)
        case .task(.undo): KeyCombo(kVK_ANSI_Z, .command)
        case .task(.redo): KeyCombo(kVK_ANSI_Z, [.command, .shift])
        case .task(.search): KeyCombo(kVK_ANSI_F, .command)
        case .task(.keys): KeyCombo(kVK_ANSI_Slash, .command)
        case .direct(.inbox): KeyCombo(kVK_ANSI_1, .command)
        case .direct(.today): KeyCombo(kVK_ANSI_2, .command)
        case .direct(.upcoming): KeyCombo(kVK_ANSI_3, .command)
        case .go(let mode):
            if let code = Self.routeCodes[mode] { KeyCombo(KeyStroke(kVK_ANSI_G), then: KeyStroke(code)) }
            else { .off }
        default: .off
        }
    }

    private static let routeCodes: [AppViewMode: Int] = [
        .inbox:kVK_ANSI_T, .today:kVK_ANSI_D, .upcoming:kVK_ANSI_U,
        .pinned:kVK_ANSI_1, .later:kVK_ANSI_2, .all:kVK_ANSI_A
    ]

    var repeats: Bool {
        switch self {
        case .up, .down, .next, .previous, .nextResult, .previousResult: true
        default: false
        }
    }

    func sharesContext(with other: Self) -> Bool {
        if self == other { return false }
        if (self == .task(.edit) && other == .task(.restore)) || (self == .task(.restore) && other == .task(.edit)) { return false }
        return scope.includes(other.scope) || other.scope.includes(scope) || scope == .global || other.scope == .global
            || (self == .commands && other.scope == .palette) || (other == .commands && scope == .palette)
    }
}

/// A prefix can be shared by many sequences. A single-key action cannot shadow
/// that prefix. Global bindings also overlap the app's active keyboard scopes.
struct ShortcutMap {
    private(set) var overrides: [String: KeyCombo] = [:]
    init(_ overrides: [String: KeyCombo] = [:]) { self.overrides = overrides }
    subscript(_ id: ShortcutID) -> KeyCombo {
        get { overrides[id.id] ?? id.standard }
        set { overrides[id.id] = newValue == id.standard ? nil : newValue }
    }

    func conflict(_ candidate: KeyCombo, for id: ShortcutID) -> ShortcutID? {
        guard candidate != .off else { return nil }
        return ShortcutID.all.first { other in
            guard id.sharesContext(with: other) else { return false }
            let bound = self[other]
            guard bound != .off else { return false }
            if other.scope == .global || id.scope == .global {
                return bound.first == candidate.first || bound.second == candidate.first || candidate.second == bound.first
            }
            return bound.first == candidate.first && (bound.second == nil || candidate.second == nil || bound.second == candidate.second)
        }
    }

    func problem(_ candidate: KeyCombo, for id: ShortcutID) -> String? {
        if candidate == .off { return nil }
        if candidate.second != nil && id.scope != .workspace { return "Record a single combination here." }
        for key in [candidate.first, candidate.second].compactMap({ $0 }) {
            if let code = key.code {
                guard (0...127).contains(code) else { return "This key isn’t supported." }
                if key.modifiers == .command &&
                    [kVK_ANSI_Q, kVK_ANSI_W, kVK_ANSI_Comma, kVK_ANSI_M, kVK_ANSI_H,
                     kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_X, kVK_Tab, kVK_Space].contains(code) {
                    return "This shortcut belongs to macOS or standard editing. Try another combination."
                }
                if ![ShortcutScope.workspace, .global].contains(id.scope),
                   key.canType && key.modifiers.intersection([.command, .control]).isEmpty {
                    return "Include ⌘ or ⌃ so you can still type in this field."
                }
                if id.scope == .global && !key.isFunction && key.modifiers.intersection([.command, .control, .option]).isEmpty {
                    return "Include ⌘, ⌃ or ⌥ for a shortcut that works in every app."
                }
            } else if key.modifiers.rawValue.nonzeroBitCount < 2 {
                return "Press at least two modifiers together, or include another key."
            }
        }
        if let other = conflict(candidate, for: id) {
            return "Already used by \(other.name). Clear it there or choose another shortcut."
        }
        return nil
    }

    func matches(_ key: KeyStroke, scope: ShortcutScope, after prefix: KeyStroke? = nil) -> [ShortcutID] {
        ShortcutID.all.filter { id in
            guard scope.includes(id.scope) else { return false }
            let combo = self[id]
            guard combo != .off else { return false }
            if let prefix { return combo.first == prefix && combo.second == key }
            return combo.first == key && combo.second == nil
        }
    }

    func continuations(_ prefix: KeyStroke) -> [ShortcutID] {
        ShortcutID.all.filter { $0.scope == .workspace && self[$0].first == prefix && self[$0].second != nil }
    }
}

/// Wait for the last modifier to lift. Remember the largest combination so
/// releasing Control first can never turn a selection capture into a blank one.
struct ModifierGesture {
    private var held: NSEvent.ModifierFlags = []
    private var peak: NSEvent.ModifierFlags = []
    private var invalid = false

    mutating func cancel() { if !held.isEmpty { invalid = true } }

    // Recording a key completes on key down. Do not treat its trailing
    // modifier releases as the beginning of a new modifier-only shortcut.
    mutating func ignoreRemainder(of stroke: KeyStroke) {
        guard stroke.code != nil, !stroke.modifiers.isEmpty else { return }
        held = stroke.modifiers
        invalid = true
    }

    mutating func change(to raw: NSEvent.ModifierFlags) -> KeyStroke? {
        let current = raw.intersection(KeyStroke.mask)
        if raw.contains(.function) { invalid = true }
        if current.isEmpty {
            defer { self = Self() }
            guard !invalid, peak.rawValue.nonzeroBitCount >= 2 else { return nil }
            return KeyStroke(nil, peak)
        }
        if !current.isSubset(of: held) {
            if current.isSuperset(of: held) && held == peak { peak = current }
            else { invalid = true }
        }
        held = current
        return nil
    }
}
