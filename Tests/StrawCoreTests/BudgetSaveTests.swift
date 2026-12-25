import XCTest
@testable import StrawCore

final class BudgetSaveTests: XCTestCase {
    func testSavesLeftoverOnceAfterThePeriodAndPerDay() throws {
        var book = LedgerBook()
        try book.addLedger(id: "l", name: "帳本")
        try book.saveAccount(id: "cash", ledgerId: "l", profile: AccountProfile(name: "現金", openingMinor: 1_000_000))
        // SMB only saves into a savings jar.
        try book.saveJar(SavingsJar(id: "save", ledgerId: "l"), name: "存款")
        try book.saveCategory(id: "food", ledgerId: "l", profile: CategoryProfile(name: "餐", kind: .expense))
        try book.saveCategory(id: "bus", ledgerId: "l", profile: CategoryProfile(name: "車", kind: .expense))
        try book.saveBudgetItem(BudgetItem(id: "f", ledgerId: "l", periodKey: "2026-03", categoryId: "food", amountMinor: 10_000))
        try book.saveBudgetItem(BudgetItem(id: "b", ledgerId: "l", periodKey: "2026-03", categoryId: "bus", amountMinor: 100,
                                           isDaily: true, ruleUnit: .monthday, ruleValues: [1, 2]))
        try book.saveTransaction(id: "t", ledgerId: "l", kind: .expense, accountId: "cash", categoryId: "food",
                                 amountMajor: 30, dayKey: "2026-03-05")
        for (scope, ref) in [(BudgetSaveRule.Scope.item, "b"), (.total, "")] {
            try book.saveBudgetSaveRule(BudgetSaveRule(ledgerId: "l", periodKey: "2026-03", scope: scope, refId: ref,
                                                       sourceAccountId: "cash", targetAccountId: "save"))
        }
        XCTAssertEqual(book.runBudgetSave(today: CivilDate(dayKey: "2026-03-02")!), 1)
        XCTAssertEqual(book.balance(accountId: "save"), 100)
        XCTAssertEqual(book.runBudgetSave(today: CivilDate(dayKey: "2026-04-01")!), 2)
        XCTAssertEqual(book.balance(accountId: "save"), 200 + 7_000)
        XCTAssertEqual(book.runBudgetSave(today: CivilDate(dayKey: "2026-04-02")!), 0)
    }
}
