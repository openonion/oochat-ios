import XCTest

final class OOChatIOSUITests: XCTestCase {
    @MainActor
    func testAddAgentValidationAndSettings() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Your agents"].waitForExistence(timeout: 10))
        app.buttons["Add agent"].tap()
        let address = app.textFields["agentAddress"]
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        address.tap(); address.typeText("invalid")
        app.buttons["Connect"].tap()
        XCTAssertTrue(app.staticTexts["Enter a valid 0x address with 64 hexadecimal characters."].exists)
        app.buttons["Cancel"].tap()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Appearance"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Add agent"].waitForExistence(timeout: 5))
    }
}
