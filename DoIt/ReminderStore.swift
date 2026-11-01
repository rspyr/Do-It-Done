import Foundation
import Combine

@MainActor
final class ReminderStore: ObservableObject {
    @Published var reminders: [Reminder] = []
    @Published var lists: [TaskList] = []
    @Published var settings = AppSettings() {
        didSet { save() }
    }
    @Published var viewMode: AppViewMode = .today
    @Published var sortMode: SortMode = .nextDue
    @Published var filter: ReminderFilter = .all
    @Published var selectedListIDs: Set<UUID> = []
    @Published var isCompactView = false
    @Published var searchText = ""
    var lastAutomationEvent: String {
        settings.automationLastEvent
    }

    private let scheduler = NotificationScheduler()
    private let storageURL: URL

    init() {
        let supportURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let appURL = supportURL.appendingPathComponent("DoIt", isDirectory: true)
        try? FileManager.default.createDirectory(at: appURL, withIntermediateDirectories: true)
        storageURL = appURL.appendingPathComponent("store.json")
        load()
        scheduleAllActiveReminders()
    }

    var activeReminders: [Reminder] {
        reminders.filter { $0.status != .deleted && $0.status != .completed }
    }

    var visibleReminders: [Reminder] {
        var result = activeReminders

        if !selectedListIDs.isEmpty {
            result = result.filter { reminder in
                guard let listID = reminder.listID else { return true }
                return selectedListIDs.contains(listID)
            }
        }

        switch viewMode {
        case .today:
            result = result.filter { reminder in
                guard let dueAt = reminder.effectiveDueAt else { return true }
                return Calendar.current.isDateInToday(dueAt) || dueAt < Date()
            }
        case .upcoming:
            result = result.filter { reminder in
                guard let dueAt = reminder.effectiveDueAt else { return true }
                return dueAt >= Calendar.current.startOfDay(for: Date())
            }
        }

        switch filter {
        case .all:
            break
        case .hasDeadline:
            result = result.filter { $0.effectiveDueAt != nil }
        case .noDeadline:
            result = result.filter { $0.effectiveDueAt == nil }
        case .dueToday:
            result = result.filter { reminder in
                guard let dueAt = reminder.effectiveDueAt else { return false }
                return Calendar.current.isDateInToday(dueAt)
            }
        case .overdue:
            result = result.filter { reminder in
                guard let dueAt = reminder.effectiveDueAt else { return false }
                return dueAt < Date()
            }
        }

        if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let needle = searchText.localizedLowercase
            result = result.filter { reminder in
                reminder.title.localizedLowercase.contains(needle)
                || reminder.notes.localizedLowercase.contains(needle)
                || reminder.subtasks.contains { $0.title.localizedLowercase.contains(needle) }
                || listName(for: reminder).localizedLowercase.contains(needle)
            }
        }

