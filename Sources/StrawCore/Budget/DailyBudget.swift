/// Standalone daily-average budget items (no shared pool). Port of SMB `budget-daily-stats.js`
/// and the normalization rules in `budget-spent.js`.
/// NOTE: the shared daily pool (`budget-pool-daily.js`) is NOT ported yet.
public enum DailyBudgetRule: Equatable {
    case none
    case weekday([Int])    // 1 = Monday ... 7 = Sunday
    case monthday([Int])   // 1...31

    /// SMB `normalizeDayRuleUnit` + `normalizeDayRuleValues`.
    /// Values are trunc()'d, kept if in range, de-duplicated and sorted. Unknown unit -> none.
    public static func make(unit: String?, values: [Double]) -> DailyBudgetRule {
        switch unit {
        case "weekday":
            return .weekday(normalizeValues(values, max: 7))
        case "monthday":
            return .monthday(normalizeValues(values, max: 31))
        default:
            return .none
        }
    }

    private static func normalizeValues(_ values: [Double], max: Int) -> [Int] {
        let kept = values.compactMap { v -> Int? in
            guard v.isFinite else { return nil }
            let t = Int(v.rounded(.towardZero))
            return (1...max).contains(t) ? t : nil
        }
        return Array(Set(kept)).sorted()
    }
}

public enum DailyBudget {

    /// SMB `isBudgetItemActiveOnDate`. Non-matching or empty rules mean the item is inactive that day.
    public static func isActive(rule: DailyBudgetRule, on day: CivilDate) -> Bool {
        switch rule {
        case .none:
            return false
        case .monthday(let days):
            return days.contains(day.day)
        case .weekday(let days):
            // dayNumber 0 = 1970-01-01 (Thursday). Monday = 1 ... Sunday = 7.
            let sundayZero = ((day.dayNumber + 4) % 7 + 7) % 7
            let weekday = sundayZero == 0 ? 7 : sundayZero
            return days.contains(weekday)
        }
    }

    /// One standalone daily-average item.
    public struct Item: Equatable {
        public let categoryId: String
        public let amountMinor: Int64
        public let rule: DailyBudgetRule
        public init(categoryId: String, amountMinor: Int64, rule: DailyBudgetRule) {
            self.categoryId = categoryId
            self.amountMinor = amountMinor
            self.rule = rule
        }
    }

    /// One spent row, aggregated per category and day (SMB `spent_minor` by `occurred_day`).
    public struct SpentRow: Equatable {
        public let categoryId: String
        public let day: CivilDate
        public let spentMinor: Int64
        public init(categoryId: String, day: CivilDate, spentMinor: Int64) {
            self.categoryId = categoryId
            self.day = day
            self.spentMinor = spentMinor
        }
    }

    public struct DayMetrics: Equatable {
        public let plannedMinor: Int64
        public let spentOnDayMinor: Int64
        public let remainMinor: Int64
    }

    /// SMB `resolveHomeDailyBudgetMetricsForDay` restricted to standalone items.
    /// Only categories of items active on `day` count toward both planned and spent.
    public static func metrics(day: CivilDate, items: [Item], spentRows: [SpentRow]) -> DayMetrics {
        var activeCategories = Set<String>()
        var planned: Int64 = 0
        for item in items where isActive(rule: item.rule, on: day) {
            activeCategories.insert(item.categoryId)
            planned += max(0, item.amountMinor)
        }
        let spent = spentRows
            .filter { $0.day == day && activeCategories.contains($0.categoryId) }
            .reduce(Int64(0)) { $0 + $1.spentMinor }
        return DayMetrics(plannedMinor: planned, spentOnDayMinor: spent, remainMinor: planned - spent)
    }
}
