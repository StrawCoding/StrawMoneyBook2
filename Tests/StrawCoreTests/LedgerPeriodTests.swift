import Foundation
import XCTest
@testable import StrawCore

final class LedgerPeriodTests: XCTestCase {

    private func book() throws -> LedgerBook {
        var b = LedgerBook()
        _ = try b.addLedger(id: "L1", name: "個人")
        return b
    }

    func testDefaultsToCalendarMonth() throws {
        let b = try book()
        let r = b.period(ledgerId: "L1", containing: CivilDate(year: 2028, month: 2, day: 15))!
        XCTAssertEqual(r.start.description, "2028-02-01")
        XCTAssertEqual(r.end.description, "2028-02-29")
    }

    func testPayCyclePeriodWhenPayDaySet() throws {
        var b = try book()
        try b.setPayDay(25, ledgerId: "L1")
        // Pay day 25: 2027-03-15 falls in 2027-02-25 ... 2027-03-24.
        let r = b.period(ledgerId: "L1", containing: CivilDate(year: 2027, month: 3, day: 15))!
        XCTAssertEqual(r.start.description, "2027-02-25")
        XCTAssertEqual(r.end.description, "2027-03-24")
        // The pay day itself starts the new period.
        let boundary = b.period(ledgerId: "L1", containing: CivilDate(year: 2027, month: 3, day: 25))!
        XCTAssertEqual(boundary.start.description, "2027-03-25")
    }

    func testClearingPayDayReturnsToCalendarMonth() throws {
        var b = try book()
        try b.setPayDay(25, ledgerId: "L1")
        try b.setPayDay(nil, ledgerId: "L1")
        XCTAssertNil(b.ledgers[0].payDay)
    }

    func testRejectsOutOfRangePayDay() throws {
        var b = try book()
        XCTAssertThrowsError(try b.setPayDay(0, ledgerId: "L1")) {
            XCTAssertEqual($0 as? LedgerBookError, .invalidPayDay(0))
        }
        XCTAssertThrowsError(try b.setPayDay(32, ledgerId: "L1"))
        XCTAssertThrowsError(try b.setPayDay(5, ledgerId: "nope"))
    }

    /// Files saved before the pay-day field existed must still load.
    func testOldJSONWithoutPayDayStillDecodes() throws {
        let old = #"{"version":1,"ledgers":[{"id":"L1","name":"個人"}],"accounts":[],"categories":[],"transactions":[]}"#
        let book = try JSONDecoder().decode(LedgerBook.self, from: Data(old.utf8))
        XCTAssertEqual(book.ledgers, [Ledger(id: "L1", name: "個人", payDay: nil)])
    }
}
