import XCTest
import CryptoKit

@MainActor
final class SyncTests: XCTestCase {
    private func key(_ value: UInt8 = 5) -> PairingKey {
        PairingKey("did1." + Data(repeating: value, count: 32).base64EncodedString())!
    }

    private func archive(_ items: [Reminder]) -> TaskArchive { TaskArchive(lists: [], reminders: items) }

    func testEncryptionAuthenticationAndPrivacy() async throws {
        let origin = TaskOrigin(app: "Dia", address: "https://example.org/review?access_token=private", quote: "Orchid quote")
        var item = CaptureDraft(title: "Personal title", origin: origin).makeTask()
        item.externalCalendarEventID = "private-calendar-id"
        let records = archive([item])
        let raw = String(decoding: try records.data(), as: UTF8.self)
        XCTAssertFalse(raw.contains("private"))
        XCTAssertFalse(raw.contains("apiToken"))
        let sealed = try key().seal(records, revision: 8)
        XCTAssertFalse(sealed.contains("Orchid"))
        XCTAssertFalse(sealed.contains("Personal"))
        let wrapped = MirrorEnvelope(revision: 8, sealed: sealed)
        XCTAssertEqual(try key().open(wrapped).reminders.first?.title, item.title)
        XCTAssertThrowsError(try key(8).open(wrapped))
        XCTAssertThrowsError(try key().open(MirrorEnvelope(revision: 7, sealed: sealed)))
        XCTAssertThrowsError(try key().open(MirrorEnvelope(revision: 8, sealed: "bad")))
        XCTAssertNil(PairingKey("invalid"))
        XCTAssertNotEqual(key().authorization, key().text)
    }

    func testIndependentChangesMergeWithoutClockOrdering() async throws {
        let a = CaptureDraft(title: "First").makeTask()
        let b = CaptureDraft(title: "Second").makeTask()
        var editedA = a
        editedA.apply(.pin(true))
        var editedB = b
        editedB.apply(.later)
        let result = TaskArchive.merge(base: archive([a,b]), local: archive([editedA,b]), remote: archive([a,editedB]))
        XCTAssertEqual(result.archive.reminders, [editedA, editedB])
        XCTAssertTrue(result.conflicts.isEmpty)
    }

    func testDeletionWinsConflictAndExplicitRestoreWorks() async throws {
        let item = CaptureDraft(title: "Edit me").makeTask()
        var deleted = item
        deleted.apply(.trash)
        var edited = item
        edited.title = "Offline version"
        edited.updatedAt = .distantFuture
        for (a, b) in [(deleted, edited), (edited, deleted)] {
            let result = TaskArchive.merge(base: archive([item]), local: archive([a]), remote: archive([b]))
            XCTAssertEqual(result.archive.reminders, [deleted])
            XCTAssertEqual(result.conflicts, [edited])
        }
        var restored = deleted
        restored.apply(.restore)
        let reopened = TaskArchive.merge(base: archive([deleted]), local: archive([restored]), remote: archive([deleted]))
        XCTAssertEqual(reopened.archive.reminders, [restored])
        let undone = TaskArchive.merge(base: archive([item]), local: archive([]), remote: archive([item]))
        XCTAssertEqual(undone.archive.reminders.first?.status, .deleted)
    }

    func testUndoAfterUploadAndInFlightChangesSurviveRelaunch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("test.json")
        let store = ReminderStore(storageURL: file, deliverAlerts: false)
        let a = CaptureDraft(title: "One")
        let b = CaptureDraft(title: "Two")
        store.capture(a)
        let request = TaskArchive(lists: store.lists, reminders: store.reminders)
        let sent = try TaskArchive.read(request.data())
        let response = SyncLedger(identity: key().identity, revision: 1, last: sent)
        store.capture(b)
        XCTAssertTrue(store.acceptSync(response, sent: request))
        let relaunched = ReminderStore(storageURL: file, deliverAlerts: false)
        XCTAssertEqual(relaunched.inboxCount, 2)
        XCTAssertEqual(relaunched.syncLedger?.revision, 1)
        XCTAssertEqual(relaunched.syncLedger?.last.reminders.count, 1)
        store.undo()
        XCTAssertNil(store.task(b.id))
        XCTAssertNotNil(store.task(a.id))
    }

    func testTransferAddsOnlyNewTasksAndSkipsSettings() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let store = ReminderStore(storageURL: file, deliverAlerts: false)
        let task = CaptureDraft(title: "Imported").makeTask()
        let fileData = try archive([task]).data()
        let imported = try TaskArchive.read(fileData)
        XCTAssertTrue(store.importNew(imported))
        store.apply(.later, to: [task.id])
        XCTAssertTrue(store.importNew(imported))
        XCTAssertEqual(store.reminders.count, 1)
        XCTAssertEqual(store.count(.later), 1)
        XCTAssertFalse(String(decoding: fileData, as: UTF8.self).contains(store.settings.apiToken))
        XCTAssertThrowsError(try TaskArchive.read(archive([task,task]).data()))
    }

    func testSyncThroughIsolatedAPI() async throws {
        guard let server = ProcessInfo.processInfo.environment["DOIT_TEST_API"],
              let url = URL(string: server), url.host == "127.0.0.1"
        else { throw XCTSkip("Set DOIT_TEST_API to a disposable local device-sync endpoint.") }
        let transport = SyncTransport(endpoint: url)
        let a = CaptureDraft(title: "Synthetic phone").makeTask()
        let b = CaptureDraft(title: "Synthetic Mac").makeTask()
        let first = try await transport.reconcile(archive([a]), ledger: nil, key: key())
        XCTAssertEqual(first.revision, 1)
        let second = try await transport.reconcile(archive([b]), ledger: nil, key: key())
        XCTAssertEqual(second.last.reminders.count, 2)
        let again = try await transport.reconcile(first.last, ledger: first, key: key())
        XCTAssertEqual(again.revision, 2)
        XCTAssertEqual(again.last.reminders.count, 2)
        var phone = again.last
        phone.reminders[0].apply(.trash)
        let deletion = try await transport.reconcile(phone, ledger: again, key: key())
        var mac = second.last
        mac.reminders[0].notes = "An offline note"
        let resolved = try await transport.reconcile(mac, ledger: second, key: key())
        XCTAssertEqual(resolved.last.reminders.first?.status, .deleted)
        XCTAssertEqual(resolved.conflicts.first?.notes, "An offline note")
        XCTAssertEqual(deletion.revision, resolved.revision)
        do {
            _ = try await transport.request(key(6))
            XCTFail("Unexpected access")
        } catch MirrorError.access { }
    }
}
