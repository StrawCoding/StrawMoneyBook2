import XCTest
@testable import StrawCore

final class BankStatementTests: XCTestCase {
    private let table = [
        ["交易明細查詢"],
        ["交易日期", "摘要", "支出金額", "存入金額", "餘額"],
        ["115/12/01", "跨行提款", "1,000", "", "9,000"],
        ["115/12/01", "跨行提款", "1,000", "", "8,000"],
        ["115/12/02", "薪資", "", "30,000.00", "38,000"],
        ["115/12/03", "簽帳扣", "250", "", "37,750"],
        ["115/12/03", "簽章金融卡交易", "250", "", "37,750"],
        ["合計", "", "2,250", "30,000", ""],
    ]

    func testParsesColumns() {
        let rows = BankRow.huaNan(tables: [[["帳號", "幣別"], ["1234", "TWD"]], table])
        XCTAssertEqual(rows.map(\.dayKey), ["2026-12-01", "2026-12-01", "2026-12-02", "2026-12-03", "2026-12-03"])
        XCTAssertEqual(rows.map(\.amountMinor), [-100000, -100000, 3000000, -25000, -25000])
        XCTAssertEqual(Set(rows.map(\.id)).count, 5)
        XCTAssertEqual(rows, BankRow.huaNan(tables: [table]))
    }

    func testSplitHeaderAndCompactDate() {
        let rows = BankRow.huaNan(tables: [[
            ["帳務日", "摘要", "金額", "金額"],
            ["帳務日", "摘要", "支出", "存入"],
            ["1151201", "提款", "500", ""],
        ]])
        XCTAssertEqual(rows.map(\.dayKey), ["2026-12-01"])
        XCTAssertEqual(rows.map(\.amountMinor), [-50000])
    }

    func testImportRulesPickCategory() throws {
        var b = LedgerBook()
        let ledger = try b.addLedger(name: "個人").id
        let account = try b.addAccount(ledgerId: ledger, name: "華南", openingMinor: 0).id
        let lunch = try b.addCategory(ledgerId: ledger, name: "午餐", kind: .expense).id
        let other = try b.addCategory(ledgerId: ledger, name: "超商", kind: .expense).id
        // 2026-12-01 was a Tuesday.
        try b.saveImportRule(ImportRule(ledgerId: ledger, keyword: "超商", maxMinor: 20000, fromTime: "11:00",
                                        toTime: "14:00", weekdays: [2], categoryId: lunch))
        try b.saveImportRule(ImportRule(ledgerId: ledger, keyword: "超商", categoryId: other))
        let rows = BankRow.huaNan(tables: [[
            ["交易日期", "交易時間", "摘要", "支出金額"],
            ["115/12/01", "12:05:33", "超商消費", "90"],
            ["115/12/01", "18:00", "超商消費", "90"],
            ["115/12/02", "", "超商消費", "90"],
        ]])
        XCTAssertEqual(rows.map(\.time), ["12:05", "18:00", nil])
        try b.importBankRows(rows, ledgerId: ledger, accountId: account)
        XCTAssertEqual(b.transactions.map(\.categoryId), [lunch, other, other])
    }

    func testRevokedRowsStayOutUntilRestored() throws {
        var b = LedgerBook()
        let ledger = try b.addLedger(name: "個人").id
        let account = try b.addAccount(ledgerId: ledger, name: "華南", openingMinor: 0).id
        let rows = BankRow.huaNan(tables: [table])
        try b.importBankRows(rows, ledgerId: ledger, accountId: account, batch: "one")
        XCTAssertEqual(b.importLog?.count, 4)
        let first = try XCTUnwrap(b.importLog?.first?.id)
        try b.revokeImports(ids: [first])
        XCTAssertEqual(b.transactions.count, 3)
        XCTAssertEqual(try b.importBankRows(rows, ledgerId: ledger, accountId: account), 0)
        try b.restoreImports(ids: [first])
        XCTAssertEqual(b.transactions.count, 4)
    }

