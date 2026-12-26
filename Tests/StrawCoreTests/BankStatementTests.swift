import XCTest
@testable import StrawCore

final class BankStatementTests: XCTestCase {
    private let table = [
        ["交易明細查詢"],
        ["交易日期", "摘要", "支出金額", "存入金額", "餘額"],
        ["115/12/01", "跨行提款", "1,000", "", "9,000"],
        ["115/12/01", "跨行提款", "1,000", "", "8,000"],
        ["115/12/02", "薪資", "", "30,000.00", "38,000"],
        ["115/12/03", "簽帳扣 金融卡", "250", "", "37,750"],
        ["115/12/03", "簽章金融卡交易", "250", "", "37,750"],
        ["合計", "", "2,250", "30,000", ""],
    ]

    func testParsesColumnsAndSkipsDoubleDebit() {
        let rows = BankRow.huaNan(tables: [[["帳號", "幣別"], ["1234", "TWD"]], table])
        XCTAssertEqual(rows.map(\.dayKey), ["2026-12-01", "2026-12-01", "2026-12-02", "2026-12-03"])
        XCTAssertEqual(rows.map(\.amountMinor), [-100000, -100000, 3000000, -25000])
        XCTAssertEqual(Set(rows.map(\.id)).count, 4)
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

    func testLayoutHidesContents() {
        let report = BankRow.layout(tables: [[["交易日期", "戶名王小明的帳本紀錄"], ["115/12/01", "王小明 12345"]]])
        XCTAssertTrue(report.contains("交易日期"))
        XCTAssertFalse(report.contains("王"))
        XCTAssertFalse(report.contains("12345"))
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
