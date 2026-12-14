import XCTest

@MainActor
final class AccountTests: XCTestCase {
    func testAccountChangeNeverMergesOtherUsersOrUndoHistory() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("store.json")
        let first = ReminderStore(storageURL: file, deliverAlerts: false)
        let a = CaptureDraft(title: "First participant’s task")
        first.capture(a)
        XCTAssertTrue(first.openAccount(subject: "first", name: "One", email: "a@example.invalid", identity: "first-key"))
        let records = TaskArchive(lists: first.lists, reminders: first.reminders)
        XCTAssertTrue(first.acceptSync(SyncLedger(identity: "first-key", revision: 1, last: records), sent: records))
        let privateToken = first.settings.apiToken
        first.apply(.pin(true), to: [a.id])
        XCTAssertFalse(first.openAccount(subject: "second", name: nil, email: nil, identity: "other-key"))
        XCTAssertTrue(first.closeAccount())
        XCTAssertNil(first.settings.appleUserIdentifier)
        XCTAssertTrue(first.reminders.isEmpty)
        XCTAssertNil(first.syncLedger)
        XCTAssertFalse(first.canUndo)
        XCTAssertNotEqual(first.settings.apiToken, privateToken)

        let second = ReminderStore(storageURL: file, deliverAlerts: false)
        XCTAssertTrue(second.openAccount(subject: "second", name: nil, email: nil, identity: "other-key"))
        let b = CaptureDraft(title: "Second participant’s task")
        second.capture(b)
        XCTAssertNil(second.task(a.id))
        XCTAssertTrue(second.closeAccount())
        let offline = CaptureDraft(title: "A new local capture")
        second.capture(offline)
        XCTAssertFalse(second.openAccount(subject: "first", name: nil, email: nil, identity: "other-key"))
        XCTAssertEqual(second.reminders.map(\.id), [offline.id])
        XCTAssertTrue(second.openAccount(subject: "first", name: nil, email: nil, identity: "first-key"))
        let reopened = ReminderStore(storageURL: file, deliverAlerts: false)
        XCTAssertNil(reopened.task(b.id))
        XCTAssertNotNil(reopened.task(offline.id))
        XCTAssertEqual(reopened.task(a.id)?.isPinned, true)
        XCTAssertEqual(reopened.settings.apiToken, privateToken)
        XCTAssertEqual(reopened.settings.appleAccountName, "One")
        XCTAssertEqual(reopened.syncLedger?.revision, 1)
        XCTAssertFalse(reopened.canUndo)
    }

    func testPrivateLinkCanBindOnceAndAccountLinksRequireSameUser() async throws {
        let raw = Data(repeating: 7, count: 32).base64EncodedString()
        let proof = String(repeating: "e", count: 64)
        let signed = try XCTUnwrap(PairingKey("did2." + raw + "." + proof))
        let personal = try XCTUnwrap(PairingKey("did1." + raw))
        XCTAssertNotEqual(signed.text, personal.text)
        XCTAssertEqual(signed.authorization, personal.authorization + "." + proof)
        XCTAssertEqual(PairingKey(signed.text), signed)
        XCTAssertNil(PairingKey("did2." + raw))
        XCTAssertNil(PairingKey("did2." + raw + "." + String(repeating: "z", count: 64)))
        let first = SyncRelay.Link(account: nil, key: personal.text)
        XCTAssertEqual(first.matching("alice"), personal)
        let bound = SyncRelay.Link(account: "alice", key: personal.text)
        XCTAssertNil(bound.matching("bob"))
        let authenticated = SyncRelay.Link(account: "alice", key: signed.text)
        XCTAssertNil(authenticated.matching("bob"))
        XCTAssertEqual(authenticated.matching("alice"), signed)
        XCTAssertEqual(authenticated.matching(nil), signed)
        XCTAssertNil(SyncRelay.Link(account: nil, key: signed.text).matching("bob"))
    }

    func testWebCaptureSuggestsPageForLongTextAndExplainsIncludedSelection() async {
        let quote = String(repeating: "example", count: 30) + "\u{FFFC}"
        let context = TaskOrigin(app: "Dia", label: "Orchid study", address: "https://example.org", quote: quote)
        XCTAssertEqual(CaptureDraft(origin: context).suggestedTitle, "Orchid study")
        XCTAssertFalse(context.quote!.contains("\u{FFFC}"))
        XCTAssertEqual(context.quality, "Link and selection")
        XCTAssertEqual(TaskOrigin(app: "Preview", label: "Example.pdf", quote: "Hello").quality, "Selected text")
    }
}
