import XCTest
@testable import StrawCore

final class DeletedDataTests: XCTestCase {
    private let today = CivilDate(dayKey: "2026-12-30")!

    private func book() throws -> LedgerBook {
        var book = LedgerBook()
        _ = try book.addLedger(id: "l", name: "帳本")
        _ = try book.addAccount(ledgerId: "l", name: "現金", id: "a")
        _ = try book.addAccount(ledgerId: "l", name: "銀行", id: "b")
        _ = try book.addCategory(ledgerId: "l", name: "餐飲", kind: .expense, id: "food")
        _ = try book.addTransaction(ledgerId: "l", accountId: "a", categoryId: "food", kind: .expense,
                                    amountMajor: 100, dayKey: "2026-12-01", id: "e")
        _ = try book.saveTransaction(id: "t", ledgerId: "l", kind: .transfer, accountId: "b", peerAccountId: "a",
                                     amountMajor: 500, dayKey: "2026-12-02")
        return book
    }

    func testKeepThenRemoveAccountData() throws {
        var book = try book()
        try book.deleteAccount(id: "a", removingData: false)
        XCTAssertEqual(book.transactions.count, 2)
        XCTAssertEqual(book.deletedLeftovers(ledgerId: "l", today: today),
                       [DeletedLeftover(id: "a", name: "現金", isAccount: true, removable: 1, kept: 1)])
        let other = book.balance(accountId: "b")
        try book.removeData(accountId: "a")
        XCTAssertEqual(book.transactions.map(\.id), ["t"])
        XCTAssertEqual(book.balance(accountId: "b"), other)
        // The transfer still names the account.
        XCTAssertTrue(book.accounts.contains { $0.id == "a" })
        try book.deleteAccount(id: "b", removingData: true)
        XCTAssertTrue(book.transactions.isEmpty)
        XCTAssertTrue(book.accounts.isEmpty)
    }

    func testRefundOnAnotherAccountIsKept() throws {
        var book = try book()
        try book.addRefund(of: "e", accountId: "b", dayKey: "2026-12-03")
        let other = book.balance(accountId: "b")
        try book.deleteAccount(id: "a", removingData: true)
        XCTAssertEqual(book.transactions.count, 3)
        XCTAssertEqual(book.balance(accountId: "b"), other)
    }

    func testRefundGoesWithItsSource() throws {
        var book = try book()
        try book.addRefund(of: "e", dayKey: "2026-12-03")
        try book.deleteAccount(id: "a", removingData: true)
        XCTAssertEqual(book.transactions.map(\.id), ["t"])
    }

    func testDeleteCategoryKeepingData() throws {
        var book = try book()
        try book.saveBudgetItem(BudgetItem(id: "old", ledgerId: "l", periodKey: "2026-11", categoryId: "food", amountMinor: 100))
        try book.saveBudgetItem(BudgetItem(id: "now", ledgerId: "l", periodKey: "2026-12", categoryId: "food", amountMinor: 100))
        try book.deleteCategory(id: "food", removingData: false, today: today)
        XCTAssertEqual(book.categories.first?.deleted, true)
        XCTAssertEqual(book.budgetItems?.map(\.id), ["old"])
        XCTAssertEqual(book.transactions.count, 2)
        XCTAssertEqual(book.copyBudget(ledgerId: "l", from: "2026-11", to: "2027-01"), 0)
        try book.removeData(categoryId: "food", today: today)
        XCTAssertEqual(book.transactions.map(\.id), ["t"])
        XCTAssertTrue(book.categories.isEmpty)
        XCTAssertEqual(book.budgetItems, [])
    }

    func testDeleteUnusedCategoryAndSubscriptionBlock() throws {
        var book = try book()
        _ = try book.addCategory(ledgerId: "l", name: "空", kind: .expense, id: "empty")
        try book.deleteCategory(id: "empty", removingData: false, today: today)
        XCTAssertFalse(book.categories.contains { $0.id == "empty" })
        try book.saveSubscription(Subscription(id: "s", ledgerId: "l", name: "s", amountMinor: 100, accountId: "a",
                                               categoryId: "food", rule: Recurrence(startDay: today.description)))
        XCTAssertThrowsError(try book.deleteCategory(id: "food", removingData: true, today: today))
        XCTAssertEqual(book.transactions.count, 2)
    }
}
