/// Cuts the days a sync asks for into pieces a website accepts. Pieces do not overlap.
public enum SyncRange {
    /// Where the account lines are asked from: the day the user chose, or after a finished sync some
    /// days before it, as a line may be booked late over a long holiday. Never before the chosen day.
    public static func begin(chosen: CivilDate, synced: CivilDate?) -> CivilDate {
        synced.map { max(chosen, $0.adding(days: -28)) } ?? chosen
    }

    /// At most `days` days per piece.
    public static func split(from start: CivilDate, to end: CivilDate, days: Int) -> [DayRange] {
        var out: [DayRange] = []
        var first = min(start, end)
        while first <= end {
            let last = min(first.adding(days: max(1, days) - 1), end)
            out.append(DayRange(start: first, end: last))
            first = last.adding(days: 1)
        }
        return out
    }

    /// One piece per calendar month.
    public static func months(from start: CivilDate, to end: CivilDate) -> [DayRange] {
        var out: [DayRange] = []
        var first = min(start, end)
        while first <= end {
            let monthEnd = CivilDate(year: first.year, month: first.month,
                                     day: CivilDate.daysIn(year: first.year, month: first.month))
            out.append(DayRange(start: first, end: min(monthEnd, end)))
            first = monthEnd.adding(days: 1)
        }
        return out
    }
}
