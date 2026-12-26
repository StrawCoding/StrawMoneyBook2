import XCTest
@testable import StrawCore

final class ImportChoiceTests: XCTestCase {
    func testWhatTheUserChoseWins() throws {
        var b = LedgerBook()
        let ledger = try b.addLedger(name: "個人").id
        let account = try b.addAccount(ledgerId: ledger, name: "華南", openingMinor: 0).id
        let food = try b.addCategory(ledgerId: ledger, name: "飲食", kind: .expense).id
        let other = try b.addCategory(ledgerId: ledger, name: "其他", kind: .expense).id
        let rows = BankRow.huaNan(tables: [[
            ["交易日期", "摘要", "支出金額"],
            ["115/12/01", "麥當勞", "110"],
            ["115/12/02", "麥當勞", "90"],
        ]])
        XCTAssertEqual(b.bankChoices(rows, ledgerId: ledger, accountId: account)[rows[0].id]?.categoryId, food)
        try b.importBankRows(rows, ledgerId: ledger, accountId: account,
                             choices: [rows[0].id: ImportChoice(categoryId: other, reimbursable: true)],
                             skip: [rows[1].id])
        XCTAssertEqual(b.transactions.map(\.categoryId), [other])
        XCTAssertEqual(b.transactions.first?.isReimbursable, true)
    }

    func testAnInvoiceNeedsNoCategory() throws {
        var b = LedgerBook()
        let ledger = try b.addLedger(name: "個人").id
        let account = try b.addAccount(ledgerId: ledger, name: "現金", openingMinor: 0).id
        let invoice = EInvoice(number: "AB12345678", amount: 50, dayKey: "2026-12-01", merchant: "某某商行")
        _ = try b.importInvoices([invoice], ledgerId: ledger, accountId: account, categoryId: "")
        XCTAssertEqual(b.transactions.map(\.categoryId), [""])
    }
}
