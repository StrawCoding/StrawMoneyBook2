import XCTest
@testable import StrawCore

final class LoansClaimsSecuritiesTests: XCTestCase {
    private let all = DayRange(start: CivilDate(year: 2000, month: 1, day: 1), end: CivilDate(year: 2100, month: 1, day: 1))

    private func book() throws -> LedgerBook {
        var b = LedgerBook()
        _ = try b.addLedger(id: "L", name: "個人")
        try b.saveAccount(id: "A", ledgerId: "L", profile: AccountProfile(name: "現金", openingMinor: 1_000_000))
        _ = try b.addCategory(ledgerId: "L", name: "出差", kind: .expense, id: "C")
        return b
    }

    func testLoanMovesCashButOnlyInterestIsIncome() throws {
        var b = try book()
        try b.addLoan(id: "l", ledgerId: "L", counterparty: "小明", isLend: true, principalMinor: 100_000,
                      dayKey: "2027-03-01", accountId: "A")
        XCTAssertEqual(b.balance(accountId: "A"), 900_000)
        XCTAssertEqual(b.assetSummary(ledgerId: "L").totalMinor, 1_000_000)   // cash + receivable
        try b.repayLoan(loanId: "l", principalMinor: 40_000, interestMinor: 500, dayKey: "2027-04-01", accountId: "A")
        XCTAssertEqual(b.balance(accountId: "A"), 940_500)
        XCTAssertEqual(b.summary(ledgerId: "L", in: all), PeriodSummary(incomeMinor: 500, expenseMinor: 0))
        XCTAssertThrowsError(try b.deleteTransaction(id: "loan-l"))
        XCTAssertThrowsError(try b.repayLoan(loanId: "l", principalMinor: 60_001, interestMinor: 0,
                                             dayKey: "2027-05-01", accountId: "A"))
        b.deleteLoan(id: "l")
        XCTAssertEqual(b.balance(accountId: "A"), 1_000_000)
    }

    func testClaimSheetPayment() throws {
        var b = try book()
        try b.saveTransaction(id: "t", ledgerId: "L", kind: .expense, accountId: "A", categoryId: "C",
                              amountMajor: 300, dayKey: "2027-03-01", extras: TransactionExtras(isReimbursable: true))
        XCTAssertEqual(b.unreimbursedMinor(ledgerId: "L"), 30_000)
        try b.createClaim(id: "s", ledgerId: "L", title: "三月", transactionIds: ["t"], day: "2027-03-31")
        XCTAssertTrue(b.unclaimedExpenses(ledgerId: "L").isEmpty)
        XCTAssertThrowsError(try b.deleteTransaction(id: "t"))
        XCTAssertThrowsError(try b.createClaim(ledgerId: "L", title: "x", transactionIds: ["t"], day: "2027-03-31"))
        try b.payClaim(id: "s", accountId: "A", day: "2027-04-05")
        XCTAssertEqual(b.balance(accountId: "A"), 1_000_000)
        XCTAssertEqual(b.unreimbursedMinor(ledgerId: "L"), 0)
        XCTAssertThrowsError(try b.payClaim(id: "s", accountId: "A", day: "2027-04-05"))
        b.deleteClaim(id: "s")
        XCTAssertEqual(b.balance(accountId: "A"), 970_000)
    }

    func testSecuritiesAverageCost() throws {
        var b = try book()
        try b.addHolding(id: "h", ledgerId: "L", symbol: "0050", name: "台灣50")
        try b.trade(holdingId: "h", isBuy: true, quantity: 10, priceMajor: 100, feeMinor: 2_000, dayKey: "2027-03-01", accountId: "A")
        try b.trade(holdingId: "h", isBuy: false, quantity: 4, priceMajor: 120, feeMinor: 0, dayKey: "2027-03-02", accountId: "A")
        let h = b.holdings![0]
        XCTAssertEqual(h.quantity, 6)
        XCTAssertEqual(h.costMinor, 61_200)       // 60% of 1020.00
        XCTAssertEqual(h.marketValueMinor, 60_000) // price stays at the first trade until edited
        XCTAssertEqual(b.balance(accountId: "A"), 1_000_000 - 102_000 + 48_000)
        XCTAssertThrowsError(try b.trade(holdingId: "h", isBuy: false, quantity: 7, priceMajor: 1, feeMinor: 0,
                                         dayKey: "2027-03-03", accountId: "A"))
        b.deleteHolding(id: "h")
        XCTAssertEqual(b.balance(accountId: "A"), 1_000_000)
    }
}
