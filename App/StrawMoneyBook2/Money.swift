import Foundation
import StrawCore

/// Display formatting only. Storage and math stay in integer minor units.
enum MoneyFormat {
    static func text(_ minor: MinorAmount, signed: Bool = false) -> String {
        let major = Double(minor) / 100
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        // Decimals only when there are any: 120, 120.50.
        formatter.minimumFractionDigits = minor % 100 == 0 ? 0 : 2
        formatter.maximumFractionDigits = 2
        let body = formatter.string(from: NSNumber(value: abs(major))) ?? "0"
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

    static func date(for day: CivilDate) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) ?? Date()
    }

    static func date(dayKey: String, time: String?) -> Date? {
        guard let day = CivilDate(dayKey: dayKey) else { return nil }
        let parts = (time ?? "12:00").split(separator: ":").compactMap { Int($0) }
        return Calendar(identifier: .gregorian).date(from: DateComponents(
            year: day.year, month: day.month, day: day.day,
            hour: parts.first ?? 12, minute: parts.count > 1 ? parts[1] : 0))
    }

    static func time(for date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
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
        return T("\(range.start.year) 年 \(range.start.month) 月")
    }
}

/// Combine also declares `Subscription`.
typealias Subscription = StrawCore.Subscription
