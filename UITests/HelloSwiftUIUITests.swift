import XCTest

final class HelloSwiftUIUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testTapButtonIncrementsLabel() {
        let app = XCUIApplication()
        app.launch()

        let greeting = app.staticTexts["greetingTitle"]
        XCTAssertTrue(greeting.waitForExistence(timeout: 10))
        XCTAssertEqual(greeting.label, "Hello from Windows")

        let button = app.buttons["tapButton"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        XCTAssertEqual(button.label, "Tapped 0 times")

        button.tap()
        XCTAssertEqual(button.label, "Tapped 1 times")
    }
}
