import XCTest

/// What VoiceOver says for key controls, checked on screen-gallery scenes.
final class AccessibilityUITests: XCTestCase {
    @MainActor
    func testTransportButtonsSayWhatTheyDo() {
        let app = XCUIApplication()
        app.launchArguments = ["--gallery", "now-playing-transport"]
        app.launch()
        for label in ["Previous", "Back 15 seconds", "Pause", "Forward 15 seconds", "Next"] {
            XCTAssertTrue(app.buttons[label].waitForExistence(timeout: 30), label)
        }
    }

    @MainActor
    func testPlayerCardSaysItsStateAndWhatItPlays() {
        let app = XCUIApplication()
        app.launchArguments = ["--gallery", "home"]
        app.launch()
        let card = app.buttons["Living Room"]
        XCTAssertTrue(card.waitForExistence(timeout: 30))
        XCTAssertTrue((card.value as? String)?.hasPrefix("Playing, ") == true)
    }
}
