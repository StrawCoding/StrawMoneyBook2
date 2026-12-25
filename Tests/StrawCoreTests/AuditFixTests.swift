import XCTest
@testable import StrawCore

final class AuditFixTests: XCTestCase {
    private let today = CivilDate(year: 2027, month: 3, day: 10)

    private func book() throws -> LedgerBook {
        var b = LedgerBook()
        _ = try b.addLedger(id: "L", name: "個人")
        try b.saveAccount(id: "cash", ledgerId: "L", profile: AccountProfile(name: "現金"))
        for (id, name, kind) in [("lunch", "午餐", CategoryKind.expense), ("other", "其他", .expense),
                                 ("in", "其他收入", .income)] {
            _ = try b.addCategory(ledgerId: "L", name: name, kind: kind, id: id)
        }
        return b
    }

    func testTextAmountsAndDates() throws {
        let lines = ["房租1.5萬", "午餐3百", "午餐100 12:30", "咖啡120元 2杯", "明天午餐80", "2025年3月1日 午餐90"]
        let drafts = try lines.map { try XCTUnwrap(try book().parseEntries($0, ledgerId: "L", today: today).first) }
        XCTAssertEqual(drafts.map(\.amountMinor), [1_500_000, 30_000, 10_000, 12_000, 8_000, 9_000])
        XCTAssertEqual(drafts[4].dayKey, "2027-03-11")
        XCTAssertEqual(drafts[5].dayKey, "2025-03-01")
        XCTAssertEqual(try book().parseEntries("退款200", ledgerId: "L", today: today)[0].kind, .income)
    }

    func testAddOnsAreNotReimbursable() throws {
        var b = try book()
        try b.saveTransaction(id: "t", ledgerId: "L", kind: .expense, accountId: "cash", categoryId: "lunch",
                              amountMajor: 115, dayKey: "2027-03-01",
                              extras: TransactionExtras(note: "聚餐\n【附加項目】服務費+15", isReimbursable: true))
        XCTAssertEqual(b.claimableMinor(b.transactions[0]), 10_000)
        XCTAssertEqual(AddonNote.deltaMinor("附加項目：折扣 -1,200.00、服務費 +50.00"), -115_000)
    }

    func testCalendarCountsEntriesLeftOutOfStatistics() throws {
        var b = try book()
        try b.saveTransaction(id: "t", ledgerId: "L", kind: .expense, accountId: "cash", categoryId: "lunch",
                              amountMajor: 10, dayKey: "2027-03-01", extras: TransactionExtras(includeInAnalysis: false))
        XCTAssertEqual(HomeFeed.groups(b.transactions, in: b)[0].expenseMinor, 0)
        XCTAssertEqual(HomeFeed.groups(b.transactions, in: b, countingAll: true)[0].expenseMinor, 1_000)
    }

    func testConcurrentRepaymentsBothSurviveSync() throws {
        var base = try book()
        try base.addLoan(id: "loan", ledgerId: "L", counterparty: "A", isLend: true, principalMinor: 100_000,
                         dayKey: "2027-03-01", accountId: "cash")
        var mine = base, theirs = base
        try mine.repayLoan(loanId: "loan", amountMinor: 70_000, dayKey: "2027-03-02", accountId: "cash", id: "p1")
        try theirs.repayLoan(loanId: "loan", amountMinor: 60_000, dayKey: "2027-03-03", accountId: "cash", id: "p2")
        let merged = LedgerSync.merge(base: base.syncItems(ledgerId: "L"), local: mine.syncItems(ledgerId: "L"),
                                      remote: theirs.syncItems(ledgerId: "L"))
        mine.applySync(merged, ledgerId: "L")
        let loan = try XCTUnwrap(mine.loans?.first)
        XCTAssertEqual(Set(loan.payments.map(\.id)), ["p1", "p2"])
        XCTAssertEqual(loan.paidPrincipalMinor, 100_000)
        XCTAssertEqual(loan.paidInterestMinor, 30_000)
        XCTAssertEqual(mine.balance(accountId: "cash"), 30_000)

        // Removing the earlier repayment refills the principal from the later one.
        try mine.deleteLoanPayment(loanId: "loan", paymentId: "p1")
        XCTAssertEqual(mine.loans?.first?.paidPrincipalMinor, 60_000)
        XCTAssertEqual(mine.loans?.first?.remainingMinor, 40_000)
    }

