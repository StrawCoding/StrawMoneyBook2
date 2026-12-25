import XCTest

/// Smoke test: the three main tabs exist and the floating add button opens the add sheet.
final class SmokeTests: XCTestCase {

    func testTabsAndAddSheet() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.tabBars.buttons["首頁"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.tabBars.buttons["帳戶"].exists)
        XCTAssertTrue(app.tabBars.buttons["分類"].exists)
        XCTAssertTrue(app.tabBars.buttons["設定"].exists)

        app.buttons["新增交易"].tap()
        XCTAssertTrue(app.navigationBars["新增交易"].waitForExistence(timeout: 5))
        app.buttons["取消"].tap()
        XCTAssertTrue(app.tabBars.buttons["首頁"].waitForExistence(timeout: 5))
    }
}
