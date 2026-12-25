import Foundation
import XCTest
@testable import StrawCore

/// Subscription schedule parity (expected values from SMB v1.7.8).
final class GoldenBatch4Tests: XCTestCase {

    private func load(_ name: String) throws -> [[String: Any]] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
            .appendingPathComponent(name)
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        return try XCTUnwrap(object as? [[String: Any]])
    }

    private func report(_ mismatches: [String], total: Int, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertGreaterThan(total, 0, file: file, line: line)
        XCTAssertTrue(
            mismatches.isEmpty,
            "\(mismatches.count)/\(total) mismatches:\n" + mismatches.prefix(20).joined(separator: "\n"),
            file: file,
            line: line
        )
    }

    private func date(_ s: String) -> CivilDate { CivilDate(dayKey: s)! }

    func testIntervalChainMatchesSMB() throws {
        var mismatches: [String] = []
        let cases = try load("golden-subscription-chain.json")
        for c in cases {
            let base = c["base"] as! String
            let unit = SubscriptionUnit(raw: c["unit"] as? String)
            let value = (c["value"] as! NSNumber).intValue
            let chargeDay = (c["chargeDay"] as? NSNumber)?.intValue
            var cur = date(base)
            for (i, expected) in (c["steps"] as! [String]).enumerated() {
                cur = SubscriptionSchedule.addInterval(from: cur, value: value, unit: unit, chargeDay: chargeDay)
                if cur.description != expected {
                    mismatches.append("\(base) \(unit) x\(value) chargeDay=\(chargeDay.map(String.init) ?? "nil") step \(i + 1): expected \(expected) got \(cur)")
                    break
                }
            }
        }
        report(mismatches, total: cases.count)
    }

    func testNextAndListChargeDatesMatchSMB() throws {
        var mismatches: [String] = []
        let cases = try load("golden-subscription-schedule.json")
        for c in cases {
            let chargeDay = (c["chargeDay"] as? NSNumber)?.intValue
            let item = SubscriptionItem(
                startDate: date(c["startDate"] as! String),
                intervalValue: 1,
                unit: .month,
                chargeDay: chargeDay,
                paused: (c["paused"] as? Bool) ?? false
            )
            let now = date(c["now"] as? String ?? "2027-12-01")
            // SMB drifts for a month-end start with no charge day; SMB2 intentionally does not (see below).
            if chargeDay == nil && item.startDate.day > 28 { continue }
            let list = SubscriptionSchedule.chargeDates(through: now, item).map(\.description)
            if list != (c["list"] as! [String]) {
                mismatches.append("\(c["startDate"]!) cd=\(chargeDay ?? 0) now=\(now): list expected \(c["list"]!) got \(list)")
            }
            if let next = c["next"] as? String {
                let actual = SubscriptionSchedule.nextChargeDate(item, today: now).description
                if actual != next { mismatches.append("\(c["startDate"]!) cd=\(chargeDay ?? 0) now=\(now): next expected \(next) got \(actual)") }
            }
        }
        report(mismatches, total: cases.count)
    }

    func testChargeDayNormalizationMatchesSMB() throws {
        var mismatches: [String] = []
        let fallback = date("2027-02-10")
        let cases = try load("golden-subscription-chargeday.json")
        for c in cases {
            // JSON null / non-numeric strings both mean "no number" for the JS Number() path.
            let input: Double? = (c["input"] as? NSNumber)?.doubleValue
            let actual = SubscriptionSchedule.normalizeChargeDay(input, fallback: fallback)
            if actual != (c["expected"] as! NSNumber).intValue {
                mismatches.append("input \(String(describing: c["input"])): expected \(c["expected"]!) got \(actual)")
            }
        }
        report(mismatches, total: cases.count)
    }

    /// SMB2 fix: a month-end start without a charge day keeps the start day instead of drifting to 28.
    func testAnchoredMonthlyScheduleDoesNotDrift() {
        let item = SubscriptionItem(startDate: date("2027-01-31"), intervalValue: 1, unit: .month)
        let dates = SubscriptionSchedule.chargeDates(through: date("2027-06-30"), item).map(\.description)
        XCTAssertEqual(dates, ["2027-01-31", "2027-02-28", "2027-03-31", "2027-04-30", "2027-05-31", "2027-06-30"])
        XCTAssertEqual(SubscriptionSchedule.nextChargeDate(item, today: date("2027-06-30")).description, "2027-07-31")
    }

    func testAnchoredYearlyScheduleKeepsLeapDayAnchor() {
        // Feb 29 start: non-leap years clamp to Feb 28, leap years return to Feb 29.
        let item = SubscriptionItem(startDate: date("2028-02-29"), intervalValue: 1, unit: .year)
        let dates = SubscriptionSchedule.chargeDates(through: date("2032-03-01"), item).map(\.description)
        XCTAssertEqual(dates, ["2028-02-29", "2029-02-28", "2030-02-28", "2031-02-28", "2032-02-29"])
    }

    func testExplicitChargeDayStillWinsOverAnchor() {
        let item = SubscriptionItem(startDate: date("2027-01-31"), intervalValue: 1, unit: .month, chargeDay: 15)
        let dates = SubscriptionSchedule.chargeDates(through: date("2027-03-20"), item).map(\.description)
        XCTAssertEqual(dates, ["2027-01-31", "2027-02-15", "2027-03-15"])
    }
}
