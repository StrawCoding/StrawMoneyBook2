import Foundation
import XCTest
@testable import StrawCore

final class LedgerBookTests: XCTestCase {

    private struct Fixture {
        var book = LedgerBook()
        let ledger: Ledger
        let cash: Account
        let card: Account
        let food: LedgerCategory
        let salary: LedgerCategory
    }

    private func makeFixture() throws -> Fixture {
        var book = LedgerBook()
        let ledger = try book.addLedger(id: "L1", name: "個人")
        let cash = try book.addAccount(ledgerId: ledger.id, name: "現金", openingMinor: 100_000, id: "A1")
        let card = try book.addAccount(ledgerId: ledger.id, name: "信用卡", id: "A2")
        let food = try book.addCategory(ledgerId: ledger.id, name: "餐飲", kind: .expense, id: "C1")
        let salary = try book.addCategory(ledgerId: ledger.id, name: "薪水", kind: .income, id: "C2")
        return Fixture(book: book, ledger: ledger, cash: cash, card: card, food: food, salary: salary)
    }

    func testMoneyScaleIsTwoDecimals() throws {
        XCTAssertEqual(try MoneyScale.minor(fromMajor: 12.5), 1250)
        XCTAssertEqual(try MoneyScale.minor(fromMajor: 0.1 + 0.2), 30)   // float noise must not leak
        // 1.005 * 100 = 100.49999999999999 in IEEE-754, so SMB's Math.round gives 100 (not 101).
        XCTAssertEqual(try MoneyScale.minor(fromMajor: 1.005), 100)
    }

    func testExpenseIsNegativeAndIncomeIsPositive() throws {
        var f = try makeFixture()
        let e = try f.book.addTransaction(ledgerId: "L1", accountId: "A1", categoryId: "C1", kind: .expense,
                                          amountMajor: 12.5, dayKey: "2027-03-01", id: "T1")
        let i = try f.book.addTransaction(ledgerId: "L1", accountId: "A1", categoryId: "C2", kind: .income,
                                          amountMajor: 100, dayKey: "2027-03-01", id: "T2")
        XCTAssertEqual(e.amountMinor, -1250)
        XCTAssertEqual(i.amountMinor, 10_000)
    }

    func testBalanceIsOpeningPlusTransactions() throws {
        var f = try makeFixture()
        try f.book.addTransaction(ledgerId: "L1", accountId: "A1", categoryId: "C1", kind: .expense,
                                  amountMajor: 250, dayKey: "2027-03-01")
        try f.book.addTransaction(ledgerId: "L1", accountId: "A1", categoryId: "C2", kind: .income,
                                  amountMajor: 1000, dayKey: "2027-03-02", id: "T-inc")
        XCTAssertEqual(f.book.balance(accountId: "A1"), 100_000 - 25_000 + 100_000)
        XCTAssertEqual(f.book.balance(accountId: "A2"), 0)

        try f.book.deleteTransaction(id: "T-inc")
        XCTAssertEqual(f.book.balance(accountId: "A1"), 100_000 - 25_000)
    }

    func testSummaryUsesPayCycleBoundaries() throws {
        var f = try makeFixture()
        // Pay day 25: period for 2027-03-15 is 2027-02-25 ... 2027-03-24.
        let period = PayCycle.period(dayKey: "2027-03-15", payDay: 25)!
        XCTAssertEqual(period.startDate, "2027-02-25")
        XCTAssertEqual(period.endDate, "2027-03-24")
        let range = DayRange(period: period)!

        for (day, major) in [("2027-02-24", 900.0), ("2027-02-25", 10.0), ("2027-03-24", 20.0), ("2027-03-25", 700.0)] {
            try f.book.addTransaction(ledgerId: "L1", accountId: "A1", categoryId: "C1", kind: .expense,
                                      amountMajor: major, dayKey: day)
        }
        try f.book.addTransaction(ledgerId: "L1", accountId: "A1", categoryId: "C2", kind: .income,
                                  amountMajor: 500, dayKey: "2027-03-01")

        let s = f.book.summary(ledgerId: "L1", in: range)
        XCTAssertEqual(s.expenseMinor, 3000)   // 10 + 20 only
        XCTAssertEqual(s.incomeMinor, 50_000)
        XCTAssertEqual(s.netMinor, 47_000)
    }

    func testSummaryIsScopedToLedger() throws {
        var f = try makeFixture()
        let other = try f.book.addLedger(id: "L2", name: "專案")
        let otherCash = try f.book.addAccount(ledgerId: other.id, name: "專案現金", id: "A3")
        let otherFood = try f.book.addCategory(ledgerId: other.id, name: "材料", kind: .expense, id: "C3")
        try f.book.addTransaction(ledgerId: "L1", accountId: "A1", categoryId: "C1", kind: .expense,
                                  amountMajor: 5, dayKey: "2027-03-01")
        try f.book.addTransaction(ledgerId: other.id, accountId: otherCash.id, categoryId: otherFood.id,
                                  kind: .expense, amountMajor: 7, dayKey: "2027-03-01")
        let range = DayRange(start: CivilDate(year: 2027, month: 3, day: 1), end: CivilDate(year: 2027, month: 3, day: 31))
        XCTAssertEqual(f.book.summary(ledgerId: "L1", in: range).expenseMinor, 500)
        XCTAssertEqual(f.book.summary(ledgerId: "L2", in: range).expenseMinor, 700)
    }

    func testRejectsInvalidInput() throws {
        var f = try makeFixture()
        XCTAssertThrowsError(try f.book.addTransaction(ledgerId: "L1", accountId: "A1", categoryId: "C2",
                                                       kind: .expense, amountMajor: 1, dayKey: "2027-03-01")) {
            XCTAssertEqual($0 as? LedgerBookError, .kindMismatch(category: .income, transaction: .expense))
        }
        XCTAssertThrowsError(try f.book.addTransaction(ledgerId: "L1", accountId: "A1", categoryId: "C1",
                                                       kind: .expense, amountMajor: 0, dayKey: "2027-03-01"))
        XCTAssertThrowsError(try f.book.addTransaction(ledgerId: "L1", accountId: "A1", categoryId: "C1",
                                                       kind: .expense, amountMajor: 1, dayKey: "2027-02-30")) {
            XCTAssertEqual($0 as? LedgerBookError, .invalidDay("2027-02-30"))
        }
        XCTAssertThrowsError(try f.book.addTransaction(ledgerId: "L2", accountId: "A1", categoryId: "C1",
                                                       kind: .expense, amountMajor: 1, dayKey: "2027-03-01"))
        XCTAssertThrowsError(try f.book.addAccount(ledgerId: "L1", name: "   ")) {
            XCTAssertEqual($0 as? LedgerBookError, .emptyName)
        }
        XCTAssertThrowsError(try f.book.addAccount(ledgerId: "nope", name: "x"))
        XCTAssertThrowsError(try f.book.deleteTransaction(id: "missing"))
    }

    func testCodableRoundTripKeepsEverything() throws {
        var f = try makeFixture()
        try f.book.addTransaction(ledgerId: "L1", accountId: "A1", categoryId: "C1", kind: .expense,
                                  amountMajor: 33.33, dayKey: "2027-03-01", note: "午餐")
        let data = try JSONEncoder().encode(f.book)
        let decoded = try JSONDecoder().decode(LedgerBook.self, from: data)
        XCTAssertEqual(decoded, f.book)
        XCTAssertEqual(decoded.version, LedgerBook.currentVersion)
    }
}
