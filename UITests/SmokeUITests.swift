import XCTest

final class SmokeUITests: XCTestCase {
    @MainActor
    func testColdLaunchShowsSetup() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitest-reset"]
        app.launch()
        XCTAssertTrue(
            app.staticTexts["Music Assistant"].waitForExistence(timeout: 30)
        )
    }
}
