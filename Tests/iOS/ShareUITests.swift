import XCTest

final class ShareUITests: XCTestCase {
    @MainActor
    func testShareLinkToInbox() throws { try checkShare(selection: false) }

    @MainActor
    func testShareTextToInbox() throws { try checkShare(selection: true) }

    @MainActor
    private func checkShare(selection: Bool) throws {
        guard ProcessInfo.processInfo.environment["DOIT_SHARE_FIXTURE"] == "1" else {
            throw XCTSkip("Install the isolated share host before running this test.")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--route", "inbox"]
        app.launch()
        XCTAssertTrue(app.buttons["quick-capture"].waitForExistence(timeout: 8))
        let host = XCUIApplication(bundleIdentifier: "com.aaronmakhoffman.doitdone.sharefixture")
        host.launch()
        let link = host.buttons[selection ? "Share selection" : "Share link"]
        XCTAssertTrue(link.waitForExistence(timeout: 6))
        link.tap()
        let share = host.descendants(matching: .any).matching(NSPredicate(format: "label == 'Do It Done'")).firstMatch
        if !share.waitForExistence(timeout: 4) {
            let more = host.buttons["More"].firstMatch
            if more.waitForExistence(timeout: 2) { more.tap() }
        }
        guard share.waitForExistence(timeout: 4) else {
            XCTFail("Share extension was not offered")
            return
        }
        share.tap()
        let field = host.descendants(matching: .any)["share-title"]
        guard field.waitForExistence(timeout: 6) else {
            XCTFail("Waiting for extension title")
            return
        }
        let title = (selection ? "Check quote " : "Review orchid ") + " \(UUID().uuidString.prefix(6))"
        if selection {
            XCTAssertTrue(host.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Orchid leaf detail")).firstMatch.waitForExistence(timeout: 4))
        }
        field.tap()
        field.typeText(title)
        XCTAssertTrue(host.buttons["Remove source"].waitForExistence(timeout: 4))
        let shot = XCTAttachment(screenshot: host.screenshot())
        shot.name = selection ? "Share extension with text" : "Share extension with link"
        shot.lifetime = .keepAlways
        add(shot)
        host.buttons["save-share"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        app.activate()
        let saved = app.buttons["Complete \(title)"]
        XCTAssertTrue(saved.waitForExistence(timeout: 6))
        app.terminate()
        app.launch()
        XCTAssertTrue(saved.waitForExistence(timeout: 6))
        XCTAssertEqual(app.buttons.matching(identifier: "Complete \(title)").count, 1)
    }
}
