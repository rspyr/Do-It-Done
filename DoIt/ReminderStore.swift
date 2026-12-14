import Foundation
import Combine
#if os(iOS) && !CORE_TESTS
import WidgetKit
#endif

struct TaskReceipt: Identifiable {
    let id = UUID()
    let message: String
    var focus: UUID?
    var showsRedo = false
}

@MainActor
final class ReminderStore: ObservableObject {
    @Published private(set) var reminders: [Reminder] = []
    @Published private(set) var lists: [TaskList] = []
    @Published var settings = AppSettings() {
        didSet {
            guard !loading, settings != oldValue else { return }
            if !persist(reminders, lists: lists) {
                loading = true
                settings = oldValue
                loading = false
            }
        }
    }
    @Published var viewMode: AppViewMode = .inbox
    @Published var sortMode: SortMode = .nextDue
    @Published var filter: ReminderFilter = .all
    @Published var selectedListIDs: Set<UUID> = []
    @Published var currentListID: UUID?
    @Published var isCompactView = false
    @Published var searchText = ""
    @Published var receipt: TaskReceipt?
    @Published var saveError: String?
    @Published private(set) var recoveryNeeded = false
    @Published private(set) var syncLedger: SyncLedger?
    lazy var sync = SyncController(store: self)
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false

    var lastAutomationEvent: String { settings.automationLastEvent }
    var inboxCount: Int { count(.inbox) }
    var activeReminders: [Reminder] { reminders.filter(\.isOpen) }
    var calendarReminders: [Reminder] { sort(activeReminders.filter { $0.effectiveDueAt != nil }) }
    var completedReminders: [Reminder] { rows(.done) }
    var viewTitle: String { lists.first { $0.id == currentListID }?.name ?? viewMode.title }
    var hasFilters: Bool {
        !searchText.trimmed.isEmpty || filter != .all ||
            (currentListID == nil && selectedListIDs.count != lists.count)
    }

    private let storageURL: URL
    private var loading = true
    private let deliverAlerts: Bool
    private lazy var scheduler = NotificationScheduler()
    private var alertTask: Task<Void, Never>?
    private var pendingAlerts: Set<UUID> = []
    private var history: [Transaction] = []
    private var future: [Transaction] = []

    private struct Transaction {
        let label: String
        let before: [Reminder]
        let after: [Reminder]
        let focus: UUID?
    }