    func testNewJarsStayOutOfAssets() throws {
        var b = try book()
        try b.saveJar(SavingsJar(id: "jar", ledgerId: "L"), name: "旅費")
        XCTAssertEqual(b.accounts.first { $0.id == "jar" }?.countsInAssets, false)
        try b.saveJar(SavingsJar(id: "jar", ledgerId: "L"), name: "旅費", includeInAssets: true)
        try b.saveJar(SavingsJar(id: "jar", ledgerId: "L"), name: "旅行")
        XCTAssertEqual(b.accounts.first { $0.id == "jar" }?.countsInAssets, true)
    }

    func testLoanRepaymentCanBeCorrectedAndLoanVoided() throws {
        var b = try book()
        try b.addLoan(id: "loan", ledgerId: "L", counterparty: "A", isLend: true, principalMinor: 100_000,
                      dayKey: "2027-03-01", accountId: "cash")
        try b.repayLoan(loanId: "loan", amountMinor: 100_000, dayKey: "2027-03-02", accountId: "cash", id: "p1")
        try b.updateLoanPayment(loanId: "loan", paymentId: "p1", amountMinor: 40_000, dayKey: "2027-03-03",
                                accountId: "cash")
        XCTAssertEqual(b.loans?.first?.remainingMinor, 60_000)
        XCTAssertEqual(b.balance(accountId: "cash"), -60_000)
        try b.setLoanVoided(id: "loan", voided: true)
        XCTAssertEqual(b.loanTotals(ledgerId: "L").receivable, 0)
        XCTAssertThrowsError(try b.repayLoan(loanId: "loan", amountMinor: 1, dayKey: "2027-03-04", accountId: "cash"))
        try b.setLoanVoided(id: "loan", voided: false)
        XCTAssertEqual(b.loanTotals(ledgerId: "L").receivable, 60_000)
    }

    func testTradeCanBeCorrected() throws {
        var b = try book()
        try b.saveHolding(id: "h", ledgerId: "L", symbol: "2330", name: "台積電")
        var input = TradeInput(quantity: 10, priceMajor: 100, dayKey: "2027-03-01", accountId: "cash")
        try b.addTrade(holdingId: "h", input, today: today, id: "buy")
        input.quantity = 5
        try b.updateTrade(holdingId: "h", tradeId: "buy", input, today: today)
        XCTAssertEqual(b.balance(accountId: "cash"), -50_000)
        XCTAssertEqual(b.holdings?.first?.trades.map(\.id), ["buy"])
        input.quantity = -1
        XCTAssertThrowsError(try b.updateTrade(holdingId: "h", tradeId: "buy", input, today: today))
        XCTAssertEqual(b.balance(accountId: "cash"), -50_000)
    }

    func testBudgetsAcrossPeriodsAndPayDayChange() throws {
        var b = try book()
        let keys = LedgerBook.periodKeys(after: today, count: 2, payDay: nil)
        let first = LedgerBook.periodKey(containing: today, payDay: nil)
        try b.saveBudgetItem(BudgetItem(ledgerId: "L", periodKey: first, categoryId: "lunch", amountMinor: 1_000),
                             alsoIn: keys)
        XCTAssertEqual(b.budgetItems?.map(\.periodKey), [first] + keys)
        try b.setPayDay(5, ledgerId: "L", today: today)
        XCTAssertEqual(b.budgetItems(ledgerId: "L", periodKey: LedgerBook.periodKey(containing: today, payDay: 5)).count, 1)
    }

    func testCopyToOtherLedgerOnceAndClosedStatement() throws {
        var b = try book()
        _ = try b.addLedger(id: "M", name: "公司")
        try b.saveAccount(id: "m-cash", ledgerId: "M", profile: AccountProfile(name: "現金"))
        try b.saveAccount(id: "card", ledgerId: "L", profile: AccountProfile(name: "卡", kind: .credit, closeDay: 5))
        try b.saveTransaction(id: "t", ledgerId: "L", kind: .expense, accountId: "card", categoryId: "lunch",
                              amountMajor: 10, dayKey: "2027-03-01")
        XCTAssertTrue(try b.copyExpense(transactionId: "t", toLedger: "M"))
        XCTAssertFalse(try b.copyExpense(transactionId: "t", toLedger: "M"))
        XCTAssertEqual(b.balance(accountId: "m-cash"), -1_000)
        XCTAssertTrue(b.isInClosedStatement(transactionId: "t", today: today))
        XCTAssertFalse(b.isInClosedStatement(transactionId: "t", today: CivilDate(year: 2027, month: 3, day: 2)))
    }