    func testModelLearnsFromEarlierEntries() throws {
        var b = LedgerBook()
        let ledger = try b.addLedger(name: "個人").id
        let account = try b.addAccount(ledgerId: ledger, name: "華南", openingMinor: 0).id
        let food = try b.addCategory(ledgerId: ledger, name: "餐飲", kind: .expense).id
        let ride = try b.addCategory(ledgerId: ledger, name: "交通", kind: .expense).id
        for (note, category, amount) in [("麥當勞大溪店", food, -12000), ("麥當勞中壢店", food, -9000),
                                         ("台鐵車票", ride, -4000), ("台鐵加值", ride, -50000)] {
            b.append(Transaction(id: note, ledgerId: ledger, accountId: account, categoryId: category, kind: .expense,
                                 amountMinor: MinorAmount(amount), dayKey: "2026-11-02", note: note))
        }
        let rows = BankRow.huaNan(tables: [[
            ["交易日期", "摘要", "支出金額"],
            ["115/12/01", "麥當勞桃園店", "110"],
            ["115/12/01", "台鐵自動加值", "500"],
            ["115/12/01", "XYZ", "77"],
        ]])
        try b.importBankRows(rows, ledgerId: ledger, accountId: account)
        XCTAssertEqual(b.transactions.suffix(3).map(\.categoryId), [food, ride, ""])
    }

    func testShippedModelWorksBeforeAnyHistory() throws {
        var b = LedgerBook()
        let ledger = try b.addLedger(name: "個人").id
        let account = try b.addAccount(ledgerId: ledger, name: "華南", openingMinor: 0).id
        let food = try b.addCategory(ledgerId: ledger, name: "飲食", kind: .expense).id
        let ride = try b.addCategory(ledgerId: ledger, name: "交通", kind: .expense).id
        _ = try b.addCategory(ledgerId: ledger, name: "購物", kind: .expense)
        let rows = BankRow.huaNan(tables: [[
            ["交易日期", "摘要", "支出金額"],
            ["115/12/01", "麥當勞大溪店", "110"],
            ["115/12/01", "台鐵自動加值", "500"],
            ["115/12/01", "大溪某某商行", "77"],
        ]])
        try b.importBankRows(rows, ledgerId: ledger, accountId: account)
        XCTAssertEqual(b.transactions.map(\.categoryId), [food, ride, ""])
    }

    func testDebitCardPurchaseIsBookedOnceWhenTheCardIsUsed() throws {
        var b = LedgerBook()
        let ledger = try b.addLedger(name: "個人").id
        let account = try b.addAccount(ledgerId: ledger, name: "華南", openingMinor: 0).id
        func rows(_ lines: [[String]]) -> [BankRow] {
            BankRow.huaNan(tables: [[["交易日期", "摘要", "支出金額", "備註"]] + lines])
        }
        let swipe = ["115/12/03", "簽帳扣", "250", "金融卡交易立即扣款"]
        let record = ["115/12/05", "簽章金融卡交易", "250", ""]
        // Only the advance so far: it is the expense.
        XCTAssertEqual(try b.importBankRows(rows([swipe]), ledgerId: ledger, accountId: account), 1)
        XCTAssertEqual(b.transactions.map(\.dayKey), ["2026-12-03"])
        // The card record arrives later, with or without the advance still on the page.
        XCTAssertEqual(b.newBankRows(rows([record]), accountId: account), [])
        XCTAssertEqual(b.newBankRows(rows([swipe, record]), accountId: account), [])
        // Two purchases of one amount and one record: only the advances are booked.
        let twice = rows([swipe, swipe, record])
        XCTAssertEqual(b.newBankRows(twice, accountId: account).map(\.summary), ["簽帳扣"])
    }

    func testAdvanceOfAnAlreadyBookedCardRecordIsNotBookedAgain() throws {
        var b = LedgerBook()
        let ledger = try b.addLedger(name: "個人").id
        let account = try b.addAccount(ledgerId: ledger, name: "華南", openingMinor: 0).id
        let header = ["交易日期", "摘要", "支出金額"]
        let record = ["115/12/05", "簽章金融卡交易", "250"]
        try b.importBankRows(BankRow.huaNan(tables: [[header, record]]), ledgerId: ledger, accountId: account)
        let both = BankRow.huaNan(tables: [[header, ["115/12/03", "簽帳扣", "250"], record]])
        XCTAssertEqual(b.newBankRows(both, accountId: account), [])
    }

