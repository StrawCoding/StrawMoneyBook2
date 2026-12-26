import XCTest
@testable import StrawCore

final class ExtrasTests: XCTestCase {
    private let march = DayRange(start: CivilDate(year: 2027, month: 3, day: 1), end: CivilDate(year: 2027, month: 3, day: 31))

    private func book() throws -> LedgerBook {
        var b = LedgerBook()
        _ = try b.addLedger(id: "L", name: "個人")
        try b.saveAccount(id: "A", ledgerId: "L", profile: AccountProfile(name: "現金", openingMinor: 100_000))
        _ = try b.addCategory(ledgerId: "L", name: "午餐", kind: .expense, id: "lunch")
        _ = try b.addCategory(ledgerId: "L", name: "交通", kind: .expense, id: "bus")
        return b
    }

    func testForeignCurrencyUsesBaseAmountInTotals() throws {
        var b = try book()
        try b.saveAccount(id: "U", ledgerId: "L", profile: AccountProfile(name: "美元", currency: "USD"))
        XCTAssertThrowsError(try b.saveTransaction(ledgerId: "L", kind: .expense, accountId: "U", categoryId: "lunch",
                                                   amountMajor: 10, dayKey: "2027-03-01"))
        try b.setRate(currency: "usd", rate: 30)
        try b.saveTransaction(id: "t", ledgerId: "L", kind: .transfer, accountId: "A", peerAccountId: "U",
                              amountMajor: 600, dayKey: "2027-03-01")
        XCTAssertEqual(b.balance(accountId: "U"), 2_000)
        try b.saveTransaction(ledgerId: "L", kind: .expense, accountId: "U", categoryId: "lunch",
                              amountMajor: 10, dayKey: "2027-03-02")
        try b.setRate(currency: "USD", rate: 32)
        XCTAssertEqual(b.summary(ledgerId: "L", in: march).expenseMinor, 30_000)   // rate at entry time
        XCTAssertEqual(b.balance(accountId: "U"), 1_000)
        XCTAssertEqual(b.assetSummary(ledgerId: "L").totalMinor, 40_000 + 32_000)
        XCTAssertThrowsError(try b.saveAccount(id: "U", ledgerId: "L", profile: AccountProfile(name: "美元")))
        XCTAssertThrowsError(try b.addLoan(ledgerId: "L", counterparty: "x", isLend: true, principalMinor: 1,
                                           dayKey: "2027-03-01", accountId: "U"))
    }

    func testSharedPool() throws {
        var b = try book()
        try b.saveBudgetPool(BudgetPool(id: "p", ledgerId: "L", periodKey: "2027-03", name: "生活",
                                        amountMinor: 310_00, categoryIds: ["lunch", "bus"]))
        XCTAssertThrowsError(try b.saveBudgetItem(BudgetItem(ledgerId: "L", periodKey: "2027-03",
                                                             categoryId: "bus", amountMinor: 1)))
        try b.saveTransaction(ledgerId: "L", kind: .expense, accountId: "A", categoryId: "bus",
                              amountMajor: 10, dayKey: "2027-03-01")
        let overview = b.budgetOverview(ledgerId: "L", periodKey: "2027-03", range: march)
        XCTAssertEqual(overview.budgetMinor, 310_00)
        XCTAssertEqual(overview.spentMinor, 10_00)
        XCTAssertEqual(b.copyBudget(ledgerId: "L", from: "2027-03", to: "2027-04"), 1)
    }

    func testRuleOverridesParser() throws {
        var b = try book()
        try b.saveRule(ledgerId: "L", keyword: "客運", categoryId: "bus", accountId: nil)
        let draft = b.parseEntries("客運 50", ledgerId: "L", today: march.start)[0]
        XCTAssertEqual(draft.categoryId, "bus")
    }

    func testRuleExpressionAndFields() throws {
        var b = LedgerBook()
        _ = try b.addLedger(id: "L", name: "個人")
        try b.saveAccount(id: "cash", ledgerId: "L", profile: AccountProfile(name: "現金"))
        try b.saveAccount(id: "bank", ledgerId: "L", profile: AccountProfile(name: "銀行"))
        _ = try b.saveCategory(id: "food", ledgerId: "L",
                               profile: CategoryProfile(name: "飲食", kind: .expense, defaultInAnalysis: false))
        try b.saveRule(AutoRule(id: "r", ledgerId: "L", keyword: "星巴克 或 咖啡 和 外帶", categoryId: "food",
                                accountId: "bank", type: .expense, amountMinor: 12_000, note: "公司",
                                reimbursable: true, addons: [RuleAddon(name: "手續費", amountMinor: 1_500, isMinus: false)]))
        XCTAssertNil(b.matchingRule("咖啡", ledgerId: "L"))
        XCTAssertNotNil(b.matchingRule("外帶 咖啡", ledgerId: "L"))
        let draft = try XCTUnwrap(b.parseEntries("星巴克", ledgerId: "L", today: CivilDate(dayKey: "2026-12-26")!).first)
        XCTAssertEqual(draft.amountMinor, 13_500)
        XCTAssertEqual(draft.accountId, "bank")
        XCTAssertTrue(draft.isReimbursable)
        XCTAssertFalse(draft.includeInBudget)
        XCTAssertEqual(AddonNote.deltaMinor(draft.note), 1_500)

        try b.saveRule(AutoRule(id: "t", ledgerId: "L", keyword: "提款", type: .transfer, peerAccountId: "cash"))
        XCTAssertNil(b.parseEntries("提款500", ledgerId: "L", today: CivilDate(dayKey: "2026-12-26")!).first)
        try b.saveRule(AutoRule(id: "t", ledgerId: "L", keyword: "提款", accountId: "bank", type: .transfer,
                                peerAccountId: "cash"))
        let move = try XCTUnwrap(b.parseEntries("提款500", ledgerId: "L", today: CivilDate(dayKey: "2026-12-26")!).first)
        XCTAssertEqual([move.accountId, move.peerAccountId ?? ""], ["bank", "cash"])
    }
}
