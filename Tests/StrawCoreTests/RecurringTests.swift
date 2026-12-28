import XCTest
@testable import StrawCore

final class RecurringTests: XCTestCase {
    private func d(_ key: String) -> CivilDate { CivilDate(dayKey: key)! }

    private func book() throws -> LedgerBook {
        var b = LedgerBook()
        _ = try b.addLedger(id: "L", name: "個人")
        try b.saveAccount(id: "A", ledgerId: "L", profile: AccountProfile(name: "現金", openingMinor: 100_000))
        try b.saveAccount(id: "card", ledgerId: "L", profile: AccountProfile(
            name: "卡", kind: .credit, creditLimitMinor: 1_000_000, closeDay: 25, dueDay: 10))
        _ = try b.addCategory(ledgerId: "L", name: "訂閱", kind: .expense, id: "C")
        return b
    }

    func testSubscriptionChargesOnceAndSurvivesDeletion() throws {
        var b = try book()
        try b.saveSubscription(Subscription(id: "s", ledgerId: "L", name: "影音", amountMinor: 390_00,
                                            accountId: "A", categoryId: "C", rule: Recurrence(startDay: "2027-01-31")))
        // Days the app was not opened on are recorded later, each on its own date.
        XCTAssertEqual(b.runDue(today: d("2027-03-01")), 2)
        XCTAssertEqual(b.runDue(today: d("2027-03-31")), 1)
        XCTAssertEqual(b.transactions.map(\.dayKey), ["2027-01-31", "2027-02-28", "2027-03-31"])
        XCTAssertEqual(b.runDue(today: d("2027-03-31")), 0)
        // A deleted charge does not come back.
        try b.deleteTransaction(id: "sub-s-2027-02-28")
        XCTAssertEqual(b.runDue(today: d("2027-04-01")), 0)
    }

    func testArchivedAccountIsNeverCharged() throws {
        var b = try book()
        try b.saveSubscription(Subscription(id: "s", ledgerId: "L", name: "x", amountMinor: 100, accountId: "A",
                                            categoryId: "C", rule: Recurrence(startDay: "2027-01-10")))
        XCTAssertEqual(b.runDue(today: d("2027-01-10")), 1)
        try b.setArchived(true, accountId: "A")
        XCTAssertEqual(b.runDue(today: d("2027-03-15")), 0)
        // Restored without the app having run since: the gap is still dropped.
        try b.setArchived(false, accountId: "A", today: d("2027-05-20"))
        XCTAssertEqual(b.runDue(today: d("2027-05-20")), 0)
        XCTAssertEqual(b.runDue(today: d("2027-06-10")), 1)
        XCTAssertEqual(b.transactions.map(\.dayKey), ["2027-01-10", "2027-06-10"])
    }

    func testPausedAndInvalidRules() throws {
        var b = try book()
        try b.saveSubscription(Subscription(id: "s", ledgerId: "L", name: "x", amountMinor: 100, accountId: "A",
                                            categoryId: "C", rule: Recurrence(startDay: "2027-01-01", paused: true)))
        XCTAssertEqual(b.runDue(today: d("2027-06-01")), 0)
        XCTAssertThrowsError(try b.saveSubscription(Subscription(ledgerId: "L", name: "x", amountMinor: 100,
            accountId: "A", categoryId: "C", rule: Recurrence(startDay: "0001-01-01", unit: "day"))))
    }

    func testJarAutoSaveTransfers() throws {
        var b = try book()
        try b.saveJar(SavingsJar(id: "J", ledgerId: "L", targetMinor: 100_000, autoSourceAccountId: "A",
                                 autoAmountMinor: 1_000, autoRule: Recurrence(startDay: "2027-01-05")), name: "旅行")
        XCTAssertEqual(b.runDue(today: d("2027-02-05")), 2)
        XCTAssertEqual(b.balance(accountId: "J"), 2_000)
        XCTAssertEqual(b.balance(accountId: "A"), 98_000)
        XCTAssertThrowsError(try b.saveJar(SavingsJar(ledgerId: "L", autoSourceAccountId: nil, autoAmountMinor: 1,
                                                      autoRule: Recurrence(startDay: "2027-01-01")), name: "x"))
    }

    func testCardStatement() throws {
        var b = try book()
        func spend(_ major: Double, _ day: String) throws {
            try b.saveTransaction(ledgerId: "L", kind: .expense, accountId: "card", categoryId: "C",
                                  amountMajor: major, dayKey: day)
        }
        try spend(500, "2027-03-20")
        try spend(100, "2027-03-26")   // next statement
        var status = b.cardStatus(accountId: "card", today: d("2027-03-30"))!
        XCTAssertEqual(status.statementCloseDay, d("2027-03-25"))
        XCTAssertEqual(status.statementBalanceMinor, 500_00)
        XCTAssertEqual(status.remainingMinor, 500_00)
        XCTAssertEqual(status.debtMinor, 600_00)
        XCTAssertEqual(status.dueDay, d("2027-04-10"))
        XCTAssertFalse(status.isOverdue)
        try b.saveTransaction(ledgerId: "L", kind: .transfer, accountId: "A", peerAccountId: "card",
                              amountMajor: 200, dayKey: "2027-03-29")
        status = b.cardStatus(accountId: "card", today: d("2027-04-11"))!
        XCTAssertEqual(status.remainingMinor, 300_00)
        XCTAssertTrue(status.isOverdue)
    }
}
