import AppKit
import SwiftUI

enum DesktopSheet: Identifiable {
    case edit(UUID?), schedule(Set<UUID>), file(Set<UUID>), commands, keys, transfer, sync
    var id: String {
        switch self {
        case .edit(let id): "edit-\(id?.uuidString ?? "new")"
        case .file: "file"
        case .schedule: "schedule"
        case .commands: "commands"
        case .keys: "keys"
        case .transfer: "transfer"
        case .sync: "sync"
        }
    }
}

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
    var key: String {
        switch self {
        case .capture: "⌘N"
        case .new: "⇧⌘N"
        case .edit: "↵"
        case .complete: "E"
        case .pin: "P"
        case .file: "M"
        case .later: "L"
        case .schedule: "S"
        case .snooze: "Z"
        case .inbox: "I"
        case .restore: "↵"
        case .trash: "⌘⌫"
        case .hold: "⇧↵"
        case .select: "X"
        case .all: "⌘A"
        case .undo: "⌘Z"
        case .redo: "⇧⌘Z"
        case .search: "⌘F"
        case .keys: "⌘/"
        }
    }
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
    @Published var awaitingDestination = false
    private var destinationDeadline: ContinuousClock.Instant?
    private var monitor: Any?

    init() {
        store = ReminderStore()
        shortcuts = GlobalShortcuts()
        capture = CaptureController(store: store, shortcuts: shortcuts)
        store.go(.inbox)
        focus = store.visibleReminders.first?.id
        capture.openTask = { [weak self] id in self?.reveal(id) }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handle(event) == true ? nil : event
        }
    }

    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }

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
        case .file: sheet = .file(ids)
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

    private func handle(_ event: NSEvent) -> Bool {
        // A nonactivating capture panel can resign before AppKit publishes the next key window.
        // Restrict task shortcuts to the originating workspace, even during that handoff.
        guard let window, (event.window ?? NSApp.keyWindow) === window, sheet == nil,
              window.attachedSheet == nil, !editingText, NSApp.modalWindow == nil,
              !event.modifierFlags.contains(.option), !event.modifierFlags.contains(.control) else { return false }
        let flags = event.modifierFlags
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if flags.contains(.command) {
            if key == "a" { run(.all); return true }
            if key == "z" { run(flags.contains(.shift) ? .redo : .undo); return true }
            if event.keyCode == 51 { run(.trash); return true }
            return false
        }
        if event.keyCode == 53 {
            if awaitingDestination { awaitingDestination = false }
            else if !selected.isEmpty { selected.removeAll() }
            else if searching { leaveSearch() }
            else if held != nil { held = nil }
            else { return false }
            return true
        }
        if event.keyCode == 36 || event.keyCode == 76 {
            run(flags.contains(.shift) ? .hold : (store.viewMode.isArchive ? .restore : .edit))
            return true
        }
        guard !flags.contains(.shift) else { return false }
        if awaitingDestination, let deadline = destinationDeadline, deadline > .now {
            awaitingDestination = false
            let locations: [String: AppViewMode] = ["t": .inbox, "1": .pinned, "2": .later, "d": .today, "u": .upcoming, "a": .all]
            if let mode = locations[key] { go(mode) }
            return true
        }
        if event.keyCode == 125 || key == "j" { move(1); return true }
        if event.keyCode == 126 || key == "k" { move(-1); return true }
        if event.isARepeat { return false }
        if key == "g" {
            awaitingDestination = true
            let deadline = ContinuousClock.now.advanced(by: .milliseconds(1400))
            destinationDeadline = deadline
            Task { [weak self] in
                try? await Task.sleep(until: deadline, clock: .continuous)
                if self?.destinationDeadline == deadline { self?.awaitingDestination = false }
            }
            return true
        }
        let table: [String: DesktopAction] = ["x": .select, "e": .complete, "p": .pin, "l": .later,
                                               "m": .file, "s": .schedule, "i": .inbox, "z": .snooze]
        if let action = table[key] { run(action); return true }
        return false
    }
}
