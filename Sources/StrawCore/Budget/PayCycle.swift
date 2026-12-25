/// Budget period resolution. Port of SMB `budget-period.js` (calendar month + pay cycle).
///
/// Pay-cycle contract (matches SMB):
/// - A period starts on the pay day (inclusive) and ends the day before the next pay day.
/// - Pay day 29/30/31 in a short month is clamped to the month's last day.
/// - Pure: the caller supplies the date; nothing reads the clock or the timezone.
public struct BudgetPeriod: Equatable {
    public enum Mode: String { case calendarMonth = "calendar_month", payCycle = "pay_cycle" }

    public let mode: Mode
    public let startDate: String   // YYYY-MM-DD
    public let endDate: String     // YYYY-MM-DD (inclusive)
    public let key: String
    public let label: String
    public let nextPayDate: String?
}

public enum PayCycle {

    /// SMB `normalizePayDay`: trunc, clamp to 1...31, falls back to 1 for NaN/0.
    public static func normalizePayDay(_ value: Int) -> Int {
        min(31, max(1, value))
    }

    /// SMB `startDayForMonth`: pay day clamped to the last day of that month.
    public static func startDay(year: Int, month: Int, payDay: Int) -> Int {
        min(normalizePayDay(payDay), CivilDate.daysIn(year: year, month: month))
    }

    private static func dayKey(_ ym: YearMonth, day: Int) -> String {
        CivilDate(year: ym.year, month: ym.month, day: day).description
    }

    /// Period containing `date` for a ledger whose pay day is `payDay`.
    public static func period(containing date: CivilDate, payDay: Int) -> BudgetPeriod {
        let currentStart = startDay(year: date.year, month: date.month, payDay: payDay)
        let startMonth = date.day >= currentStart
            ? YearMonth(year: date.year, month: date.month)
            : YearMonth(year: date.year, month: date.month).shifted(by: -1)
        let nextMonth = startMonth.shifted(by: 1)

        let startDate = dayKey(startMonth, day: startDay(year: startMonth.year, month: startMonth.month, payDay: payDay))
        let nextStart = dayKey(nextMonth, day: startDay(year: nextMonth.year, month: nextMonth.month, payDay: payDay))
        // Day before next start; the next start is always a valid date, so this parse cannot fail.
        let endDate = CivilDate(dayKey: nextStart)!.adding(days: -1).description

        return BudgetPeriod(
            mode: .payCycle,
            startDate: startDate,
            endDate: endDate,
            key: "pay:\(startDate):\(endDate)",
            label: "\(startDate)~\(endDate)",
            nextPayDate: nextStart
        )
    }

    /// Convenience: parse "YYYY-MM-DD" first. Returns nil for an invalid date key.
    public static func period(dayKey: String, payDay: Int) -> BudgetPeriod? {
        guard let date = CivilDate(dayKey: dayKey) else { return nil }
        return period(containing: date, payDay: payDay)
    }

    /// Calendar month period. Port of SMB `resolveCalendarBudgetPeriod`.
    public static func calendarMonth(year: Int, month: Int) -> BudgetPeriod {
        let key = "\(year)-\(month < 10 ? "0\(month)" : "\(month)")"
        return BudgetPeriod(
            mode: .calendarMonth,
            startDate: "\(key)-01",
            endDate: "\(key)-\(CivilDate.daysIn(year: year, month: month))",
            key: key,
            label: key,
            nextPayDate: nil
        )
    }
}
