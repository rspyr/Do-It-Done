import AppKit
import SwiftUI

enum DesktopSheet: Identifiable {
    case edit(UUID?), schedule(Set<UUID>), keys, transfer, sync
    var id: String {
        switch self {
        case .edit(let id): "edit-\(id?.uuidString ?? "new")"
        case .schedule: "schedule"
        case .keys: "keys"
        case .transfer: "transfer"
        case .sync: "sync"
        }
    }
}

enum DesktopPicker: Equatable {
    case commands, file(Set<UUID>)
}

@MainActor
final class DesktopController: ObservableObject {
    let store: ReminderStore
    let shortcuts: GlobalShortcuts
    let capture: CaptureController
    weak var window: NSWindow?
    var launchMain: (() -> Void)?

    @Published var focus: UUID?
    @Published var held: UUID?
    @Published var selected: Set<UUID> = []
    @Published var sheet: DesktopSheet?
    @Published var searching = false
    @Published var searchRequest = UUID()
    @Published var inspectorVisible = true
    @Published var picker: DesktopPicker?
    @Published private(set) var prefix: KeyStroke?
    private var sequenceTimeout: Task<Void, Never>?

    init() {
        store = ReminderStore()
        shortcuts = GlobalShortcuts()
        capture = CaptureController(store: store, shortcuts: shortcuts)
        store.go(.inbox)
        focus = store.visibleReminders.first?.id
        capture.openTask = { [weak self] id in self?.reveal(id) }
        shortcuts.workspace = { [weak self] stroke, repeating, window in
            self?.handle(stroke, repeating: repeating, in: window) ?? false
        }
    }

    var current: Reminder? { store.task(focus) }
    var targets: [Reminder] {
        if selected.isEmpty { return current.map { [$0] } ?? [] }
        return store.visibleReminders.filter { selected.contains($0.id) }
    }
    var ids: Set<UUID> { Set(targets.map(\.id)) }
    var allPinned: Bool { !targets.isEmpty && targets.allSatisfy(\.isPinned) }
    var editingText: Bool { window?.firstResponder is NSTextView || window?.firstResponder is NSTextField }

    func activate() {
        NSApp.activate(ignoringOtherApps: true)
        if let window, window.isVisible { window.makeKeyAndOrderFront(nil) }
        else { launchMain?() }
    }

    func reveal(_ id: UUID) {
        guard let item = store.task(id) else { return }
        activate()
        go(item.matches(.inbox) ? .inbox : .all)
        focus = id
        inspectorVisible = true
        held = nil
    }

    func go(_ mode: AppViewMode, listID: UUID? = nil) {
        leaveSearch()
        selected.removeAll()
        store.go(mode, listID: listID)
        focus = store.visibleReminders.first?.id
    }

    func leaveSearch() {
        window?.makeFirstResponder(nil)
        searching = false
        store.searchText = ""
    }

    func adjustFocus(old: [UUID], new: [UUID]) {
        selected.formIntersection(new)
        if let focus, new.contains(focus) { return }
        let index = focus.flatMap { old.firstIndex(of: $0) } ?? 0
        focus = new.isEmpty ? nil : new[min(index, new.count - 1)]
    }

    func move(_ step: Int) {
        let rows = store.visibleReminders
        guard !rows.isEmpty else { return }
        let old = rows.firstIndex { $0.id == focus } ?? (step > 0 ? -1 : 1)
        focus = rows[min(max(old + step, 0), rows.count - 1)].id
    }

    func click(_ id: UUID) {
        if editingText { window?.makeFirstResponder(nil) }
        let modifiers = NSEvent.modifierFlags
        if modifiers.contains(.shift), let previous = focus {
            let rows = store.visibleReminders.map(\.id)
            if let a = rows.firstIndex(of: previous), let b = rows.firstIndex(of: id) {
                selected.formUnion(rows[min(a,b)...max(a,b)])
            }
        } else if modifiers.contains(.command) || !selected.isEmpty {
            toggle(id)
        }
        focus = id
        if NSApp.currentEvent?.clickCount == 2 && selected.isEmpty { run(.edit) }
    }

    func toggle(_ id: UUID) {
        if !selected.insert(id).inserted { selected.remove(id) }
    }

    func title(_ action: DesktopAction) -> String {
        switch action {
        case .pin where allPinned: "Unpin"
        case .restore where store.viewMode == .done: "Reopen"
        case .hold where held != nil: "Release reference"
        case .all: "Select all \(store.visibleReminders.count)"
        default: action.rawValue
        }
    }

