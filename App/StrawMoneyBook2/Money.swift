import Foundation
import StrawCore

/// Display formatting only. Storage and math stay in integer minor units.
enum MoneyFormat {
    static func text(_ minor: MinorAmount, signed: Bool = false) -> String {
        let major = Double(minor) / 100
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        let body = formatter.string(from: NSNumber(value: abs(major))) ?? "0.00"
        if signed {
            return (minor < 0 ? "-" : (minor > 0 ? "+" : "")) + body
        }
        return (minor < 0 ? "-" : "") + body
    }
}

/// Calendar helpers for the UI layer (device calendar → "YYYY-MM-DD" day keys).
enum DayKeys {
    static func key(for date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return CivilDate(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1).description
    }

    static func currentMonthRange() -> DayRange {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: Date())
        let period = PayCycle.calendarMonth(year: c.year ?? 1970, month: c.month ?? 1)
        return DayRange(period: period)!
    }

    /// Calendar months read "2027 年 2 月"; pay cycles show their exact span.
    static func title(for range: DayRange, payCycle: Bool) -> String {
        if payCycle {
            return "\(range.start.description) ~ \(range.end.description)"
        }
        return "\(range.start.year) 年 \(range.start.month) 月"
    }
}