    func testAutoSaveNeedsAJarAndCanFollowCorrections() throws {
        var b = try book()
        try b.saveTransaction(id: "in", ledgerId: "L", kind: .income, accountId: "cash", categoryId: "in",
                              amountMajor: 1000, dayKey: "2027-02-01")
        try b.saveAccount(id: "plain", ledgerId: "L", profile: AccountProfile(name: "其他帳戶"))
        try b.saveJar(SavingsJar(id: "jar", ledgerId: "L"), name: "旅費")
        try b.saveBudgetItem(BudgetItem(id: "i", ledgerId: "L", periodKey: "2027-02", categoryId: "lunch",
                                        amountMinor: 10_000))
        var rule = BudgetSaveRule(ledgerId: "L", periodKey: "2027-02", scope: .item, refId: "i",
                                  sourceAccountId: "cash", targetAccountId: "plain")
        XCTAssertThrowsError(try b.saveBudgetSaveRule(rule))
        rule.targetAccountId = "jar"
        try b.saveBudgetSaveRule(rule)
        b.setBudgetSaveFollowsChanges(true)
        b.runBudgetSave(today: today)
        XCTAssertEqual(b.balance(accountId: "jar"), 10_000)
        try b.saveTransaction(id: "late", ledgerId: "L", kind: .expense, accountId: "cash", categoryId: "lunch",
                              amountMajor: 30, dayKey: "2027-02-10")
        b.runBudgetSave(today: today)
        b.runBudgetSave(today: today)
        XCTAssertEqual(b.balance(accountId: "jar"), 7_000)
    }

    func testRepaymentAimedAtOneStatement() throws {
        var b = try book()
        try b.saveAccount(id: "card", ledgerId: "L", profile: AccountProfile(name: "卡", kind: .credit, closeDay: 5))
        for (id, day) in [("a", "2027-01-10"), ("b", "2027-02-10")] {
            try b.saveTransaction(id: id, ledgerId: "L", kind: .expense, accountId: "card", categoryId: "lunch",
                                  amountMajor: 100, dayKey: day)
        }
        try b.repayCard(accountId: "card", from: "cash", amountMinor: 10_000, dayKey: "2027-03-01",
                        statementClose: "2027-03-05")
        let statements = b.cardStatements(accountId: "card", today: today)
        XCTAssertEqual(statements.map(\.remainingMinor), [0, 10_000])
    }

    func testAddOnsAreListedApartAndExportsOpen() throws {
        var b = try book()
        try b.saveTransaction(id: "t", ledgerId: "L", kind: .expense, accountId: "cash", categoryId: "lunch",
                              amountMajor: 115, dayKey: "2027-03-01",
                              extras: TransactionExtras(note: "【附加項目】服務費+15"))
        let range = DayRange(start: CivilDate(year: 2027, month: 3, day: 1), end: today)
        let result = b.breakdown(ledgerId: "L", kind: .expense, range: range)
        XCTAssertEqual(result.shares.map(\.categoryId), ["lunch", "addon:服務費"])
        XCTAssertEqual(result.shares.map(\.amountMinor), [10_000, 1_500])
        XCTAssertEqual(b.exportCSV(ledgerId: "L", from: today).split(separator: "\n").count, 1)
        XCTAssertEqual(XLSX.crc32(Data("123456789".utf8)), 0xCBF4_3926)
        try b.exportXLSX(ledgerId: "L").write(to: URL(fileURLWithPath: NSTemporaryDirectory() + "strawmb.xlsx"))
        let report = try b.importCSV("group_name,name,kind\n飲食,宵夜,expense", ledgerId: "L")
        XCTAssertEqual(report.categories, 1)
    }
}