        return sort(result)
    }

    var calendarReminders: [Reminder] {
        sort(activeReminders.filter { $0.effectiveDueAt != nil })
    }

    var completedReminders: [Reminder] {
        reminders.filter { $0.status == .completed }.sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
    }

    func create(_ draft: ReminderDraft) {
        var reminder = draft.makeReminder()
        if reminder.color == .none {
            reminder.color = .pastelBlue
        }
        reminders.append(reminder)
        saveAndReschedule(reminder)
    }

    func create(_ reminder: Reminder) {
        reminders.append(reminder)
        saveAndReschedule(reminder)
    }

    func update(_ reminder: Reminder) {
        guard let index = reminders.firstIndex(where: { $0.id == reminder.id }) else { return }
        var updated = reminder
        updated.updatedAt = Date()
        reminders[index] = updated
        saveAndReschedule(updated)
    }

    func complete(_ reminder: Reminder) {
        guard let index = reminders.firstIndex(where: { $0.id == reminder.id }) else { return }
        var updated = reminders[index]
        if updated.repeatRule.isRepeating, let dueAt = updated.dueAt, let nextDate = updated.repeatRule.nextDate(after: dueAt) {
            updated.dueAt = nextDate
            updated.snoozedUntil = nil
            updated.subtasks = updated.subtasks.map { subtask in
                var reset = subtask
                reset.isCompleted = false
                reset.completedAt = nil
                return reset
            }
        } else {
            updated.status = .completed
            updated.completedAt = Date()
            updated.subtasks = updated.subtasks.map { subtask in
                var completed = subtask
                completed.isCompleted = true
                completed.completedAt = completed.completedAt ?? Date()
                return completed
            }
        }
        updated.updatedAt = Date()
        reminders[index] = updated
        saveAndReschedule(updated)
    }

    func toggleSubtask(_ subtask: Subtask, in reminder: Reminder) {
        guard let reminderIndex = reminders.firstIndex(where: { $0.id == reminder.id }) else { return }
        guard let subtaskIndex = reminders[reminderIndex].subtasks.firstIndex(where: { $0.id == subtask.id }) else { return }

        reminders[reminderIndex].subtasks[subtaskIndex].isCompleted.toggle()
        reminders[reminderIndex].subtasks[subtaskIndex].completedAt = reminders[reminderIndex].subtasks[subtaskIndex].isCompleted ? Date() : nil
        reminders[reminderIndex].updatedAt = Date()

        let shouldCompleteParent = !reminders[reminderIndex].subtasks.isEmpty
            && reminders[reminderIndex].subtasks.allSatisfy(\.isCompleted)
        let updated = reminders[reminderIndex]
        saveAndReschedule(updated)

        if shouldCompleteParent {
            complete(updated)
        }
    }

    func snooze(_ reminder: Reminder, duration: TimeInterval? = nil) {
        guard let index = reminders.firstIndex(where: { $0.id == reminder.id }) else { return }
        let delay = duration ?? reminder.snoozeDefault.seconds
        guard delay > 0 else { return }
        reminders[index].status = .snoozed
        reminders[index].snoozedUntil = Date().addingTimeInterval(delay)
        reminders[index].updatedAt = Date()
        saveAndReschedule(reminders[index])
    }

    func delete(_ reminder: Reminder) {
        guard let index = reminders.firstIndex(where: { $0.id == reminder.id }) else { return }
        reminders[index].status = .deleted
        reminders[index].deletedAt = Date()
        reminders[index].updatedAt = Date()
        let id = reminders[index].id
        save()
        Task {
            await scheduler.cancel(reminderID: id)
        }
    }

    func restore(_ reminder: Reminder) {
        guard let index = reminders.firstIndex(where: { $0.id == reminder.id }) else { return }
        reminders[index].status = .active
        reminders[index].deletedAt = nil
        reminders[index].updatedAt = Date()
        saveAndReschedule(reminders[index])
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

    func setExternalWriteNote(_ note: String) {
        settings.automationLastEvent = note
    }

    func updateSettings(_ update: (inout AppSettings) -> Void) {
        var nextSettings = settings
        update(&nextSettings)
        settings = nextSettings
    }

    func rescheduleAll() {
        save()
        scheduleAllActiveReminders()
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

    private func saveAndReschedule(_ reminder: Reminder) {
        save()
        schedule(reminder)
    }

    private func schedule(_ reminder: Reminder) {
        let settingsSnapshot = settings
        Task {
            await scheduler.schedule(reminder: reminder, settings: settingsSnapshot)
        }
    }

    private func scheduleAllActiveReminders() {
        let remindersSnapshot = activeReminders
        let settingsSnapshot = settings
        Task {
            for reminder in remindersSnapshot {
                await scheduler.schedule(reminder: reminder, settings: settingsSnapshot)
            }
        }
    }

    private func save() {
        let snapshot = StoreSnapshot(reminders: reminders, lists: lists, settings: settings)
        do {
            let data = try JSONEncoder.doItEncoder.encode(snapshot)
            try data.write(to: storageURL, options: [.atomic])
        } catch {
            print("Failed to save Do It Done store: \(error)")
        }
    }

    private func load() {
        do {
            let data = try Data(contentsOf: storageURL)
            let snapshot = try JSONDecoder.doItDecoder.decode(StoreSnapshot.self, from: data)
            reminders = snapshot.reminders
            lists = snapshot.lists
            settings = snapshot.settings
        } catch {
            seed()
            save()
        }

        if selectedListIDs.isEmpty {
            selectedListIDs = Set(lists.map(\.id))
        }
    }

    private func seed() {
        let personal = TaskList(name: "Personal", subtitle: "Personal plans", symbolName: "person.fill", color: .pastelYellow, sortPosition: 0)
        let work = TaskList(name: "Work", subtitle: "Work items", symbolName: "briefcase.fill", color: .pastelBlue, sortPosition: 1)
        let health = TaskList(name: "Health", subtitle: "Health routines", symbolName: "heart.fill", color: .pastelGreen, sortPosition: 2)
        lists = [personal, work, health]
        selectedListIDs = Set(lists.map(\.id))

        let drinkWater = Reminder(
            title: "Drink Water",
            listID: health.id,
            dueAt: Calendar.current.date(byAdding: .day, value: 1, to: Date()).flatMap {
                Calendar.current.date(bySettingHour: 9, minute: 15, second: 0, of: $0)
            },
            repeatRule: .daily,
            color: .pastelBlue
        )

        var morningRoutine = Reminder(
            title: "Morning Routine",
            notes: "Do it all!",
            listID: health.id,
            dueAt: Date().addingTimeInterval(3 * 60),
            color: .pastelPink,
            isUrgent: true,
            snoozeDefault: .oneHour,
            followUps: [
                AlertStage(kind: .followUp, offsetSeconds: 15 * 60, delivery: .notification, isEnabled: true),
                AlertStage(kind: .followUp, offsetSeconds: 75 * 60, delivery: .notification, isEnabled: true)
            ]
        )
        let routineSteps = ["Brush teeth", "Waterpik", "Tongue scrape", "Mouthwash", "Wash face", "Toner", "Moisturizer"]
        morningRoutine.subtasks = routineSteps.enumerated().map { index, title in
            Subtask(title: title, sortPosition: index)
        }

        reminders = [morningRoutine, drinkWater]
    }
}

private struct StoreSnapshot: Codable {
    var reminders: [Reminder]
    var lists: [TaskList]
    var settings: AppSettings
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
