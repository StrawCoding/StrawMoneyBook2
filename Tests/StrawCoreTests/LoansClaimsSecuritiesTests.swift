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

    func testLoanRepaymentPaysPrincipalThenInterest() throws {
        var b = try book()
        try b.addLoan(id: "l", ledgerId: "L", counterparty: "小明", isLend: true, principalMinor: 100_000,
                      dayKey: "2027-03-01", accountId: "A")
        XCTAssertEqual(b.balance(accountId: "A"), 900_000)
        XCTAssertEqual(b.assetSummary(ledgerId: "L").totalMinor, 1_000_000)
        try b.repayLoan(loanId: "l", amountMinor: 40_000, dayKey: "2027-04-01", accountId: "A", id: "p1")
        XCTAssertEqual(b.loans![0].status, .partial)
        try b.repayLoan(loanId: "l", amountMinor: 60_500, dayKey: "2027-05-01", accountId: "A", id: "p2")
        XCTAssertEqual(b.balance(accountId: "A"), 1_000_500)
        XCTAssertEqual(b.loans![0].status, .settled)
        XCTAssertEqual(b.loans![0].paidInterestMinor, 500)
        XCTAssertEqual(b.summary(ledgerId: "L", in: all), PeriodSummary(incomeMinor: 500, expenseMinor: 0))
        XCTAssertThrowsError(try b.repayLoan(loanId: "l", amountMinor: 1, dayKey: "2027-05-02", accountId: "A"))
        XCTAssertThrowsError(try b.deleteTransaction(id: "loan-l"))
        try b.deleteLoanPayment(loanId: "l", paymentId: "p2")
        XCTAssertEqual(b.loanTotals(ledgerId: "L").receivable, 60_000)
        b.deleteLoan(id: "l")
        XCTAssertEqual(b.balance(accountId: "A"), 1_000_000)
    }

    func testPresetInterestAndBatchRepayment() throws {
        var b = try book()
        try b.addLoan(id: "a", ledgerId: "L", counterparty: "華", isLend: false, principalMinor: 10_000,
                      presetInterestMinor: 1_000, dayKey: "2027-01-01", accountId: "A")
        try b.addLoan(id: "c", ledgerId: "L", counterparty: "華", isLend: false, principalMinor: 5_000,
                      dayKey: "2027-02-01", accountId: "A")
        XCTAssertEqual(b.loanTotals(ledgerId: "L").payable, 16_000)
        XCTAssertThrowsError(try b.repayLoan(loanId: "a", amountMinor: 11_001, dayKey: "2027-03-01", accountId: "A"))
        XCTAssertThrowsError(try b.repayLoans(ledgerId: "L", counterparty: "華", isLend: false, amountMinor: 16_001,
                                              dayKey: "2027-03-01", accountId: "A"))
        try b.repayLoans(ledgerId: "L", counterparty: "華", isLend: false, amountMinor: 12_000,
                         dayKey: "2027-03-01", accountId: "A")
        XCTAssertEqual(b.loans!.map(\.remainingMinor), [0, 4_000])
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
        try b.deleteClaim(id: "s")
        XCTAssertEqual(b.balance(accountId: "A"), 970_000)
    }

    func testSecuritiesSettleAndSplitProfit() throws {
        var b = try book()
        try b.saveHolding(id: "h", ledgerId: "L", symbol: "0050", name: "台灣50")
        // Friday 2027-03-05 settles on Tuesday 2027-03-09.
        let friday = CivilDate(year: 2027, month: 3, day: 5)
        try b.addTrade(holdingId: "h", TradeInput(quantity: 10, priceMajor: 100, feeMinor: 2_000,
                                                  dayKey: "2027-03-05", accountId: "A"), today: friday, id: "b1")
        XCTAssertEqual(b.holdings![0].trades[0].settleDay, "2027-03-09")
        XCTAssertEqual(b.balance(accountId: "A"), 1_000_000)
        XCTAssertEqual(b.includedSecuritiesMinor(ledgerId: "L"), 0)
        XCTAssertEqual(b.holdings![0].position(includeScheduled: true).quantity, 10)
        XCTAssertEqual(b.runDue(today: CivilDate(year: 2027, month: 3, day: 9)), 1)
        XCTAssertEqual(b.balance(accountId: "A"), 1_000_000 - 102_000)
        try b.addTrade(holdingId: "h", TradeInput(isBuy: false, quantity: 4, priceMajor: 120, sourceBuyId: "b1",
                                                  dayKey: "2027-03-10", accountId: "A"),
                       today: CivilDate(year: 2027, month: 3, day: 31), id: "s1")
        XCTAssertEqual(b.balance(accountId: "A"), 1_000_000 - 102_000 + 48_000)
        XCTAssertEqual(b.summary(ledgerId: "L", in: all).incomeMinor, 48_000 - 40_800)
        XCTAssertEqual(b.holdings![0].position(includeScheduled: false).investedMinor, 61_200)
        XCTAssertThrowsError(try b.deleteTrade(holdingId: "h", tradeId: "b1"))
        XCTAssertThrowsError(try b.addTrade(holdingId: "h", TradeInput(isBuy: false, quantity: 7, priceMajor: 1,
            dayKey: "2027-03-11", accountId: "A"), today: friday))
        try b.cancelTrade(holdingId: "h", tradeId: "s1")
        XCTAssertEqual(b.balance(accountId: "A"), 1_000_000 - 102_000)
        b.deleteHolding(id: "h")
        XCTAssertEqual(b.balance(accountId: "A"), 1_000_000)
    }

    func testFirstBuildLedgerGetsDefaultsOnce() throws {
        var b = LedgerBook()
        _ = try b.addLedger(id: "L", name: "個人")
        _ = try b.addCategory(ledgerId: "L", name: "餐飲", kind: .expense)
        _ = try b.addCategory(ledgerId: "L", name: "薪水", kind: .income)
        b.version = 1
        b.upgradeDefaults()
        XCTAssertEqual(b.categories.count, 18)
        XCTAssertEqual(b.addons?.count, 6)
        b.upgradeDefaults()
        XCTAssertEqual(b.categories.count, 18)
    }
}
