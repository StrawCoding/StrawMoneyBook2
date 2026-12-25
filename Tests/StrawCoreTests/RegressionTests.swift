import Foundation
import XCTest
@testable import StrawCore

/// Regressions for the code-review findings.
final class RegressionTests: XCTestCase {

    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("ledger.json")
    }

    private func sampleBook() throws -> LedgerBook {
        var b = LedgerBook()
        _ = try b.addLedger(id: "L", name: "個人")
        _ = try b.addAccount(ledgerId: "L", name: "現金", id: "A")
        _ = try b.addCategory(ledgerId: "L", name: "餐飲", kind: .expense, id: "C")
        return b
    }

    private func add(_ b: inout LedgerBook, _ major: Double, id: String, day: String = "2027-03-01") throws {
        try b.addTransaction(ledgerId: "L", accountId: "A", categoryId: "C", kind: .expense,
                             amountMajor: major, dayKey: day, id: id)
    }

    func testMissingFileLoadsAsNil() throws {
        XCTAssertNil(try LedgerFile.load(from: tempURL()))
    }

    func testSaveThenLoadRoundTrips() throws {
        let url = tempURL()
        let book = try sampleBook()
        try LedgerFile.save(book, to: url)
        XCTAssertEqual(try LedgerFile.load(from: url), book)
    }

    func testBadFilesThrowAndAreLeftUntouched() throws {
        for text in ["", "{not json", #"{"version":1}"#,
                     #"{"version":1,"ledgers":[],"accounts":[],"categories":[],"transactions":[]}"#,
                     #"{"version":99}"#] {
            let url = tempURL()
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
            XCTAssertThrowsError(try LedgerFile.load(from: url), text)
            XCTAssertEqual(try Data(contentsOf: url), Data(text.utf8))
        }
    }

    func testHugeAmountIsRejected() throws {
        var b = try sampleBook()
        XCTAssertThrowsError(try add(&b, 5e16, id: "x")) {
            XCTAssertEqual($0 as? LedgerBookError, .amountTooLarge)
        }
        XCTAssertTrue(b.transactions.isEmpty)
    }

    func testSumsSaturateInsteadOfTrapping() throws {
        var b = try sampleBook()
        try add(&b, 1, id: "a")
        try add(&b, 1, id: "b")
        // Simulate a file that already holds extreme amounts.
        let json = String(data: try JSONEncoder().encode(b), encoding: .utf8)!
            .replacingOccurrences(of: "-100", with: "\(Int64.min)")
        let extreme = try JSONDecoder().decode(LedgerBook.self, from: Data(json.utf8))
        let march = DayRange(period: PayCycle.calendarMonth(year: 2027, month: 3))!
        XCTAssertEqual(extreme.balance(accountId: "A"), Int64.min)
        XCTAssertEqual(extreme.summary(ledgerId: "L", in: march).expenseMinor, Int64.max)
        XCTAssertEqual(extreme.summary(ledgerId: "L", in: march).netMinor, -Int64.max)
    }

    func testSameDayTransactionsAreNewestFirst() throws {
        var b = try sampleBook()
        try add(&b, 1, id: "z-breakfast")
        try add(&b, 2, id: "a-lunch")
        try add(&b, 3, id: "m-dinner")
        try add(&b, 4, id: "older", day: "2027-02-28")
        let range = DayRange(start: CivilDate(year: 2027, month: 2, day: 1), end: CivilDate(year: 2027, month: 3, day: 31))
        XCTAssertEqual(b.transactions(ledgerId: "L", in: range).map(\.id), ["m-dinner", "a-lunch", "z-breakfast", "older"])
    }

    func testTypedOperatorsAndSpacesAreAccepted() {
        for (input, expected) in [("120 + 35", 155.0), ("120×2", 240), ("10÷4", 2.5), ("3 x 4", 12)] {
            XCTAssertEqual(AmountExpression.evaluate(AmountExpression.normalizeSource(input)), expected, input)
        }
    }

    func testErrorsHaveChineseDescriptions() {
        let core: Error = StrawCoreError("amountMinor 必須為大於 0 的數字")
        let book: Error = LedgerBookError.amountTooLarge
        XCTAssertEqual(core.localizedDescription, "amountMinor 必須為大於 0 的數字")
        XCTAssertEqual(book.localizedDescription, "金額超過上限")
    }

    func testOutOfRangeChargeDayStillAnchorsToStartDay() {
        for bad in [0, 32, -1] {
            let item = SubscriptionItem(startDate: CivilDate(year: 2027, month: 1, day: 31), chargeDay: bad)
            let dates = SubscriptionSchedule.chargeDates(through: CivilDate(year: 2027, month: 4, day: 30), item)
            XCTAssertEqual(dates.map(\.description), ["2027-01-31", "2027-02-28", "2027-03-31", "2027-04-30"], "\(bad)")
        }
    }

    func testLongRunningDailySubscriptionIsNotTruncated() {
        let item = SubscriptionItem(startDate: CivilDate(year: 2023, month: 1, day: 1), unit: .day)
        let today = CivilDate(year: 2026, month: 12, day: 25)
        XCTAssertEqual(SubscriptionSchedule.nextChargeDate(item, today: today).description, "2026-12-26")
        XCTAssertEqual(SubscriptionSchedule.chargeDates(through: today, item).last, today)
    }
}
