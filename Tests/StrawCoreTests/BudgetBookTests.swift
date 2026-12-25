import XCTest
@testable import StrawCore

final class BudgetBookTests: XCTestCase {
    private let march = DayRange(period: PayCycle.calendarMonth(year: 2027, month: 3))!

    private func book() throws -> LedgerBook {
        var b = LedgerBook()
        _ = try b.addLedger(id: "L", name: "個人")
        _ = try b.addAccount(ledgerId: "L", name: "現金", id: "A")
        for id in ["food", "bus"] {
            _ = try b.addCategory(ledgerId: "L", name: id, kind: .expense, id: id)
        }
        return b
    }

    private func spend(_ b: inout LedgerBook, _ cat: String, _ major: Double, _ day: String, counted: Bool = true) throws {
        try b.saveTransaction(ledgerId: "L", kind: .expense, accountId: "A", categoryId: cat, amountMajor: major,
                              dayKey: day, extras: TransactionExtras(includeInBudget: counted))
    }

    func testOverviewFixedAndDaily() throws {
        var b = try book()
        try b.saveBudgetItem(BudgetItem(id: "1", ledgerId: "L", periodKey: "2027-03", categoryId: "food",
                                        amountMinor: 10_000, isDaily: true, ruleUnit: .weekday, ruleValues: [1]))
        try b.saveBudgetItem(BudgetItem(id: "2", ledgerId: "L", periodKey: "2027-03", categoryId: "bus", amountMinor: 30_000))
        try spend(&b, "food", 80, "2027-03-01")          // a Monday
        try spend(&b, "bus", 50, "2027-03-02")
        try spend(&b, "bus", 999, "2027-03-03", counted: false)
        try spend(&b, "food", 1, "2027-04-05")
        let o = b.budgetOverview(ledgerId: "L", periodKey: "2027-03", range: march)
        XCTAssertEqual(o.budgetMinor, 5 * 10_000 + 30_000)   // five Mondays in March 2027
        XCTAssertEqual(o.spentMinor, 13_000)
        XCTAssertEqual(o.remainMinor, 67_000)
        let monday = b.dailyBudget(ledgerId: "L", periodKey: "2027-03", day: CivilDate(year: 2027, month: 3, day: 1))
        XCTAssertEqual(monday.plannedMinor, 10_000)
        XCTAssertEqual(monday.remainMinor, 2_000)
    }

    func testRejectsBadItemsAndCopyReplacesThePeriod() throws {
        var b = try book()
        let base = BudgetItem(id: "1", ledgerId: "L", periodKey: "2027-02", categoryId: "food", amountMinor: 100)
        try b.saveBudgetItem(base)
        XCTAssertThrowsError(try b.saveBudgetItem(BudgetItem(ledgerId: "L", periodKey: "2027-02", categoryId: "food", amountMinor: 1)))
        XCTAssertThrowsError(try b.saveBudgetItem(BudgetItem(ledgerId: "L", periodKey: "2027-02", categoryId: "bus", amountMinor: 0)))
        XCTAssertThrowsError(try b.saveBudgetItem(BudgetItem(ledgerId: "L", periodKey: "2027-02", categoryId: "bus",
                                                             amountMinor: 1, isDaily: true, ruleUnit: .weekday)))
        XCTAssertEqual(b.copyBudget(ledgerId: "L", from: "2027-02", to: "2027-03"), 1)
        // SMB replaces the target period, so copying again gives the same result.
        XCTAssertEqual(b.copyBudget(ledgerId: "L", from: "2027-02", to: "2027-03"), 1)
        XCTAssertEqual(b.budgetItems(ledgerId: "L", periodKey: "2027-03").count, 1)
    }

    func testBreakdown() throws {
        var b = try book()
        try spend(&b, "food", 30, "2027-03-01")
        try spend(&b, "bus", 10, "2027-03-01")
        let result = b.breakdown(ledgerId: "L", kind: .expense, range: march)
        XCTAssertEqual(result.total, 4_000)
        XCTAssertEqual(result.shares.map(\.categoryId), ["food", "bus"])
        XCTAssertEqual(result.shares[0].ratio, 0.75, accuracy: 0.0001)
    }

    func testFileWithoutBudgetsStillLoads() throws {
        let json = #"{"version":2,"ledgers":[{"id":"L","name":"個人"}],"accounts":[],"categories":[],"transactions":[]}"#
        XCTAssertNil(try JSONDecoder().decode(LedgerBook.self, from: Data(json.utf8)).budgetItems)
    }
}
