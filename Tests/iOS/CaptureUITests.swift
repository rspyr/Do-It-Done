import XCTest

final class CaptureUITests: XCTestCase {
    @MainActor
    func testInboxCaptureRelaunchAndUndo() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--route", "inbox"]
        app.launch()
        let capture = app.buttons["quick-capture"]
        XCTAssertTrue(capture.waitForExistence(timeout: 8))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        let title = "Check Orchid \(UUID().uuidString.prefix(6))"
        capture.tap()
        let field = app.descendants(matching: .any).matching(identifier: "capture-title").firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let panel = XCTAttachment(screenshot: app.screenshot())
        panel.name = "Quick Capture"
        panel.lifetime = .keepAlways
        add(panel)
        field.tap()
        field.typeText(title)
        app.buttons["save-capture"].tap()
        let row = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        let match = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(match.waitForExistence(timeout: 5) || row.exists)
        app.terminate()
        app.launch()
        let complete = app.buttons["Complete \(title)"]
        XCTAssertTrue(complete.waitForExistence(timeout: 8))
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "Inbox after relaunch"
        image.lifetime = .keepAlways
        add(image)
        complete.tap()
        let undo = app.buttons["Undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 4))
        XCTAssertFalse(complete.exists)
        undo.tap()
        XCTAssertTrue(complete.waitForExistence(timeout: 4))
        app.buttons["Select tasks"].tap()
        app.buttons["Select \(title)"].tap()
        app.buttons["Pin"].firstMatch.tap()
        XCTAssertTrue(complete.waitForNonExistence(timeout: 4))
        let pinned = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pinned'")).firstMatch
        XCTAssertTrue(pinned.waitForExistence(timeout: 3))
        pinned.tap()
        XCTAssertTrue(complete.waitForExistence(timeout: 3))
    }
}
