/// Subscription charge-date math. Port of SMB `utils/subscription-schedule.js`.
///
/// Note (matches SMB): without a `chargeDay`, monthly steps take the day from the previously
/// computed date, so a 31st clamped to 28 in February keeps charging on the 28th afterwards.
public enum SubscriptionUnit: String, Equatable {
    case day, month, year

    /// SMB: lowercase/trimmed; anything other than "year" or "day" is treated as months.
    public init(raw: String?) {
        switch (raw ?? "").trimmingAsciiWhitespace().lowercased() {
        case "year": self = .year
        case "day": self = .day
        default: self = .month
        }
    }
}

public struct SubscriptionItem: Equatable {
    public var startDate: CivilDate
    public var intervalValue: Int
    public var unit: SubscriptionUnit
    public var chargeDay: Int?
    public var paused: Bool

    public init(startDate: CivilDate, intervalValue: Int = 1, unit: SubscriptionUnit = .month,
                chargeDay: Int? = nil, paused: Bool = false) {
        self.startDate = startDate
        self.intervalValue = intervalValue
        self.unit = unit
        self.chargeDay = chargeDay
        self.paused = paused
    }
}

public enum SubscriptionSchedule {

    static let maxSteps = 1200

    /// SMB `normalizeSubscriptionChargeDay`: trunc(value) in 1...31, otherwise the fallback's day.
    public static func normalizeChargeDay(_ value: Double?, fallback: CivilDate) -> Int {
        guard let v = value, v.isFinite else { return fallback.day }
        let parsed = Int(v.rounded(.towardZero))
        if (1...31).contains(parsed) { return parsed }
        return fallback.day
    }

    /// One interval step from `base`. SMB `addSubscriptionInterval`.
    public static func addInterval(
        from base: CivilDate,
        value: Int,
        unit: SubscriptionUnit,
        chargeDay: Int? = nil
    ) -> CivilDate {
        let step = max(1, value)
        switch unit {
        case .year:
            let nextYear = base.year + step
            let day = clamp(base.day, toMax: CivilDate.daysIn(year: nextYear, month: base.month))
            return CivilDate(year: nextYear, month: base.month, day: day)
        case .day:
            return base.adding(days: step)
        case .month:
            let total = base.year * 12 + (base.month - 1) + step
            let nextYear = total / 12
            let month = total % 12 + 1
            let wanted = chargeDay.map(Double.init)
            let day = clamp(normalizeChargeDay(wanted, fallback: base),
                            toMax: CivilDate.daysIn(year: nextYear, month: month))
            return CivilDate(year: nextYear, month: month, day: day)
        }
    }

    private static func clamp(_ day: Int, toMax maxDay: Int) -> Int {
        min(max(1, day), maxDay)
    }

    /// First charge date strictly after `today`, stepping from the start date (SMB `resolveSubscriptionNextChargeDate`).
    public static func nextChargeDate(_ item: SubscriptionItem, today: CivilDate) -> CivilDate {
        var next = item.startDate
        var guardCount = 0
        while next <= today && guardCount < maxSteps {
            next = addInterval(from: next, value: item.intervalValue, unit: item.unit, chargeDay: item.chargeDay)
            guardCount += 1
        }
        return next
    }

    /// All charge dates up to and including `today` (SMB `listSubscriptionChargeDatesThrough`). Paused → [].
    public static func chargeDates(through today: CivilDate, _ item: SubscriptionItem) -> [CivilDate] {
        if item.paused { return [] }
        var dates: [CivilDate] = []
        var next = item.startDate
        var guardCount = 0
        while next <= today && guardCount < maxSteps {
            dates.append(next)
            next = addInterval(from: next, value: item.intervalValue, unit: item.unit, chargeDay: item.chargeDay)
            guardCount += 1
        }
        return dates
    }
}

private extension String {
    func trimmingAsciiWhitespace() -> String {
        var s = Substring(self)
        while let f = s.first, f.isWhitespace { s.removeFirst() }
        while let l = s.last, l.isWhitespace { s.removeLast() }
        return String(s)
    }
}
