import XCTest

final class SmokeTests: XCTestCase {
    func testTabsAndQuickAdd() {
        let app = XCUIApplication()
        // The labels below are the Chinese ones, whatever the simulator language is.
        app.launchArguments += ["-language", "zh"]
        app.launch()
        // A fresh install goes through the welcome steps and the intro first.
        if app.buttons["下一步"].waitForExistence(timeout: 10) {
            app.buttons["下一步"].tap()
            app.buttons["開始使用"].tap()
            app.buttons["先開始使用"].tap()
        }
        for tab in ["首頁", "分析", "資產", "功能", "設定"] {
            XCTAssertTrue(app.tabBars.buttons[tab].waitForExistence(timeout: 10), tab)
        }
        app.buttons["home-fab"].tap()
        XCTAssertTrue(app.navigationBars["快速新增"].waitForExistence(timeout: 5))
        for key in ["1", "2", "0", "+", "3", "5"] { app.buttons["key-\(key)"].tap() }
        XCTAssertEqual(app.staticTexts["amount-display"].label, "120+35")
        app.buttons["取消"].tap()
        XCTAssertTrue(app.buttons["home-fab"].waitForExistence(timeout: 5))
    }
}
