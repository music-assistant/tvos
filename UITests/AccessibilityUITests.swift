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
        XCTAssertTrue(app.buttons["Search"].exists)
    }

    @MainActor
    func testHomeOffersNoSearchToAGuest() {
        let app = XCUIApplication()
        app.launchArguments = ["--gallery", "home-guest"]
        app.launch()
        XCTAssertTrue(app.buttons["Living Room"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["Search"].exists)
    }

    @MainActor
    func testSearchResultSaysItsArtistsKindAndPlayback() {
        let app = XCUIApplication()
        app.launchArguments = ["--gallery", "search-cannot-play"]
        app.launch()
        let player = app.buttons["Player for search results"]
        XCTAssertTrue(player.waitForExistence(timeout: 30))
        XCTAssertEqual(player.value as? String, "Living Room, This device")
        XCTAssertEqual(
            app.buttons["Night Transit"].firstMatch.value as? String,
            "Can’t play this, Aurora Vale, Track"
        )
        XCTAssertEqual(app.buttons["The Night Owls"].value as? String, "Artist")
    }
}