    func testAccountRecordAndStatementOfOnePurchaseAreBookedOnce() throws {
        var b = LedgerBook()
        let ledger = try b.addLedger(name: "個人").id
        let account = try b.addAccount(ledgerId: ledger, name: "華南", openingMinor: 0).id
        let header = ["No.", "消費日", "入帳日", "消費明細", "新臺幣金額"]
        let card = BankRow.huaNan(tables: [[header, ["", "12/16", "12/16", "退款予某人", "320"],
                                            ["1", "12/02", "12/08", "某超商", "250"]]],
                                  today: CivilDate(year: 2026, month: 12, day: 27))
        XCTAssertEqual(card.map(\.summary), ["刷卡 某超商"])
        let page = ["交易日期", "摘要", "支出金額"]
        let advance = ["115/12/02", "簽帳扣", "250"], record = ["115/12/08", "簽章金融卡交易", "250"]
        for lines in [[advance, record], [record]] {
            let account_ = BankRow.huaNan(tables: [[page] + lines])
            XCTAssertEqual(b.newBankRows(account_ + card, accountId: account).count, 1)
        }
        // Without a 簽帳扣 line the statement's day, when the card was used, is kept.
        let posted = BankRow.huaNan(tables: [[page, record]])
        XCTAssertEqual(b.newBankRows(posted + card, accountId: account).map(\.dayKey), ["2026-12-02"])
        try b.importBankRows(posted, ledgerId: ledger, accountId: account)
        XCTAssertEqual(b.newBankRows(card, accountId: account), [])
    }

    func testTheStatementDayWinsOverTheAccountPage() throws {
        var b = LedgerBook()
        let ledger = try b.addLedger(name: "個人").id
        let account = try b.addAccount(ledgerId: ledger, name: "華南", openingMinor: 0).id
        let advance = BankRow.huaNan(tables: [[["帳務日", "摘要", "支出金額"], ["115/12/07", "簽帳扣", "250"]]])
        let card = BankRow.huaNan(tables: [[["No.", "消費日", "消費明細", "新臺幣金額"], ["1", "12/05", "某超商", "250"]]],
                                  today: CivilDate(year: 2026, month: 12, day: 27))
        // Both still waiting: the statement's line is the one kept.
        XCTAssertEqual(b.newBankRows(advance + card, accountId: account).map(\.summary), ["刷卡 某超商"])
        // Booked from the account page first: the entry moves to the swipe day, nothing is added.
        try b.importBankRows(advance, ledgerId: ledger, accountId: account)
        XCTAssertEqual(try b.importBankRows(card, ledgerId: ledger, accountId: account), 0)
        XCTAssertEqual(b.transactions.map(\.dayKey), ["2026-12-05"])
    }

    func testAdvanceIsDatedWhenTheCardWasUsed() {
        let header = ["帳務日", "交易時間", "摘要", "支出金額"]
        let rows = BankRow.huaNan(tables: [[header, ["115/12/07", "115/12/05 13:20:00", "簽帳扣", "250"]]])
        XCTAssertEqual(rows.map(\.dayKey), ["2026-12-05"])
        XCTAssertEqual(rows.map(\.time), ["13:20"])
        let booked = BankRow.huaNan(tables: [[["帳務日", "摘要", "支出金額"], ["115/12/07", "簽帳扣", "250"]]])
        XCTAssertEqual(rows.map(\.id), booked.map(\.id))
    }

    func testLayoutHidesContents() {
        let report = BankRow.layout(tables: [[["交易日期", "戶名王小明的帳本紀錄"], ["115/12/01", "王小明 12345"]]])
        XCTAssertTrue(report.contains("交易日期"))
        XCTAssertFalse(report.contains("王"))
        XCTAssertFalse(report.contains("12345"))
    }

