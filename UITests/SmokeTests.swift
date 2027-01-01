import XCTest

final class SmokeTests: XCTestCase {
    /// The labels in these tests are the Chinese ones, whatever the simulator language is.
    /// A fresh install goes through the welcome steps and the intro first.
    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-language", "zh"]
        app.launch()
        if app.buttons["下一步"].waitForExistence(timeout: 10) {
            keep("welcome-1", app)
            app.buttons["下一步"].tap()
            keep("welcome-2", app)
            app.buttons["開始使用"].tap()
            keep("intro", app)
            for _ in 0..<3 { app.buttons["下一步"].tap() }
            app.buttons["暫不開啟"].tap()
            keep("intro-ready", app)
            app.buttons["intro-start"].tap()
            keep("paywall", app)
            app.buttons["paywall-close"].tap()
        }
        return app
    }

    func testTabsAndQuickAdd() {
        let app = launchApp()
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

    /// Users reported the category page hanging now and then.
    func testCategoryManagementStaysResponsive() {
        let app = launchApp()
        let settings = app.tabBars.buttons["設定"]
        XCTAssertTrue(settings.waitForExistence(timeout: 30))
        settings.tap()
        for _ in 0..<5 {
            app.buttons["分類管理"].firstMatch.tap()
            XCTAssertTrue(app.navigationBars["分類"].waitForExistence(timeout: 10))
            app.buttons["新增分類"].firstMatch.tap()
            XCTAssertTrue(app.buttons["取消"].waitForExistence(timeout: 10))
            app.buttons["選擇圖示"].firstMatch.tap()
            XCTAssertTrue(app.navigationBars["選擇圖示"].waitForExistence(timeout: 10))
            app.navigationBars["選擇圖示"].buttons.firstMatch.tap()
            app.buttons["取消"].firstMatch.tap()
            app.navigationBars["分類"].buttons.firstMatch.tap()
        }
    }

    /// Editing a shared pool must show what was saved.
    func testPoolKeepsItsValuesWhenEdited() {
        let app = launchApp()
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
        app.buttons["pool-categories"].tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "午餐")).firstMatch.tap()
        app.navigationBars["共用的分類"].buttons.firstMatch.tap()
        app.buttons["儲存"].tap()
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "pool")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()
        XCTAssertTrue(app.navigationBars["額度池詳情"].waitForExistence(timeout: 5))
        app.buttons["編輯"].tap()
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        XCTAssertEqual(amount.value as? String, "500")
        XCTAssertTrue(app.textFields.matching(NSPredicate(format: "identifier BEGINSWITH %@", "pool-child-")).firstMatch.exists)
    }

    /// A sheet with a manual item can be created and exported; the screenshots are kept by CI.
    func testClaimSheetAndPDF() {
        let app = launchApp()
        app.tabBars.buttons["功能"].tap()
        app.buttons["請款單"].tap()
        app.buttons["claim-create"].tap()
        let title = app.textFields["claim-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("March")
        keep("claim-step1", app)
        app.buttons["claim-next"].tap()
        app.buttons["claim-add-item"].tap()
        let amount = app.textFields["claim-item-amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        app.segmentedControls.buttons["代收"].tap()
        amount.tap()
        amount.typeText("1234")
        app.buttons["claim-item-done"].tap()
        keep("claim-step2", app)
        app.buttons["claim-next"].tap()
        app.buttons["儲存"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "March")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        keep("claim-list", app)
        row.tap()
        XCTAssertTrue(app.navigationBars["請款單明細"].waitForExistence(timeout: 5))
        keep("claim-detail", app)
        app.buttons["claim-export"].tap()
        XCTAssertTrue(app.navigationBars["匯出"].waitForExistence(timeout: 10))
        sleep(2)
        keep("claim-pdf", app)
    }

    private func keep(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
