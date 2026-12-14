import AppKit
import Carbon.HIToolbox
import Combine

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
    var initial: KeyChoice {
        switch self {
        case .contextual: .controlShiftSpace
        case .blank: .controlShiftD
        case .recent: .controlShiftI
        }
    }
}

enum KeyChoice: String, CaseIterable, Identifiable {
    case off = "Off"
    case controlShiftSpace = "⌃⇧Space"
    case controlShiftD = "⌃⇧D"
    case controlShiftI = "⌃⇧I"
    case controlShiftL = "⌃⇧L"
    case commandShiftSpace = "⇧⌘Space"
    case commandOptionJ = "⌥⌘J"
    case commandShiftL = "⇧⌘L"
    case commandL = "⌘L"
    case commandI = "⌘I"

    var id: String { rawValue }
    var keys: (Int, Int) {
        switch self {
        case .off: (0, 0)
        case .controlShiftSpace: (kVK_Space, controlKey | shiftKey)
        case .controlShiftD: (kVK_ANSI_D, controlKey | shiftKey)
        case .controlShiftI: (kVK_ANSI_I, controlKey | shiftKey)
        case .controlShiftL: (kVK_ANSI_L, controlKey | shiftKey)
        case .commandShiftSpace: (kVK_Space, cmdKey | shiftKey)
        case .commandOptionJ: (kVK_ANSI_J, cmdKey | optionKey)
        case .commandShiftL: (kVK_ANSI_L, cmdKey | shiftKey)
        case .commandL: (kVK_ANSI_L, cmdKey)
        case .commandI: (kVK_ANSI_I, cmdKey)
        }
    }
}

/// Carbon registers specific combinations. No global event tap or keyboard recording is installed.
@MainActor
final class GlobalShortcuts: ObservableObject {
    @Published private(set) var choices: [CaptureCommand: KeyChoice] = [:]
    @Published private(set) var problems: [CaptureCommand: String] = [:]
    private var references: [CaptureCommand: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?
    private var recentEnabled = false
    var perform: ((CaptureCommand) -> Void)?

    init() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let handlerStatus = InstallEventHandler(GetApplicationEventTarget(), { _, event, data in
            guard let event, let data else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard status == noErr, key.signature == 0x44494454, let command = CaptureCommand(rawValue: key.id) else {
                return OSStatus(eventNotHandledErr)
            }
            let registry = Unmanaged<GlobalShortcuts>.fromOpaque(data).takeUnretainedValue()
            MainActor.assumeIsolated { registry.perform?(command) }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        for command in CaptureCommand.allCases {
            let value = UserDefaults.standard.string(forKey: "hotkey-\(command.id)").flatMap(KeyChoice.init)
            choices[command] = value ?? command.initial
        }
        if handlerStatus == noErr { register() }
        else { problems[.contextual] = "macOS couldn’t start keyboard capture. Reopen the app to retry." }
    }

    deinit {
        for ref in references.values { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }

    func choose(_ key: KeyChoice, for command: CaptureCommand) {
        choices[command] = key
        UserDefaults.standard.set(key.rawValue, forKey: "hotkey-\(command.id)")
        register()
    }

    func label(_ command: CaptureCommand) -> String? {
        guard problems[command] == nil, let key = choices[command], key != .off else { return nil }
        return key.rawValue
    }

    func enableRecent(_ value: Bool) {
        recentEnabled = value
        if let reference = references.removeValue(forKey: .recent) { UnregisterEventHotKey(reference) }
        if value { register(.recent) }
    }

    func register() {
        for ref in references.values { UnregisterEventHotKey(ref) }
        references.removeAll()
        problems.removeAll()
        for command in CaptureCommand.allCases { register(command) }
    }

    private func register(_ command: CaptureCommand) {
        guard let choice = choices[command], choice != .off else { return }
        if let other = CaptureCommand.allCases.first(where: { $0.id < command.id && choices[$0] == choice }) {
            problems[command] = "Already used by \(other.name). Pick another shortcut."
            return
        }
        guard command != .recent || recentEnabled else { return }
        let keys = choice.keys
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(keys.0), UInt32(keys.1),
                                         EventHotKeyID(signature: 0x44494454, id: command.id),
                                         GetApplicationEventTarget(), 0, &reference)
        if status == noErr, let reference {
            problems[command] = nil
            references[command] = reference
        } else {
            problems[command] = "Unavailable. Another app or macOS may use \(choice.rawValue)."
        }
    }
}
