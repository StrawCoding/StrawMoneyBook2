import Foundation
import XCTest
@testable import StrawCore

/// Batch 3 parity: shared daily pool and loan posting signs (expected values from SMB v1.7.8).
final class GoldenBatch3Tests: XCTestCase {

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

    private func int(_ v: Any?) -> Int64? { (v as? NSNumber)?.int64Value }

    /// Labels used by the generator → the same inputs in Swift.
    private func period(_ label: String) -> DayRange {
        switch label {
        case "cal-2027-02": return DayRange(period: PayCycle.calendarMonth(year: 2027, month: 2))!
        case "cal-2028-02": return DayRange(period: PayCycle.calendarMonth(year: 2028, month: 2))!
        case "pay-2027-02": return DayRange(period: PayCycle.period(dayKey: "2027-03-01", payDay: 25)!)!
        case "pay-2027-12": return DayRange(period: PayCycle.period(dayKey: "2027-12-31", payDay: 25)!)!
        default: fatalError("unknown period \(label)")
        }
    }

    private func container(_ label: String) -> PoolContainer {
        switch label {
        case "monthly-roll": return PoolContainer(amountMinor: 10000, periodMode: .monthly, surplusModeRaw: "roll")
        case "monthly-save": return PoolContainer(amountMinor: 10000, periodMode: .monthly, surplusModeRaw: "save")
        case "daily-roll": return PoolContainer(amountMinor: 1000, periodMode: .daily, surplusModeRaw: "roll")
        case "daily-save": return PoolContainer(amountMinor: 1000, periodMode: .daily, surplusModeRaw: "save")
        case "legacy-save-flag": return PoolContainer(amountMinor: 10000, periodMode: .monthly, budgetSaveEnabled: true)
        default: fatalError("unknown container \(label)")
        }
    }

    func testSharedPoolStatsMatchSMB() throws {
        var mismatches: [String] = []
        let cases = try load("golden-pool-stats.json")
        for c in cases {
            let p = period(c["plabel"] as! String)
            let s = SharedPool.stats(
                container: container(c["clabel"] as! String),
                period: p,
                spentPeriodMinor: int(c["spentPeriodMinor"])!,
                spentOnDayMinor: int(c["spentOnDayMinor"])!,
                day: CivilDate(dayKey: c["dayKey"] as! String)!
            )
            let checks: [(String, Bool)] = [
                ("periodBudgetMinor", s.periodBudgetMinor == int(c["periodBudgetMinor"])),
                ("spentBeforeMinor", s.spentBeforeMinor == int(c["spentBeforeMinor"])),
                ("remainingDays", Int64(s.remainingDays) == int(c["remainingDays"])),
                ("todayAllowanceMinor", s.todayAllowanceMinor == int(c["todayAllowanceMinor"])),
                ("todayRemainMinor", s.todayRemainMinor == int(c["todayRemainMinor"])),
                ("periodRemainMinor", s.periodRemainMinor == int(c["periodRemainMinor"])),
                ("isOver", s.isOver == (c["isOver"] as? Bool)),
                ("isPeriodOver", s.isPeriodOver == (c["isPeriodOver"] as? Bool)),
                ("surplusMode", s.surplusMode.rawValue == c["surplusMode"] as? String),
            ]
            for (name, ok) in checks where !ok {
                mismatches.append("\(c["plabel"]!) \(c["clabel"]!) \(c["dayKey"]!) spent \(c["spentPeriodMinor"]!)/\(c["spentOnDayMinor"]!): \(name) mismatch")
            }
        }
        report(mismatches, total: cases.count)
    }

    func testSharedPoolReservedMatchSMB() throws {
        var mismatches: [String] = []
        let cases = try load("golden-pool-reserved.json")
        for c in cases {
            let reserved = SharedPool.reservedMinor(
                container: container(c["clabel"] as! String),
                period: period(c["plabel"] as! String),
                spentPeriodMinor: int(c["spentPeriodMinor"])!,
                spentOnDayMinor: int(c["spentOnDayMinor"])!,
                remainingDaysInclusive: Int(int(c["remainingDaysInclusive"])!),
                includeReferenceDay: c["includeReferenceDay"] as! Bool
            )
            if reserved != int(c["reservedMinor"]) {
                mismatches.append("\(c["plabel"]!) \(c["clabel"]!) \(c["dayKey"]!) ref=\(c["includeReferenceDay"]!): expected \(c["reservedMinor"]!) got \(reserved)")
            }
        }
        report(mismatches, total: cases.count)
    }

    func testLoanPolicyMatchSMB() throws {
        var mismatches: [String] = []
        let cases = try load("golden-loan.json")
        for c in cases {
            guard let fn = c["fn"] as? String else { continue }
            if fn == "shouldBlockLoanOverpayment" {
                let input = c["input"] as! [String: Any]
                let actual = LoanPolicy.isOverpayment(
                    presetInterestMinor: int(input["presetInterestMinor"])!,
                    nextPaidMinor: int(input["nextPaidMinor"])!,
                    targetTotalMinor: int(input["targetTotalMinor"])!
                )
                if actual != (c["expected"] as? Bool) { mismatches.append("\(input): expected \(c["expected"]!) got \(actual)") }
                continue
            }
            let direction = LoanDirection(rawValue: c["direction"] as! String)!
            let value = (c["amountMinor"] as! NSNumber).doubleValue
            let exp = c["expected"] as! [String: Any]
            do {
                let actual: MinorAmount
                switch fn {
                case "toLoanOpenPrincipalMinor": actual = try LoanPolicy.openPrincipal(direction: direction, principalMinor: value)
                case "toLoanRepaymentPrincipalMinor": actual = try LoanPolicy.repaymentPrincipal(direction: direction, componentMinor: value)
                case "toLoanRepaymentInterestMinor": actual = try LoanPolicy.repaymentInterest(direction: direction, componentMinor: value)
                default: mismatches.append("unknown \(fn)"); continue
                }
                if let ok = exp["ok"] as? NSNumber {
                    if actual != ok.int64Value { mismatches.append("\(fn)(\(direction),\(value)): expected \(ok) got \(actual)") }
                } else {
                    mismatches.append("\(fn)(\(direction),\(value)): expected error \(exp["error"] ?? "") got \(actual)")
                }
            } catch {
                if (exp["error"] as? String) != (error as? StrawCoreError)?.message {
                    mismatches.append("\(fn)(\(direction),\(value)): expected \(exp) got «\(error)»")
                }
            }
        }
        report(mismatches, total: cases.count)
    }
}
