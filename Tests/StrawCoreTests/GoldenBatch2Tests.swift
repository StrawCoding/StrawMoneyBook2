import Foundation
import XCTest
@testable import StrawCore

/// Batch 2 parity: credit-card statement periods, due dates, and standalone daily-average budgets.
/// Expected values come from SMB v1.7.8 (tools/export-golden.mjs).
final class GoldenBatch2Tests: XCTestCase {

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

    private func civil(_ key: Any?) -> CivilDate? {
        guard let s = key as? String else { return nil }
        return CivilDate(dayKey: s)
    }

    func testCreditStatementPeriodsMatchSMB() throws {
        var mismatches: [String] = []
        let cases = try load("golden-credit-period.json")
        for c in cases {
            guard let posted = civil(c["postedDay"]),
                  let closeDay = (c["closeDay"] as? NSNumber)?.intValue else {
                mismatches.append("bad row \(c)"); continue
            }
            let p = CreditPeriod.period(containing: posted, closeDay: closeDay)
            let ok = p.start.description == c["start"] as? String
                && p.endExclusive.description == c["endExclusive"] as? String
                && p.closeDay.description == c["closeDayDate"] as? String
            if !ok {
                mismatches.append("posted \(posted) close \(closeDay): expected \(c["start"] ?? ""),\(c["endExclusive"] ?? ""),\(c["closeDayDate"] ?? "") got \(p.start),\(p.endExclusive),\(p.closeDay)")
            }
        }
        report(mismatches, total: cases.count)
    }

    func testCreditDueAndRemainingMatchSMB() throws {
        var mismatches: [String] = []
        let cases = try load("golden-credit-due.json")
        var checked = 0
        for c in cases {
            guard let fn = c["fn"] as? String else { continue }
            checked += 1
            switch fn {
            case "computeDueOn":
                let due = CreditPeriod.dueDate(
                    closeDate: civil(c["closeDate"])!,
                    paymentDueDay: (c["dueDay"] as! NSNumber).intValue
                ).description
                if due != c["expected"] as? String { mismatches.append("dueOn \(c): got \(due)") }
            case "computeRemainingMinor":
                let input = c["input"] as! [String: Any]
                let v = CreditPeriod.remainingMinor(
                    closingBalanceMinor: (input["closingBalanceMinor"] as! NSNumber).int64Value,
                    paidMinor: (input["paidMinor"] as! NSNumber).int64Value,
                    openLiabilityMinor: (input["openLiabilityMinor"] as! NSNumber).int64Value,
                    isOpen: (input["status"] as? String) == "open"
                )
                if v != (c["expected"] as! NSNumber).int64Value { mismatches.append("remaining \(input): got \(v)") }
            case "derivePaidMinorFromAllocations":
                // Allocation sum: only positive amounts count (SMB derivePaidMinorFromAllocations).
                let rows = c["input"] as? [[String: Any]] ?? []
                let total = rows.reduce(Int64(0)) { acc, row in
                    let raw = (row["amount_minor"] ?? row["amountMinor"]) as? NSNumber
                    let amount = raw.map { Int64($0.doubleValue.rounded(.toNearestOrAwayFromZero)) } ?? 0
                    return acc + (amount > 0 ? amount : 0)
                }
                if total != (c["expected"] as! NSNumber).int64Value { mismatches.append("paid \(rows): got \(total)") }
            case "normalizeCloseDay", "normalizeDueDay":
                let raw = c["input"] as? NSNumber
                let v = CreditPeriod.normalizeDay(raw.map { Int($0.doubleValue.rounded(.toNearestOrAwayFromZero)) }, fallback: fn == "normalizeCloseDay" ? 25 : 15)
                if v != (c["expected"] as! NSNumber).intValue { mismatches.append("\(fn) \(String(describing: c["input"])): got \(v)") }
            default:
                mismatches.append("unknown fn \(fn)")
            }
        }
        report(mismatches, total: checked)
    }

    func testDailyAverageRulesMatchSMB() throws {
        var mismatches: [String] = []
        let cases = try load("golden-daily-rules.json")
        for c in cases {
            let unit = c["unit"] as? String
            let values = (c["values"] as? [Any] ?? []).map { ($0 as? NSNumber)?.doubleValue ?? Double($0 as? String ?? "") ?? .nan }
            let rule = DailyBudgetRule.make(unit: unit, values: values)
            let expectedNormalized = (c["normalizedValues"] as? [NSNumber] ?? []).map { $0.intValue }
            let actualNormalized: [Int]
            switch rule {
            case .none: actualNormalized = []
            case .weekday(let d), .monthday(let d): actualNormalized = d
            }
            // SMB keeps values for unit "none" (e.g. [1,2]) but never uses them: isActive is always false.
            // SMB2 drops them, so compare normalized values only for real rules.
            if unit != "none", actualNormalized != expectedNormalized {
                mismatches.append("\(unit ?? "nil") normalize: expected \(expectedNormalized) got \(actualNormalized)")
            }
            for (day, active) in c["activeByDay"] as? [String: Bool] ?? [:] {
                guard let d = CivilDate(dayKey: day) else { mismatches.append("bad day \(day)"); continue }
                if DailyBudget.isActive(rule: rule, on: d) != active {
                    mismatches.append("\(unit ?? "nil") \(expectedNormalized) on \(day): expected \(active)")
                }
            }
        }
        report(mismatches, total: cases.reduce(0) { $0 + (($1["activeByDay"] as? [String: Bool])?.count ?? 0) })
    }

    func testDailyMetricsMatchSMB() throws {
        let items = [
            DailyBudget.Item(categoryId: "food", amountMinor: 300,
                             rule: .weekday([1, 2, 3, 4, 5])),
            DailyBudget.Item(categoryId: "fun", amountMinor: 150,
                             rule: .monthday([1, 15])),
        ]
        let spent = [
            DailyBudget.SpentRow(categoryId: "food", day: CivilDate(year: 2027, month: 3, day: 1), spentMinor: 120),
            DailyBudget.SpentRow(categoryId: "food", day: CivilDate(year: 2027, month: 3, day: 1), spentMinor: 30),
            DailyBudget.SpentRow(categoryId: "fun", day: CivilDate(year: 2027, month: 3, day: 15), spentMinor: 200),
            DailyBudget.SpentRow(categoryId: "fun", day: CivilDate(year: 2027, month: 3, day: 2), spentMinor: 999),
        ]
        // Expected values copied from golden-daily-metrics.json (SMB output).
        let expected: [(String, Int64, Int64, Int64)] = [
            ("2027-03-01", 450, 150, 300),
            ("2027-03-02", 300, 0, 300),
            ("2027-03-06", 0, 0, 0),
            ("2027-03-15", 450, 200, 250),
            ("2027-03-31", 300, 0, 300),
        ]
        for (key, planned, spentMinor, remain) in expected {
            let m = DailyBudget.metrics(day: CivilDate(dayKey: key)!, items: items, spentRows: spent)
            XCTAssertEqual(m.plannedMinor, planned, key)
            XCTAssertEqual(m.spentOnDayMinor, spentMinor, key)
            XCTAssertEqual(m.remainMinor, remain, key)
        }
    }
}
