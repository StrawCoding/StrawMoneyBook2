import Foundation
import XCTest
@testable import StrawCore

/// Parity tests: every expected value was produced by running the real SMB v1.7.8 JavaScript
/// (see tools/export-golden.mjs). SMB2 must reproduce them exactly.
final class GoldenParityTests: XCTestCase {

    // MARK: - Fixture loading

    private func load(_ name: String) throws -> [[String: Any]] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
            .appendingPathComponent(name)
        let data = try Data(contentsOf: url)
        let object = try JSONSerialization.jsonObject(with: data)
        return try XCTUnwrap(object as? [[String: Any]], "fixture \(name) must be an array of objects")
    }

    /// Reports up to 20 mismatches so one run shows the pattern, not just the first case.
    private func assertNoMismatches(_ mismatches: [String], total: Int, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertGreaterThan(total, 0, "fixture produced no cases", file: file, line: line)
        XCTAssertTrue(
            mismatches.isEmpty,
            "\(mismatches.count)/\(total) mismatches:\n" + mismatches.prefix(20).joined(separator: "\n"),
            file: file,
            line: line
        )
    }

    /// Mirrors JS `Number(x)` for the input shapes present in fixtures (number, numeric string, else nil).
    private func jsNumber(_ value: Any?) -> Double? {
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { return 0 }
            return Double(t)
        }
        return nil
    }

    /// Expected JSON is either {"ok": value} or {"error": message}.
    private func expectation(_ raw: Any?) -> (ok: Any?, error: String?) {
        guard let dict = raw as? [String: Any] else { return (nil, "<bad fixture>") }
        if let err = dict["error"] as? String { return (nil, err) }
        return (dict["ok"], nil)
    }

    private func describeError(_ error: Error) -> String {
        (error as? StrawCoreError)?.message ?? "\(error)"
    }

    private func numEqual(_ actual: Int64, _ expected: Any?) -> Bool {
        guard let n = expected as? NSNumber else { return false }
        return Double(actual) == n.doubleValue
    }

    // MARK: - Money

    func testMoneyPrimitivesMatchSMB() throws {
        var mismatches: [String] = []
        let cases = try load("golden-money.json")
        for c in cases {
            let fn = c["fn"] as? String ?? ""
            let input = jsNumber(c["input"])
            let exp = expectation(c["expected"])
            do {
                let actual: Int64
                switch fn {
                case "normalizeMinor": actual = try Minor.normalize(input)
                case "absoluteMinor": actual = try Minor.absolute(input)
                case "negateMinor": actual = try Minor.negate(input)
                case "assertNonNegativeMinor": actual = try Minor.assertNonNegative(input)
                case "assertPositiveMinor": actual = try Minor.assertPositive(input)
                case "assertNonZeroMinor":
                    // Raw passthrough in SMB: compare as Double, not normalized.
                    let raw = try Minor.assertNonZero(input)
                    if let err = exp.error {
                        mismatches.append("\(fn)(\(String(describing: c["input"]))) expected error «\(err)» got \(raw)")
                    } else if let n = exp.ok as? NSNumber, n.doubleValue != raw {
                        mismatches.append("\(fn)(\(String(describing: c["input"]))) expected \(n) got \(raw)")
                    }
                    continue
                default: mismatches.append("unknown fn \(fn)"); continue
                }
                if let err = exp.error {
                    mismatches.append("\(fn)(\(String(describing: c["input"]))) expected error «\(err)» got \(actual)")
                } else if !numEqual(actual, exp.ok) {
                    mismatches.append("\(fn)(\(String(describing: c["input"]))) expected \(String(describing: exp.ok)) got \(actual)")
                }
            } catch {
                if exp.error != describeError(error) {
                    mismatches.append("\(fn)(\(String(describing: c["input"]))) expected \(exp.error ?? String(describing: exp.ok)) got error «\(describeError(error))»")
                }
            }
        }
        assertNoMismatches(mismatches, total: cases.count)
    }

    // MARK: - Amount expression

    func testAmountExpressionMatchesSMB() throws {
        var mismatches: [String] = []
        let cases = try load("golden-expression.json")
        for c in cases {
            if let input = c["input"] as? String {
                let expected = c["expected"]
                let actual = AmountExpression.evaluate(input)
                let ok: Bool
                if expected is NSNull || expected == nil {
                    ok = actual == nil
                } else if let n = expected as? NSNumber {
                    ok = actual.map { $0 == n.doubleValue } ?? false
                } else {
                    ok = false
                }
                if !ok { mismatches.append("evaluate(\(input)) expected \(String(describing: expected)) got \(String(describing: actual))") }
            } else if let raw = c["normalizeInput"] as? String {
                let actual = AmountExpression.normalizeSource(raw)
                if actual != c["expectedNormalized"] as? String {
                    mismatches.append("normalize(\(raw)) expected \(String(describing: c["expectedNormalized"])) got \(actual)")
                }
            }
        }
        assertNoMismatches(mismatches, total: cases.count)
    }

    // MARK: - Posting

    func testPostingSignsMatchSMB() throws {
        var mismatches: [String] = []
        let cases = try load("golden-posting.json")
        var checked = 0
        for c in cases {
            guard let fn = c["fn"] as? String, fn != "toTransferLegAmounts" else { continue }
            checked += 1
            let type = c["type"] as? String
            let amount = jsNumber(c["amountMinor"])
            let exp = expectation(c["expected"])
            do {
                let actual = fn == "toSignedIncomeExpenseMinor"
                    ? try Posting.signedIncomeExpense(type: type, amountMinor: amount)
                    : try Posting.signedManualUpdate(type: type, amountMinor: amount)
                if exp.error != nil || !numEqual(actual, exp.ok) {
                    mismatches.append("\(fn)(\(type ?? "nil"), \(String(describing: c["amountMinor"]))) expected \(exp.error ?? String(describing: exp.ok)) got \(actual)")
                }
            } catch {
                if exp.error != describeError(error) {
                    mismatches.append("\(fn)(\(type ?? "nil"), \(String(describing: c["amountMinor"]))) expected \(exp.error ?? String(describing: exp.ok)) got «\(describeError(error))»")
                }
            }
        }
        assertNoMismatches(mismatches, total: checked)
    }

    func testTransferLegsMatchSMB() throws {
        var mismatches: [String] = []
        let cases = try load("golden-posting.json").filter { ($0["fn"] as? String) == "toTransferLegAmounts" }
        for c in cases {
            let input = c["input"] as? [String: Any] ?? [:]
            let exp = expectation(c["expected"])
            do {
                let legs = try TransferLegs.make(
                    amountMinor: jsNumber(input["amountMinor"]),
                    sourceExtraMinor: jsNumber(input["sourceExtraMinor"]),
                    toAmountMinor: jsNumber(input["toAmountMinor"])
                )
                guard let ok = exp.ok as? [String: Any] else {
                    mismatches.append("\(input) expected error «\(exp.error ?? "")» got legs \(legs)")
                    continue
                }
                let same = numEqual(legs.amountMinor, ok["amountMinor"])
                    && numEqual(legs.sourceExtraMinor, ok["sourceExtraMinor"])
                    && numEqual(legs.outAmountMinor, ok["outAmountMinor"])
                    && numEqual(legs.toAmountMinor, ok["toAmountMinor"])
                if !same { mismatches.append("\(input) expected \(ok) got \(legs)") }
            } catch {
                if exp.error != describeError(error) {
                    mismatches.append("\(input) expected \(exp.error ?? String(describing: exp.ok)) got «\(describeError(error))»")
                }
            }
        }
        assertNoMismatches(mismatches, total: cases.count)
    }

    // MARK: - Pay cycle and calendar

    func testPayCyclePeriodsMatchSMB() throws {
        var mismatches: [String] = []
        let cases = try load("golden-paycycle.json")
        for c in cases {
            guard let dateKey = c["dateKey"] as? String,
                  let payDay = (c["payDay"] as? NSNumber)?.intValue else {
                mismatches.append("bad fixture row \(c)"); continue
            }
            guard let p = PayCycle.period(dayKey: dateKey, payDay: payDay) else {
                mismatches.append("\(dateKey) payDay=\(payDay) returned nil"); continue
            }
            let fields: [(String, String, String?)] = [
                ("startDate", p.startDate, c["startDate"] as? String),
                ("endDate", p.endDate, c["endDate"] as? String),
                ("nextPayDate", p.nextPayDate ?? "", c["nextPayDate"] as? String),
                ("key", p.key, c["key"] as? String),
                ("label", p.label, c["label"] as? String),
            ]
            for (name, actual, expected) in fields where actual != expected {
                mismatches.append("\(dateKey) payDay=\(payDay) \(name): expected \(expected ?? "nil") got \(actual)")
            }
        }
        assertNoMismatches(mismatches, total: cases.count)
    }

    func testCalendarPeriodsMatchSMB() throws {
        var mismatches: [String] = []
        let cases = try load("golden-calendar.json")
        for c in cases {
            guard let monthKey = c["monthKey"] as? String else { continue }
            let parts = monthKey.split(separator: "-")
            let p = PayCycle.calendarMonth(year: Int(parts[0])!, month: Int(parts[1])!)
            let expectedKey = c["key"] as? String
            if p.key != expectedKey || p.startDate != c["startDate"] as? String || p.endDate != c["endDate"] as? String {
                mismatches.append("\(monthKey): expected \(String(describing: c)) got \(p)")
            }
        }
        assertNoMismatches(mismatches, total: cases.count)
    }

    // MARK: - Civil date sanity (independent of SMB fixtures)

    func testCivilDateRoundTripAndLeapYears() {
        XCTAssertEqual(CivilDate(year: 1970, month: 1, day: 1).dayNumber, 0)
        XCTAssertEqual(CivilDate(dayNumber: 0), CivilDate(year: 1970, month: 1, day: 1))
        XCTAssertEqual(CivilDate(year: 2028, month: 2, day: 29).adding(days: 1).description, "2028-03-01")
        XCTAssertEqual(CivilDate(year: 2027, month: 12, day: 31).adding(days: 1).description, "2028-01-01")
        XCTAssertNil(CivilDate(dayKey: "2027-02-29"))
        XCTAssertNotNil(CivilDate(dayKey: "2028-02-29"))
        XCTAssertFalse(CivilDate.isLeap(1900))
        XCTAssertTrue(CivilDate.isLeap(2000))
        for n in stride(from: -800_000, through: 800_000, by: 997) {
            XCTAssertEqual(CivilDate(dayNumber: n).dayNumber, n)
        }
    }
}