    init(storageURL: URL? = nil, deliverAlerts: Bool = true) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        #if os(macOS)
        let folder = Bundle.main.bundleIdentifier ?? "com.aaronmakhoffman.doitdone.mac"
        #else
        let folder = "DoIt"
        #endif
        self.storageURL = storageURL ?? support.appendingPathComponent(folder, isDirectory: true).appendingPathComponent("store.json")
        self.deliverAlerts = deliverAlerts
        load()
        if !recoveryNeeded {
            if inboxCount == 0 && count(.today) > 0 { viewMode = .today }
            refreshCount()
            queueAlerts(Set(reminders.filter { $0.effectiveDueAt != nil }.map(\.id)))
        }
    }

    func go(_ mode: AppViewMode, listID: UUID? = nil) {
        viewMode = mode
        currentListID = listID
        clearFilters()
    }

    func clearFilters() {
        searchText = ""
        filter = .all
        showAllLists()
    }

    func count(_ mode: AppViewMode) -> Int { reminders.count { $0.matches(mode) } }
    func task(_ id: UUID?) -> Reminder? { reminders.first { $0.id == id } }

    var visibleReminders: [Reminder] {
        var result = rows(viewMode)
        if let currentListID {
            result = result.filter { $0.listID == currentListID }
        } else if selectedListIDs.count != lists.count {
            result = result.filter { $0.listID.map(selectedListIDs.contains) ?? true }
        }
        switch filter {
        case .all: break
        case .hasDeadline: result = result.filter { $0.effectiveDueAt != nil }
        case .noDeadline: result = result.filter { $0.effectiveDueAt == nil }
        case .dueToday: result = result.filter { $0.effectiveDueAt.map(Calendar.current.isDateInToday) ?? false }
        case .overdue: result = result.filter { ($0.effectiveDueAt ?? .distantFuture) < .now }
        }
        let query = searchText.trimmed
        if !query.isEmpty {
            result = result.filter { item in
                [item.title, item.notes, item.origin?.searchText ?? "", listName(for: item)]
                    .contains { $0.localizedStandardContains(query) }
                || item.subtasks.contains { $0.title.localizedStandardContains(query) }
            }
        }
        return result
    }

    private func rows(_ mode: AppViewMode) -> [Reminder] {
        let rows = reminders.filter { $0.matches(mode) }
        switch mode {
        case .done: return rows.sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
        case .trash: return rows.sorted { ($0.deletedAt ?? .distantPast) > ($1.deletedAt ?? .distantPast) }
        default: return sort(rows)
        }
    }

    @discardableResult
    func capture(_ draft: CaptureDraft) -> Bool {
        guard draft.canSave else { return false }
        if task(draft.id) != nil { return true }
        let item = draft.makeTask()
        let destination = item.listID == nil ? (item.dueAt == nil ? "Inbox" : "Upcoming") : listName(for: item)
        return commit([], [item], "Saved in \(destination)", focus: item.id)
    }

    @discardableResult
    func create(_ draft: ReminderDraft) -> Bool {
        var reminder = draft.makeReminder()
        if reminder.color == .none { reminder.color = .pastelBlue }
        return create(reminder)
    }

    @discardableResult
    func create(_ reminder: Reminder) -> Bool {
        guard task(reminder.id) == nil, !reminder.title.trimmed.isEmpty else { return false }
        return commit([], [reminder], "Created reminder", focus: reminder.id)
    }

    @discardableResult
    func update(_ reminder: Reminder, applying decision: TaskDecision? = nil) -> Bool {
        guard let original = task(reminder.id), !reminder.title.trimmed.isEmpty else { return false }
        guard original.updatedAt == reminder.updatedAt else {
            saveError = "This task changed while you were editing. Reopen it to see the latest version."
            return false
        }
        if original == reminder && decision == nil { return true }
        var edited = reminder
        edited.reconcileEdit(from: original)
        if let decision {
            guard decision.allowed(for: edited) else { return false }
            edited.apply(decision)
        }
        return commit([original], [edited], decision?.receipt ?? "Updated task", focus: reminder.id)
    }

    @discardableResult
    func apply(_ action: TaskDecision, to ids: Set<UUID>, focus: UUID? = nil) -> Bool {
        let before = reminders.filter { ids.contains($0.id) }
        guard !before.isEmpty, before.count == ids.count, before.allSatisfy(action.allowed) else { return false }
        if case .file(let id?) = action, !lists.contains(where: { $0.id == id }) { return false }
        let now = Date()
        var after = before
        for i in after.indices { after[i].apply(action, now: now) }
        var message = action.receipt
        if case .file(let id?) = action, let list = lists.first(where: { $0.id == id }) { message = "Filed in \(list.name)" }
        if case .complete = action, after.count == 1, after[0].isOpen { message = "Completed · Next repeat scheduled" }
        if before.count > 1 { message += " · \(before.count) tasks" }
        return commit(before, after, message, focus: focus ?? before.first?.id)
    }

    @discardableResult func complete(_ item: Reminder) -> Bool { apply(.complete, to: [item.id]) }
    @discardableResult func delete(_ item: Reminder) -> Bool { apply(.trash, to: [item.id]) }
    @discardableResult func restore(_ item: Reminder) -> Bool { apply(.restore, to: [item.id]) }
    @discardableResult func toggleSubtask(_ child: Subtask, in item: Reminder) -> Bool {
        apply(.child(child.id), to: [item.id])
    }
    @discardableResult func snooze(_ item: Reminder, duration: TimeInterval? = nil) -> Bool {
        apply(.snooze(duration ?? item.snoozeDefault.seconds), to: [item.id])
    }

    private func commit(_ before: [Reminder], _ after: [Reminder], _ message: String, focus: UUID?) -> Bool {
        let change = Transaction(label: message, before: before, after: after, focus: focus)
        guard write(change, forward: true) else { return false }
        history.append(change)
        if history.count > 40 { history.removeFirst() }
        future.removeAll()
        canUndo = true
        canRedo = false
        receipt = TaskReceipt(message: message, focus: focus)
        return true
    }

    func undo() {
        guard let change = history.last, write(change, forward: false) else { return }
        future.append(history.removeLast())
        canUndo = !history.isEmpty
        canRedo = true
        receipt = TaskReceipt(message: "Undone · \(change.label)", focus: change.focus, showsRedo: true)
    }

    func redo() {
        guard let change = future.last, write(change, forward: true) else { return }
        history.append(future.removeLast())
        canRedo = !future.isEmpty
        canUndo = true
        receipt = TaskReceipt(message: change.label, focus: change.focus)
    }

    private func write(_ change: Transaction, forward: Bool) -> Bool {
        let affected = Set(change.after.map(\.id))
        let target = forward ? change.after : change.before
        var edits = Dictionary(uniqueKeysWithValues: target.map { ($0.id, $0) })
        var next: [Reminder] = reminders.compactMap { current in
            guard affected.contains(current.id) else { return current }
            return edits.removeValue(forKey: current.id)
        }
        next.append(contentsOf: target.filter { edits[$0.id] != nil })
        guard persist(next, lists: lists) else { return false }
        reminders = next
        sync.localChanges()
        refreshCount()
        let timed = (change.before + change.after).filter { $0.effectiveDueAt != nil }
        queueAlerts(Set(timed.map(\.id)))
        return true
    }

    func listName(for reminder: Reminder) -> String {
        guard let listID = reminder.listID else { return "No List" }
        return lists.first(where: { $0.id == listID })?.name ?? "No List"
    }

    func count(for list: TaskList) -> Int {
        activeReminders.filter { $0.listID == list.id }.count
    }

    func toggleListVisibility(_ list: TaskList) {
        if selectedListIDs.contains(list.id) {
            selectedListIDs.remove(list.id)
        } else {
            selectedListIDs.insert(list.id)
        }
    }

    func showAllLists() {
        selectedListIDs = Set(lists.map(\.id))
    }

    func hideAllLists() {
        selectedListIDs = []
    }

    /// Reconcile edits made while the network was in flight. The checkpoint and tasks are one write.
    func acceptSync(_ result: SyncLedger, sent: TaskArchive) -> Bool {
        var ledger = result
        let current = TaskArchive(lists: lists, reminders: reminders)
        var next = result.last
        if !current.sameRecords(as: sent) {
            do {
                let normalizedBase = try TaskArchive.read(sent.data())
                let normalizedCurrent = try TaskArchive.read(current.data())
                let merged = TaskArchive.merge(base: normalizedBase, local: normalizedCurrent, remote: result.last)
                next = merged.archive
                for item in merged.conflicts where !ledger.conflicts.contains(item) { ledger.conflicts.append(item) }
            } catch { return false }
        }

        let previous = Dictionary(uniqueKeysWithValues: reminders.map { ($0.id, $0) })
        let localTasks = next.reminders.map { task in
            var copy = task
            if let local = previous[task.id] {
                copy.externalCalendarEventID = local.externalCalendarEventID
                copy.calendarSyncStatus = local.calendarSyncStatus
            }
            return copy
        }
        let oldLedger = syncLedger
        syncLedger = ledger
        guard persist(localTasks, lists: next.lists) else { syncLedger = oldLedger; return false }
        let oldNormalized = (try? TaskArchive.read(current.data())) ?? current
        let byID = Dictionary(uniqueKeysWithValues: oldNormalized.reminders.map { ($0.id, $0) })
        let changed = Set(next.reminders.filter { byID[$0.id] != $0 }.map(\.id))
            .union(Set(previous.keys).subtracting(localTasks.map(\.id)))
        if !changed.isEmpty {
            // Undo may never replace a newer change received from another device.
            history.removeAll { $0.after.contains { changed.contains($0.id) } }
            future.removeAll { $0.after.contains { changed.contains($0.id) } }
            canUndo = !history.isEmpty
            canRedo = !future.isEmpty
        }
        if lists != next.lists {
            lists = next.lists
            showAllLists()
            if let currentListID, !lists.contains(where: { $0.id == currentListID }) { go(.all) }
        }
        if reminders != localTasks {
            reminders = localTasks
            refreshCount()
            queueAlerts(Set(changed.filter { previous[$0]?.effectiveDueAt != nil || task($0)?.effectiveDueAt != nil }))
        }
        return true
    }

    func resolveConflict(_ alternate: Reminder, keepCopy: Bool) {
        guard var ledger = syncLedger, ledger.conflicts.contains(alternate) else { return }
        let previous = syncLedger
        ledger.conflicts.removeAll { $0 == alternate }
        syncLedger = ledger
        if keepCopy {
            var copy = alternate
            copy.id = UUID()
            copy.title += " (copy)"
            copy.updatedAt = .now
            if copy.status == .deleted { copy.apply(.restore) }
            if !create(copy) { syncLedger = previous }
        } else if !persist(reminders, lists: lists) { syncLedger = previous }
    }

    func importNew(_ archive: TaskArchive) -> Bool {
        var merged = lists
        var links: [UUID: UUID] = [:]
        for list in archive.lists {
            if let same = merged.first(where: { $0.id == list.id || $0.name.localizedCaseInsensitiveCompare(list.name) == .orderedSame }) {
                links[list.id] = same.id
            } else {
                merged.append(list)
                links[list.id] = list.id
            }
        }
        let known = Set(reminders.map(\.id))
        let added = archive.reminders.filter { !known.contains($0.id) }.map { value in
            var item = value
            item.listID = value.listID.flatMap { links[$0] }
            return item
        }
        guard !added.isEmpty else { return true }
        let next = reminders + added
        guard persist(next, lists: merged) else { return false }
        lists = merged
        showAllLists()
        reminders = next
        sync.localChanges()
        history.append(Transaction(label: "Imported tasks", before: [], after: added, focus: added.first?.id))
        future.removeAll()
        canUndo = true
        canRedo = false
        receipt = TaskReceipt(message: "Imported \(added.count) tasks")
        refreshCount()
        queueAlerts(Set(added.filter { $0.effectiveDueAt != nil }.map(\.id)))
        return true
    }

    func setExternalWriteNote(_ note: String) {
        settings.automationLastEvent = note
    }

    func updateSettings(_ update: (inout AppSettings) -> Void) {
        var nextSettings = settings
        update(&nextSettings)
        settings = nextSettings
    }

    func rescheduleAll() {
        queueAlerts(Set(reminders.filter { $0.effectiveDueAt != nil }.map(\.id)))
    }

    func sendTestNotification() async -> Bool {
        await scheduler.scheduleTestNotification()
    }

    private func sort(_ reminders: [Reminder]) -> [Reminder] {
        reminders.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned {
                return lhs.isPinned && !rhs.isPinned
            }

            switch sortMode {
            case .newest:
                return lhs.createdAt > rhs.createdAt
            case .nextDue, .earliestDeadline:
                switch (lhs.effectiveDueAt, rhs.effectiveDueAt) {
                case (.some(let leftDate), .some(let rightDate)):
                    return leftDate < rightDate
                case (.some, .none):
                    return true
                case (.none, .some):
                    return false
                case (.none, .none):
                    return lhs.createdAt > rhs.createdAt
                }
            }
        }
    }

    /// Serialize the cancel/add pair. If a task changes while authorization is pending,
    /// re-read its latest value on the next pass instead of restoring an obsolete request.
    private func queueAlerts(_ ids: Set<UUID>) {
        guard deliverAlerts, !ids.isEmpty else { return }
        pendingAlerts.formUnion(ids)
        guard alertTask == nil else { return }
        alertTask = Task { [weak self] in
            guard let self else { return }
            while let id = self.pendingAlerts.popFirst() {
                if let item = self.task(id) {
                    await self.scheduler.schedule(reminder: item, settings: self.settings)
                } else {
                    await self.scheduler.cancel(reminderID: id)
                }
            }
            self.alertTask = nil
        }
    }

    @discardableResult
    func drainCaptures(from queue: any CaptureTransferring = CaptureQueue()) -> Int {
        guard !recoveryNeeded else { return 0 }
        var pending: [CaptureDraft] = []
        do {
            for (id, data) in try queue.pending() {
                guard let draft = try? JSONDecoder().decode(CaptureDraft.self, from: data),
                      draft.canSave, draft.id == id else {
                    saveError = "A shared task couldn’t be read. It’s still in the queue for the next launch."
                    continue
                }
                pending.append(draft)
            }
            let incoming = pending.filter { task($0.id) == nil }.sorted { $0.createdAt < $1.createdAt }.map { $0.makeTask() }
            if !incoming.isEmpty {
                let message = incoming.count == 1 ? "Shared to Inbox" : "\(incoming.count) shared to Inbox"
                guard commit([], incoming, message, focus: incoming.last?.id) else { return 0 }
            }
            // Never remove a pending item before the local transaction is durable.
            for draft in pending { try queue.acknowledge(draft.id) }
            return incoming.count
        } catch {
            saveError = "Couldn’t finish the share handoff. Do It Done will retry when you return."
            return 0
        }
    }

    private func refreshCount() {
        #if os(iOS) && !CORE_TESTS
        guard deliverAlerts, let defaults = UserDefaults(suiteName: CaptureQueue.groupID) else { return }
        if defaults.object(forKey: CaptureQueue.countKey) as? Int != inboxCount {
            defaults.set(inboxCount, forKey: CaptureQueue.countKey)
            WidgetCenter.shared.reloadTimelines(ofKind: "DoItDoneWidget")
        }
        #endif
    }

    private func accountURL(_ subject: String) -> URL {
        storageURL.deletingLastPathComponent()
            .appendingPathComponent("account-" + SyncTransport.digest(subject) + ".json")
    }

    /// Save the current account privately before switching to an empty local workspace.
    /// A failed write leaves the active workspace untouched.
    @discardableResult
    func closeAccount() -> Bool {
        guard let subject = settings.appleUserIdentifier?.nonEmpty, !recoveryNeeded else { return false }
        do {
            let account = StoreSnapshot(version: 3, reminders: reminders, lists: lists, settings: settings, syncLedger: syncLedger)
            try writeSnapshot(account, to: accountURL(subject))
            var local = AppSettings()
            local.appearance = settings.appearance
            local.use24HourClock = settings.use24HourClock
            local.notificationsEnabled = settings.notificationsEnabled
            local.automationLastEvent = "Signed out"
            try replaceWorkspace(StoreSnapshot(version: 3, reminders: [], lists: Self.starterLists, settings: local))
            return true
        } catch {
            saveError = "Couldn’t save your account safely. You’re still signed in."
            return false
        }
    }

    func openAccount(subject: String, name: String?, email: String?, identity: String) -> Bool {
        guard !subject.isEmpty, !recoveryNeeded,
              settings.appleUserIdentifier == nil || settings.appleUserIdentifier == subject else { return false }
        do {
            var next = StoreSnapshot(version: 3, reminders: reminders, lists: lists, settings: settings, syncLedger: syncLedger)
            if settings.appleUserIdentifier == nil {
                let url = accountURL(subject)
                do {
                    var previous = try Self.decodeSnapshot(Data(contentsOf: url))
                    guard previous.settings.appleUserIdentifier == subject else { throw MirrorError.changed }
                    let active = TaskArchive(lists: lists, reminders: reminders)
                    let saved = TaskArchive(lists: previous.lists, reminders: previous.reminders)
                    let merged = TaskArchive.merge(base: nil, local: active, remote: saved)
                    guard merged.conflicts.isEmpty else { throw MirrorError.changed }
                    let existing = Dictionary(uniqueKeysWithValues: previous.reminders.map { ($0.id, $0) })
                    previous.reminders = merged.archive.reminders.map { existing[$0.id] ?? $0 }
                    previous.lists = merged.archive.lists
                    next = previous
                } catch CocoaError.fileReadNoSuchFile { /* First sign-in on this device. */ }
            }
            if let ledger = next.syncLedger, ledger.identity != identity { throw MirrorError.changed }
            next.settings.appleUserIdentifier = subject
            if let name { next.settings.appleAccountName = name }
            if let email { next.settings.appleAccountEmail = email }
            next.settings.automationLastEvent = "Signed in with Apple"
            try replaceWorkspace(next)
            return true
        } catch {
            saveError = (error as? MirrorError)?.localizedDescription ?? "Couldn’t open the saved account. Your local tasks haven’t changed."
            return false
        }
    }

    private func replaceWorkspace(_ snapshot: StoreSnapshot) throws {
        try writeSnapshot(snapshot, to: storageURL)
        let timed = (reminders + snapshot.reminders).filter { $0.effectiveDueAt != nil }
        loading = true
        settings = snapshot.settings
        reminders = snapshot.reminders
        lists = snapshot.lists
        syncLedger = snapshot.syncLedger
        loading = false
        history.removeAll()
        future.removeAll()
        canUndo = false
        canRedo = false
        saveError = nil
        receipt = nil
        go(.inbox)
        refreshCount()
        queueAlerts(Set(timed.map(\.id)))
    }

    private func writeSnapshot(_ snapshot: StoreSnapshot, to url: URL) throws {
        let data = try JSONEncoder.doItEncoder.encode(snapshot)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: [.atomic])
        #endif
    }

    private static func decodeSnapshot(_ data: Data) throws -> StoreSnapshot {
        let snapshot = try JSONDecoder.doItDecoder.decode(StoreSnapshot.self, from: data)
        guard (snapshot.version ?? 1) <= 3, Set(snapshot.reminders.map(\.id)).count == snapshot.reminders.count,
              Set(snapshot.lists.map(\.id)).count == snapshot.lists.count else { throw CocoaError(.fileReadCorruptFile) }
        return snapshot
    }


    private func persist(_ next: [Reminder], lists: [TaskList]) -> Bool {
        guard !recoveryNeeded else {
            saveError = "Your data is unavailable. Unlock this device and reopen Do It Done to retry."
            return false
        }
        do {
            let snapshot = StoreSnapshot(version: 3, reminders: next, lists: lists, settings: settings, syncLedger: syncLedger)
            try writeSnapshot(snapshot, to: storageURL)
            return true
        } catch {
            saveError = "Couldn’t save your changes. Check free space and try again."
            return false
        }
    }

    func retryLoading() {
        guard recoveryNeeded else { return }
        recoveryNeeded = false
        saveError = nil
        load()
        if !recoveryNeeded {
            refreshCount()
            rescheduleAll()
        }
    }

    private func load() {
        loading = true
        defer { loading = false }
        let manager = FileManager.default
        do {
            try manager.createDirectory(at: storageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data: Data
            do { data = try Data(contentsOf: storageURL) }
            catch CocoaError.fileReadNoSuchFile {
                lists = Self.starterLists
                showAllLists()
                guard persist([], lists: lists) else { throw CocoaError(.fileWriteUnknown) }
                return
            }
            let snapshot = try Self.decodeSnapshot(data)
            if (snapshot.version ?? 1) < 2 {
                let backup = storageURL.deletingLastPathComponent().appendingPathComponent("store-before-inbox.json")
                if !manager.fileExists(atPath: backup.path) { try manager.copyItem(at: storageURL, to: backup) }
            }
            reminders = snapshot.reminders
            lists = snapshot.lists
            settings = snapshot.settings
            syncLedger = snapshot.syncLedger
            showAllLists()
        } catch {
            recoveryNeeded = true
            saveError = "Your task file couldn’t be opened. The original is untouched. Retry after unlocking or freeing space."
        }
    }

    private static var starterLists: [TaskList] {
        [
            TaskList(id: UUID(uuidString: "99E14725-A262-4B8D-BD46-5F5D0758D251")!, name: "Personal", subtitle: "Personal plans", symbolName: "person.fill", color: .pastelYellow, sortPosition: 0),
            TaskList(id: UUID(uuidString: "99E14725-A262-4B8D-BD46-5F5D0758D252")!, name: "Work", subtitle: "Work items", symbolName: "briefcase.fill", color: .pastelBlue, sortPosition: 1),
            TaskList(id: UUID(uuidString: "99E14725-A262-4B8D-BD46-5F5D0758D253")!, name: "Health", subtitle: "Health routines", symbolName: "heart.fill", color: .pastelGreen, sortPosition: 2)
        ]
    }
}

private struct StoreSnapshot: Codable {
    var version: Int?
    var reminders: [Reminder]
    var lists: [TaskList]
    var settings: AppSettings
    var syncLedger: SyncLedger?
}

private extension JSONEncoder {
    static var doItEncoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}

private extension JSONDecoder {
    static var doItDecoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