    func available(_ action: DesktopAction) -> Bool {
        switch action {
        case .capture, .new, .search, .keys: return true
        case .undo: return store.canUndo
        case .redo: return store.canRedo
        case .all: return !store.visibleReminders.isEmpty
        case .hold: return focus != nil || held != nil
        case .select: return current != nil
        case .trash: return !targets.isEmpty && targets.allSatisfy { $0.status != .deleted }
        case .restore: return !targets.isEmpty && targets.allSatisfy { !$0.isOpen }
        case .edit: return targets.count == 1 && targets.first?.isOpen == true
        default: break
        }
        guard !targets.isEmpty, targets.allSatisfy(\.isOpen) else { return false }
        switch action {
        case .later: return targets.allSatisfy { $0.effectiveDueAt == nil } && targets.contains { $0.reviewState != .later }
        case .snooze: return targets.allSatisfy { $0.effectiveDueAt != nil }
        case .inbox: return targets.contains { $0.reviewState != .inbox }
        default: return true
        }
    }

    func decide(_ decision: TaskDecision, ids explicit: Set<UUID>? = nil) {
        let affected = explicit ?? ids
        let anchor = focus.flatMap { affected.contains($0) ? $0 : nil } ?? affected.first
        if store.apply(decision, to: affected, focus: anchor) {
            selected.removeAll()
        }
    }

    func run(_ action: DesktopAction) {
        guard available(action) else { return }
        switch action {
        case .capture: capture.perform(.blank)
        case .new: sheet = .edit(nil)
        case .edit: sheet = .edit(targets.first?.id)
        case .complete: decide(.complete)
        case .pin: decide(.pin(!allPinned))
        case .file: showPicker(.file(ids))
        case .later: decide(.later)
        case .schedule: sheet = .schedule(ids)
        case .snooze: decide(.snooze(3600))
        case .inbox: decide(.inbox)
        case .restore: decide(.restore)
        case .trash: decide(.trash)
        case .hold: held = held == nil ? focus : nil; inspectorVisible = true
        case .select: if let focus { toggle(focus) }
        case .all: selected = Set(store.visibleReminders.map(\.id))
        case .undo: store.undo()
        case .redo: store.redo()
        case .search: searching = true; searchRequest = UUID()
        case .keys: sheet = .keys
        }
    }

    func showPicker(_ value: DesktopPicker?) {
        cancelSequence()
        if value != nil, window?.isKeyWindow != true { activate() }
        window?.makeFirstResponder(nil)
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { picker = value }
    }

    func toggleCommands() { showPicker(picker == .commands ? nil : .commands) }

    func syncNow() {
        if store.sync.enabled { store.sync.sync() } else { sheet = .sync }
    }

    func cancelSequence() {
        sequenceTimeout?.cancel()
        sequenceTimeout = nil
        prefix = nil
    }

    private func handle(_ stroke: KeyStroke, repeating: Bool, in origin: NSWindow?) -> Bool {
        guard let window, origin === window, sheet == nil, window.attachedSheet == nil,
              NSApp.modalWindow == nil, shortcuts.recording == nil else { return false }
        if picker != nil {
            if shortcuts.bindings[.commands] == KeyCombo(stroke),
               !stroke.canType || !stroke.modifiers.intersection([.control, .command]).isEmpty {
                if !repeating { showPicker(nil) }
                return true
            }
            return false
        }
        if editingText {
            cancelSequence()
            // Text editing, including standard Undo, Cut, Copy and Select All, wins.
            guard !stroke.modifiers.intersection([.command, .control]).isEmpty || stroke.isFunction else { return false }
            guard let id = shortcuts.bindings.matches(stroke, scope: .workspace).first,
                  [.commands, .task(.capture), .task(.new), .task(.search), .task(.keys), .sync].contains(id) else { return false }
            return repeating || perform(id)
        }
        if let prefix {
            guard !repeating else { return true }
            cancelSequence()
            if stroke.isEscape { return true }
            let actions = shortcuts.bindings.matches(stroke, scope: .workspace, after: prefix)
            if actions.isEmpty { return stroke.modifiers.intersection([.command, .control]).isEmpty }
            return performEligible(actions, repeating: false)
        }

        let candidates = shortcuts.bindings.matches(stroke, scope: .workspace)
        if !candidates.isEmpty { return performEligible(candidates, repeating: repeating) }
        guard !shortcuts.bindings.continuations(stroke).isEmpty else { return false }
        if !repeating {
            prefix = stroke
            sequenceTimeout = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(1400))
                if !Task.isCancelled { self?.cancelSequence() }
            }
        }
        return true
    }

    private func performEligible(_ actions: [ShortcutID], repeating: Bool) -> Bool {
        for id in actions {
            if case .task(let action) = id, !available(action) { continue }
            if repeating && !id.repeats { return true }
            return perform(id)
        }
        return false
    }

    @discardableResult
    func perform(_ id: ShortcutID) -> Bool {
        switch id {
        case .task(let action): run(action)
        case .commands: toggleCommands()
        case .go(let mode), .direct(let mode): go(mode)
        case .up, .previous: move(-1)
        case .down, .next: move(1)
        case .sync: syncNow()
        case .syncSettings: sheet = .sync
        case .transfer: sheet = .transfer
        case .inspector: inspectorVisible.toggle()
        case .clear:
            if !selected.isEmpty { selected.removeAll() }
            else if searching { leaveSearch() }
            else if held != nil { held = nil }
            else { return false }
        default: return false
        }
        return true
    }
}
