import XCTest
@testable import StrawCore

final class ReimbursementTests: XCTestCase {
    private func makeBook() throws -> LedgerBook {
        var book = LedgerBook()
        let ledger = try book.addLedger(id: "L", name: "L")
        _ = try book.addAccount(ledgerId: ledger.id, name: "A", openingMinor: 1_000_000, id: "A")
        book.seedDefaults(ledgerId: "L")
        let food = book.categories.first { $0.kind == .expense }!.id
        for (id, amount) in [("t1", 100.0), ("t2", 200.0)] {
            try book.saveTransaction(id: id, ledgerId: "L", kind: .expense, accountId: "A", categoryId: food,
                                     amountMajor: amount, dayKey: "2027-03-01",
                                     extras: TransactionExtras(isReimbursable: true))
        }
        return book
    }

    func testDirectSettlementWithAdvanceAndCancel() throws {
        var b = try makeBook()
        try b.addAdvance(id: "a", ledgerId: "L", accountId: "A", amountMinor: 3_000, day: "2027-03-01")
        try b.settleExpense(transactionId: "t1", amountMinor: 10_000, accountId: "A", day: "2027-03-02", advanceIds: ["a"])
        XCTAssertEqual(b.transactions.first { $0.id == "reim-t1" }?.amountMinor, 7_000)
        XCTAssertEqual(b.pendingReimbursements(ledgerId: "L").map(\.id), ["t2"])
        XCTAssertEqual(b.unreimbursedMinor(ledgerId: "L"), 20_000)
        XCTAssertThrowsError(try b.deleteTransaction(id: "t1"))
        b.cancelSettlement(transactionId: "t1")
        XCTAssertNil(b.transactions.first { $0.id == "reim-t1" })
        XCTAssertEqual(b.advances?.first?.usedMinor, 0)
        XCTAssertEqual(b.unreimbursedMinor(ledgerId: "L"), 30_000)
    }

    func testTargetAndClaimPaymentMarksItemsInOrder() throws {
        var b = try makeBook()
        try b.setReimbursementTarget(transactionId: "t1", targetMinor: 6_000)
        try b.createClaim(id: "c", ledgerId: "L", title: "x", transactionIds: ["t1", "t2"],
                          lines: [ClaimLine(title: "代收", amountMinor: 5_000, isAdvance: true)], day: "2027-03-02")
        XCTAssertEqual(b.claimTotal(b.claims![0]), 31_000)
        try b.payClaim(id: "c", accountId: "A", day: "2027-03-03", amountMinor: 6_000)
        XCTAssertEqual(b.reimbursedExpenses(ledgerId: "L").map(\.id), ["t1"])
        try b.payClaim(id: "c", accountId: "A", day: "2027-03-04", paymentId: "p")
        XCTAssertEqual(b.advances?.first?.amountMinor, 5_000)
        XCTAssertTrue(b.pendingReimbursements(ledgerId: "L").isEmpty)
        try b.setClaimStatus(id: "c", to: "draft")
        XCTAssertEqual(b.advances, [])
        XCTAssertEqual(b.pendingReimbursements(ledgerId: "L").count, 2)
        XCTAssertFalse(b.transactions.contains { $0.kind == .adjust })
    }

    func testClaimCollectsLentLoan() throws {
        var b = try makeBook()
        try b.addLoan(id: "n", ledgerId: "L", counterparty: "B", isLend: true, principalMinor: 8_000,
                      dayKey: "2027-03-01", accountId: "A")
        try b.createClaim(id: "c", ledgerId: "L", title: "x", transactionIds: [],
                          lines: [ClaimLine(title: "B", amountMinor: 8_000, loanId: "n")], day: "2027-03-02")
        try b.payClaim(id: "c", accountId: "A", day: "2027-03-03")
        XCTAssertEqual(b.loans?.first?.remainingMinor, 0)
        try b.deleteClaim(id: "c")
        XCTAssertEqual(b.loans?.first?.remainingMinor, 8_000)
    }

    func testSettledExpenseLeavesDraftSheetAndRates() throws {
        var b = try makeBook()
        try b.createClaim(id: "c", ledgerId: "L", title: "x", transactionIds: ["t1", "t2"], day: "2027-03-02")
        try b.settleExpense(transactionId: "t1", amountMinor: 10_000, accountId: "A", day: "2027-03-02")
        XCTAssertEqual(b.claims?.first?.transactionIds, ["t2"])
        let rates = LedgerBook.twdRates(unitsPerUSD: ["TWD": 32, "USD": 1, "JPY": 160], codes: ["TWD", "USD", "JPY", "EUR"])
        XCTAssertEqual(rates, ["USD": 32, "JPY": 0.2])
    }
}
