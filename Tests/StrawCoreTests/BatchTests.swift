import XCTest
@testable import StrawCore

final class BatchTests: XCTestCase {
    func testBatchEditGroupRenameAndDraftClaim() throws {
        var book = LedgerBook()
        try book.addLedger(id: "l", name: "帳本")
        var cash = AccountProfile(name: "現金")
        cash.group = "手邊"
        try book.saveAccount(id: "cash", ledgerId: "l", profile: cash)
        try book.saveCategory(id: "food", ledgerId: "l", profile: CategoryProfile(name: "餐", kind: .expense))
        try book.saveTransaction(id: "t", ledgerId: "l", kind: .expense, accountId: "cash", categoryId: "food",
                                 amountMajor: 30, dayKey: "2026-03-05", extras: TransactionExtras(note: "午"))
        XCTAssertEqual(book.batchEdit(ids: ["t"], reimbursable: true, inAnalysis: false, note: .append("公務")), 0)
        XCTAssertEqual(book.transactions[0].note, "午 公務")
        XCTAssertEqual(book.accountBreakdown(ledgerId: "l", kind: .expense, range: DayRange(
            start: CivilDate(dayKey: "2026-03-01")!, end: CivilDate(dayKey: "2026-03-31")!)).total, 0)

        try book.renameAccountGroup(ledgerId: "l", from: "手邊", to: "零錢")
        XCTAssertEqual(book.accounts[0].group, "零錢")

        try book.createClaim(id: "c", ledgerId: "l", title: "出差", transactionIds: ["t"], day: "2026-03-06")
        try book.updateClaim(id: "c", title: "出差二", transactionIds: ["t"],
                             lines: [ClaimLine(title: "停車", amountMinor: 500)])
        XCTAssertEqual(book.claimTotal(book.claims![0]), 3_500)
        XCTAssertEqual(book.batchEdit(ids: ["t"], note: .clear), 1)
        try book.setClaimStatus(id: "c", to: "submitted")
        try book.setClaimStatus(id: "c", to: "rejected")
        XCTAssertThrowsError(try book.updateClaim(id: "c", title: "x", transactionIds: ["t"], lines: []))
    }
}
