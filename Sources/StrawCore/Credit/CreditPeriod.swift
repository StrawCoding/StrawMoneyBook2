/// Credit-card statement period math. Port of SMB `utils/credit-period.js` at day granularity.
///
/// Contract (SMB v1.1): the close day D belongs fully to the period that ends on D.
/// The period is [start, endExclusive) where endExclusive = D + 1 at 00:00.
/// Because the close boundary is midnight, a day-level comparison is exact for any time of day.
public struct CreditStatementPeriod: Equatable {
    /// First day included (day after the previous close).
    public let start: CivilDate
    /// First day NOT included (close day + 1).
    public let endExclusive: CivilDate
    /// The close day of this statement.
    public let closeDay: CivilDate
}

public enum CreditPeriod {

    /// SMB `clampDayOfMonth`: clamp to the month's last day (e.g. close day 31 in February -> 28/29).
    public static func clampDay(year: Int, month: Int, day: Int) -> Int {
        min(max(1, min(31, day)), CivilDate.daysIn(year: year, month: month))
    }

    /// Close date for the month containing `ym`.
    static func closeDate(_ ym: YearMonth, closeDay: Int) -> CivilDate {
        CivilDate(year: ym.year, month: ym.month, day: clampDay(year: ym.year, month: ym.month, day: closeDay))
    }

    /// Statement period containing `posted` for a card whose close day is `closeDay`.
    public static func period(containing posted: CivilDate, closeDay: Int) -> CreditStatementPeriod {
        let postedMonth = YearMonth(year: posted.year, month: posted.month)

        var close = closeDate(postedMonth, closeDay: closeDay)
        var end = close.adding(days: 1)
        if posted >= end {
            // Already past this month's close: the posting belongs to next month's statement.
            close = closeDate(postedMonth.shifted(by: 1), closeDay: closeDay)
            end = close.adding(days: 1)
            let start = closeDate(YearMonth(year: close.year, month: close.month).shifted(by: -1), closeDay: closeDay)
                .adding(days: 1)
            return CreditStatementPeriod(start: start, endExclusive: end, closeDay: close)
        }

        // Still inside the statement that closes this month. Walk back if the posting predates it,
        // and forward defensively, mirroring the SMB loops.
        var start = closeDate(YearMonth(year: close.year, month: close.month).shifted(by: -1), closeDay: closeDay)
            .adding(days: 1)
        while posted < start {
            close = closeDate(YearMonth(year: close.year, month: close.month).shifted(by: -1), closeDay: closeDay)
            end = close.adding(days: 1)
            start = closeDate(YearMonth(year: close.year, month: close.month).shifted(by: -1), closeDay: closeDay)
                .adding(days: 1)
        }
        while posted >= end {
            let nextClose = closeDate(YearMonth(year: close.year, month: close.month).shifted(by: 1), closeDay: closeDay)
            start = end
            close = nextClose
            end = nextClose.adding(days: 1)
        }
        return CreditStatementPeriod(start: start, endExclusive: end, closeDay: close)
    }

    /// Due date: the payment day in the month after the statement close (clamped), SMB `computeDueOn`.
    public static func dueDate(closeDate: CivilDate, paymentDueDay: Int) -> CivilDate {
        let dueMonth = YearMonth(year: closeDate.year, month: closeDate.month).shifted(by: 1)
        return CivilDate(
            year: dueMonth.year,
            month: dueMonth.month,
            day: clampDay(year: dueMonth.year, month: dueMonth.month, day: paymentDueDay)
        )
    }

    /// SMB `computeRemainingMinor`. Open statements use the open liability; closed ones use the closing balance.
    public static func remainingMinor(
        closingBalanceMinor: Int64,
        paidMinor: Int64,
        openLiabilityMinor: Int64 = 0,
        isOpen: Bool = false
    ) -> Int64 {
        if isOpen {
            return max(0, openLiabilityMinor - paidMinor)
        }
        return max(0, closingBalanceMinor - paidMinor)
    }

    /// SMB `normalizeCloseDay` / `normalizeDueDay`: integer 1...31, else fallback.
    public static func normalizeDay(_ value: Int?, fallback: Int) -> Int {
        guard let v = value, (1...31).contains(v) else { return fallback }
        return v
    }
}
