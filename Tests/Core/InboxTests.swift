import XCTest

@MainActor
final class InboxTests: XCTestCase {
    private func freshFile() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root.appendingPathComponent("store.json")
    }

    private func open(_ file: URL) -> ReminderStore {
        ReminderStore(storageURL: file, deliverAlerts: false)
    }

    func testCaptureSeparatesUnscheduledWorkAndKeepsNormalDefault() async throws {
        let file = try freshFile()
        let store = open(file)
        let draft = CaptureDraft(title: "Check action", origin: TaskOrigin(app: "TextEdit", label: "Orchid.txt", quote: "Clipped label"))
        XCTAssertTrue(store.capture(draft))
        XCTAssertTrue(store.capture(draft))
        XCTAssertEqual(store.inboxCount, 1)
        XCTAssertNil(store.task(draft.id)?.effectiveDueAt)
        XCTAssertEqual(store.visibleReminders.map(\.id), [draft.id])
        store.go(.today)
        XCTAssertEqual(store.visibleReminders, [])
        store.go(.upcoming)
        XCTAssertTrue(store.visibleReminders.isEmpty)
        let kept = open(file)
        XCTAssertEqual(kept.task(draft.id)?.origin?.quote, "Clipped label")
        XCTAssertTrue(kept.create(ReminderDraft(title: "Ordinary")))
        XCTAssertEqual(kept.calendarReminders.count, 1)
        XCTAssertEqual(kept.inboxCount, 1)
        XCTAssertTrue(kept.create(Reminder(title: "Old style")))
        kept.go(.today)
        XCTAssertTrue(kept.visibleReminders.contains { $0.title == "Old style" })
    }

    func testPinUndoFileAndSearch() async throws {
        let file = try freshFile()
        let store = open(file)
        let draft = CaptureDraft(title: "Design review", origin: TaskOrigin(app: "Dia", quote: "Orchid"))
        store.capture(draft)
        let ids: Set<UUID> = [draft.id]
        store.apply(.pin(true), to: ids)
        XCTAssertEqual(store.inboxCount, 0)
        XCTAssertEqual(store.count(.pinned), 1)
        store.apply(.pin(false), to: ids)
        XCTAssertEqual(store.inboxCount, 1)
        store.apply(.later, to: ids)
        store.apply(.pin(true), to: ids)
        store.apply(.pin(false), to: ids)
        XCTAssertEqual(store.count(.later), 1)
        store.apply(.inbox, to: ids)
        store.apply(.pin(true), to: ids)
        let work = try XCTUnwrap(store.lists.first?.id)
        store.apply(.file(work), to: ids)
        store.apply(.pin(false), to: ids)
        XCTAssertEqual(store.inboxCount, 0)
        store.go(.all, listID: work)
        store.searchText = "orchid"
        XCTAssertEqual(store.visibleReminders.map(\.id), [draft.id])
        XCTAssertEqual(open(file).task(draft.id)?.listID, work)
    }

    func testScheduleAndSnoozeProtectTime() async throws {
        let store = open(try freshFile())
        let draft = CaptureDraft(title: "Deadline")
        let ids: Set<UUID> = [draft.id]
        store.capture(draft)
        store.apply(.schedule(.now.addingTimeInterval(-100)), to: ids)
        XCTAssertFalse(store.apply(.later, to: ids))
        store.apply(.inbox, to: ids)
        XCTAssertEqual(store.count(.today), 1)
        XCTAssertEqual(store.count(.inbox), 1)
        store.apply(.snooze(3600), to: ids)
        XCTAssertEqual(store.task(draft.id)?.status, .snoozed)
        store.apply(.trash, to: ids)
        store.apply(.restore, to: ids)
        XCTAssertEqual(store.task(draft.id)?.status, .snoozed)
        XCTAssertEqual(store.task(draft.id)?.reviewState, .inbox)
    }

    func testBatchIsAtomicWithRecurringSubtasksAndUndoRedo() async throws {
        let file = try freshFile()
        let store = open(file)
        let date = Date().addingTimeInterval(600)
        let child = Subtask(title: "Final step")
        let item = Reminder(title: "Routine", dueAt: date, repeatRule: .daily, status: .snoozed,
                            snoozedUntil: date.addingTimeInterval(200),
                            subtasks: [Subtask(title: "One", isCompleted: true), child])
        let second = CaptureDraft(title: "Two")
        store.create(item)
        store.capture(second)
        let before = store.reminders
        store.toggleSubtask(child, in: item)
        XCTAssertTrue(store.task(item.id)!.subtasks.allSatisfy { !$0.isCompleted })
        XCTAssertEqual(store.task(item.id)?.status, .active)
        XCTAssertEqual(store.task(item.id)?.dueAt, item.repeatRule.nextDate(after: date))
        store.undo()
        XCTAssertEqual(before, store.reminders)
        let ids: Set<UUID> = [item.id, second.id]
        XCTAssertFalse(store.apply(.later, to: ids))
        XCTAssertEqual(before, store.reminders)
        store.apply(.complete, to: ids)
        XCTAssertEqual(store.count(.done), 1)
        XCTAssertEqual(store.task(item.id)?.dueAt, item.repeatRule.nextDate(after: date))
        store.undo()
        XCTAssertEqual(store.reminders, before)
        store.apply(.trash, to: ids)
        XCTAssertEqual(store.count(.trash), 2)
        store.undo()
        XCTAssertEqual(store.reminders, before)
        store.redo()
        XCTAssertEqual(open(file).count(.trash), 2)
        store.undo()
        XCTAssertEqual(store.receipt?.showsRedo, true)
        store.apply(.later, to: [second.id])
        XCTAssertFalse(store.canRedo)
    }

    func testFilteredBatchAndStaleEdit() async throws {
        let store = open(try freshFile())
        for title in ["Red A", "Blue", "Red B"] { store.capture(CaptureDraft(title: title)) }
        store.go(.inbox)
        store.searchText = "Red"
        let visible = store.visibleReminders
        let ids = Set(visible.map(\.id))
        store.apply(.complete, to: ids)
        XCTAssertEqual(store.inboxCount, 1)
        XCTAssertTrue(store.visibleReminders.isEmpty)
        XCTAssertFalse(store.update(visible[0]))
        store.undo()
        XCTAssertEqual(store.visibleReminders, visible)
    }

    func testOldFileMigratesAndCorruptFileIsNeverOverwritten() async throws {
        let file = try freshFile()
        let original = open(file)
        original.create(Reminder(title: "Existing", isPinned: true))
        var data = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        data.removeValue(forKey: "version")
        let legacy = try JSONSerialization.data(withJSONObject: data)
        try legacy.write(to: file)
        let upgraded = open(file)
        XCTAssertEqual(upgraded.viewMode, .today)
        XCTAssertEqual(upgraded.visibleReminders.count, 1)
        XCTAssertNil(upgraded.reminders[0].reviewState)
        upgraded.capture(CaptureDraft(title: "New"))
        XCTAssertEqual(try Data(contentsOf: file.deletingLastPathComponent().appendingPathComponent("store-before-inbox.json")), legacy)
        let invalid = Data("{malformed".utf8)
        try invalid.write(to: file)
        let broken = open(file)
        XCTAssertTrue(broken.recoveryNeeded)
        XCTAssertFalse(broken.capture(CaptureDraft(title: "Retry")))
        broken.settings.hapticsEnabled = false
        XCTAssertEqual(try Data(contentsOf: file), invalid)
        try legacy.write(to: file)
        broken.retryLoading()
        XCTAssertFalse(broken.recoveryNeeded)
        XCTAssertEqual(broken.reminders.count, 1)
    }

    func testSaveFailureKeepsDraftAndHistory() async throws {
        let file = try freshFile()
        let store = open(file)
        let draft = CaptureDraft(title: "Undelivered")
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        XCTAssertFalse(store.capture(draft))
        XCTAssertNotNil(store.saveError)
        XCTAssertNil(store.receipt)
        XCTAssertFalse(store.canUndo)
        XCTAssertEqual(store.inboxCount, 0)
        try FileManager.default.removeItem(at: file)
        XCTAssertTrue(store.capture(draft))
        XCTAssertEqual(open(file).inboxCount, 1)
    }

    func testPrivacyAndSourceRemoval() async throws {
        XCTAssertNil(TaskOrigin.webURL("file:///Applications/Dia.app"))
        XCTAssertNil(TaskOrigin.webURL("javascript:alert(1)"))
        XCTAssertNil(TaskOrigin.webURL("https://name:password@site.example"))
        let reference = TaskOrigin(app: "Dia", address: "https://example.org/path?v=video&token=secret#fragment", quote: "Hello")
        XCTAssertEqual(reference.address, "https://example.org/path?v=video")
        var draft = CaptureDraft(title: "A", origin: reference, addedLink: "file:///x")
        XCTAssertFalse(draft.canSave)
        draft.removeSource()
        XCTAssertNil(draft.makeTask().origin)
        XCTAssertTrue(draft.canSave)
        XCTAssertNil(CaptureDraft().origin)
    }

    func testShareSurvivesFailedAcknowledgementAndRepeatedLaunch() async throws {
        let file = try freshFile()
        let queue = FakeQueue()
        let first = CaptureDraft(title: "One action", origin: TaskOrigin(app: "Share Sheet", address: "https://example.org"))
        let second = CaptureDraft(title: "Another action", origin: first.origin)
        for draft in [first, second] { queue.values[draft.id] = try JSONEncoder().encode(draft) }
        queue.interrupt = true
        let store = open(file)
        store.drainCaptures(from: queue)
        XCTAssertEqual(store.inboxCount, 2)
        XCTAssertEqual(queue.values.count, 2)
        queue.interrupt = false
        let next = open(file)
        XCTAssertEqual(next.drainCaptures(from: queue), 0)
        XCTAssertEqual(queue.values.count, 0)
        XCTAssertEqual(open(file).inboxCount, 2)
    }
}

private final class FakeQueue: CaptureTransferring {
    var interrupt = false
    var values: [UUID: Data] = [:]
    func pending() throws -> [UUID: Data] { values }
    func acknowledge(_ id: UUID) throws {
        if interrupt { throw CocoaError(.fileWriteUnknown) }
        values.removeValue(forKey: id)
    }
}
