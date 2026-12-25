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

    static func periodTitle() -> String {
        let r = currentMonthRange()
        return "\(r.start.year) 年 \(r.start.month) 月"
    }
}