    /// The bank's outer table holds the whole page in one cell, which starts with a column name.
    func testLayoutHidesAnInnerTableReadAsOneCell() {
        let report = BankRow.layout(tables: [[
            ["帳號(單選)123456789012 日期今日", "存款人代號（王小明）"],
            ["交易日期(由小到大排序)交易時間餘額0115/12/2611:42:321,891.00網路轉王小明", "支出"],
        ]])
        XCTAssertTrue(report.contains("帳號(字字)9999"))
        for secret in ["王", "1234", "1,891", "0115", "11:42", "網路轉"] { XCTAssertFalse(report.contains(secret), secret) }
    }

    func testCardStatementAndAccountAdvanceAreBookedOnce() throws {
        let card = [
            ["帳單結帳日：", "帳單結帳日："],
            ["序號.", "消費日", "入帳日", "消費明細", "消費明細", "國別", "幣別", "外幣金額", "新臺幣金額", "卡號"],
            ["", "", "", "上期應繳金額", "上期應繳金額", "", "", "", "-", ""],
            ["1", "115/12/02", "115/12/04", "某超商", "某超商", "TW", "TWD", "", "250", "1234"],
            ["2", "12/20", "12/22", "某書店", "某書店", "TW", "TWD", "", "1,200", "1234"],
            ["3", "115/12/10", "115/12/10", "自動扣繳", "自動扣繳", "", "", "", "1,450-", ""],
        ]
        let rows = BankRow.huaNan(tables: [card], today: CivilDate(year: 2026, month: 12, day: 27))
        XCTAssertEqual(rows.map(\.dayKey), ["2026-12-02", "2026-12-20"])
        XCTAssertEqual(rows.map(\.amountMinor), [-25000, -120000])
        XCTAssertEqual(rows.map(\.summary), ["刷卡 某超商", "刷卡 某書店"])

        let account = BankRow.huaNan(tables: [[["帳務日", "摘要", "支出"], ["115/12/03", "簽帳扣", "250"]]])
        // Account first, card page second.
        var b = LedgerBook()
        var ledger = try b.addLedger(name: "個人").id
        var id = try b.addAccount(ledgerId: ledger, name: "華南", openingMinor: 0).id
        try b.importBankRows(account, ledgerId: ledger, accountId: id)
        XCTAssertEqual(b.newBankRows(rows, accountId: id).map(\.summary), ["刷卡 某書店"])
        // Card page first, account second.
        b = LedgerBook()
        ledger = try b.addLedger(name: "個人").id
        id = try b.addAccount(ledgerId: ledger, name: "華南", openingMinor: 0).id
        try b.importBankRows(rows, ledgerId: ledger, accountId: id)
        XCTAssertEqual(b.newBankRows(account, accountId: id), [])
    }

    func testLayoutShowsStatementTablesBeforeMenus() {
        let menu = [["", "年費"], ["", "帳單"]]
        let card = [["消費日", "入帳日", "特店名稱", "消費金額(新臺幣)"], ["115/12/01", "115/12/03", "某某超商店", "250"]]
        let report = BankRow.layout(tables: Array(repeating: menu, count: 30) + [card])
        XCTAssertTrue(report.hasPrefix("表格 31 個；#30 2列 [消費日|入帳日|特店名稱|消費金額(字字字)]"))
        XCTAssertFalse(report.contains("某"))
        XCTAssertFalse(report.contains("250"))
    }

    func testImportAddsOnlyWhatTheAccountLacks() throws {
        var b = LedgerBook()
        let ledger = try b.addLedger(name: "個人").id
        let account = try b.addAccount(ledgerId: ledger, name: "華南", openingMinor: 0).id
        let rows = BankRow.huaNan(tables: [table])
        // One withdrawal was typed by hand, so only its twin is new.
        b.append(Transaction(id: "hand", ledgerId: ledger, accountId: account, categoryId: "", kind: .expense,
                             amountMinor: -100000, dayKey: "2026-12-01", note: "領錢"))
        XCTAssertEqual(try b.importBankRows(rows, ledgerId: ledger, accountId: account), 3)
        XCTAssertEqual(try b.importBankRows(rows, ledgerId: ledger, accountId: account), 0)
        XCTAssertEqual(b.transactions.count, 4)
        XCTAssertEqual(b.balance(accountId: account), 3000000 - 100000 * 2 - 25000)
    }
}
