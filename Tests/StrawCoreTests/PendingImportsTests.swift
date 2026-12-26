import XCTest
@testable import StrawCore

final class PendingImportsTests: XCTestCase {
    func testHoldsEachLineOnceUntilBookedOrDiscarded() throws {
        var b = LedgerBook()
        let ledger = try b.addLedger(name: "個人").id
        let account = try b.addAccount(ledgerId: ledger, name: "華南", openingMinor: 0).id
        let rows = BankRow.huaNan(tables: [[
            ["交易日期", "摘要", "支出金額"],
            ["115/12/01", "甲", "110"],
            ["115/12/02", "乙", "90"],
        ]])
        var pending = PendingImports()
        pending.add(rows, accountId: account, book: b)
        pending.add(rows, accountId: account, book: b)
        pending.add([EInvoice(number: "AB12345678", amount: 50, dayKey: "2026-12-01", merchant: "店")], book: b)
        XCTAssertEqual(pending.count, 3)
        try b.importBankRows([rows[0]], ledgerId: ledger, accountId: account)
        pending.prune(book: b)
        XCTAssertEqual(pending.bank.map(\.row.summary), ["乙"])
        pending.discard(bank: [pending.bank[0].id], invoices: ["AB12345678"])
        XCTAssertEqual(pending.count, 0)
    }
}
