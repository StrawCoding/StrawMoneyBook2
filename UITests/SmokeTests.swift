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

    /// Editing a shared pool must show what was saved.
    func testPoolKeepsItsValuesWhenEdited() {
        let app = XCUIApplication()
        app.launchArguments += ["-language", "zh"]
        app.launch()
        if app.buttons["下一步"].waitForExistence(timeout: 10) {
            app.buttons["下一步"].tap()
            app.buttons["開始使用"].tap()
            app.buttons["先開始使用"].tap()
        }
        app.tabBars.buttons["功能"].tap()
        app.buttons["預算"].tap()
        app.buttons["新增共享額度池"].tap()
        let name = app.textFields["名稱"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("pool")
        let amount = app.textFields["pool-amount"]
        amount.tap()
        amount.typeText("500")
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "午餐")).firstMatch.tap()
        app.buttons["儲存"].tap()
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "pool")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()
        XCTAssertTrue(app.navigationBars["額度池詳情"].waitForExistence(timeout: 5))
        app.buttons["編輯"].tap()
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        XCTAssertEqual(amount.value as? String, "500.00")
        XCTAssertTrue(app.images["pool-picked"].exists)
    }
}
