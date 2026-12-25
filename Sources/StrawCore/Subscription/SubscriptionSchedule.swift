/// Subscription charge-date math. Port of SMB `utils/subscription-schedule.js`.
///
/// Deliberate divergence from SMB v1.7.8: when no `chargeDay` is set, the charge day is anchored to
/// the start date's day. SMB drifts (1/31 -> 2/28 -> 3/28 -> ... stays on the 28th); SMB2 returns to
/// 3/31. The raw single-step `addInterval(from:)` still reproduces SMB exactly for parity tests.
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

    /// SMB `normalizeSubscriptionChargeDay`: trunc(value) in 1...31, otherwise the fallback's day.
    public static func normalizeChargeDay(_ value: Double?, fallback: CivilDate) -> Int {
        guard let v = value, v.isFinite else { return fallback.day }
        let parsed = Int(v.rounded(.towardZero))
        if (1...31).contains(parsed) { return parsed }
        return fallback.day
    }

    /// One interval step from `base`. Exact SMB `addSubscriptionInterval` when `anchorDay` is nil.
    /// With `anchorDay`, the target day comes from the anchor (clamped to the month) instead of `base`.
    public static func addInterval(
        from base: CivilDate,
        value: Int,
        unit: SubscriptionUnit,
        chargeDay: Int? = nil,
        anchorDay: Int? = nil
    ) -> CivilDate {
        let step = max(1, value)
        switch unit {
        case .year:
            let nextYear = base.year + step
            let wanted = anchorDay ?? base.day
            let day = clamp(wanted, toMax: CivilDate.daysIn(year: nextYear, month: base.month))
            return CivilDate(year: nextYear, month: base.month, day: day)
        case .day:
            return base.adding(days: step)
        case .month:
            let total = base.year * 12 + (base.month - 1) + step
            let nextYear = total / 12
            let month = total % 12 + 1
            // An out-of-range charge day counts as unset, so the anchor still applies.
            let explicit = chargeDay.flatMap { (1...31).contains($0) ? $0 : nil }
            let wanted = (explicit ?? anchorDay).map(Double.init)
            let day = clamp(normalizeChargeDay(wanted, fallback: base),
                            toMax: CivilDate.daysIn(year: nextYear, month: month))
            return CivilDate(year: nextYear, month: month, day: day)
        }
    }

    /// Step used by the schedule functions: anchored to the start date unless the user set a charge day.
    private static func scheduleStep(_ current: CivilDate, _ item: SubscriptionItem) -> CivilDate {
        addInterval(from: current, value: item.intervalValue, unit: item.unit,
                    chargeDay: item.chargeDay, anchorDay: item.startDate.day)
    }

    private static func clamp(_ day: Int, toMax maxDay: Int) -> Int {
        min(max(1, day), maxDay)
    }

    /// First charge date strictly after `today`, stepping from the start date (SMB `resolveSubscriptionNextChargeDate`).
    /// Every step moves forward by at least one day, so the loop always terminates (SMB caps at 1200).
    public static func nextChargeDate(_ item: SubscriptionItem, today: CivilDate) -> CivilDate {
        var next = item.startDate
        while next <= today {
            next = scheduleStep(next, item)
        }
        return next
    }

    /// All charge dates up to and including `today` (SMB `listSubscriptionChargeDatesThrough`). Paused → [].
    public static func chargeDates(through today: CivilDate, _ item: SubscriptionItem) -> [CivilDate] {
        if item.paused { return [] }
        var dates: [CivilDate] = []
        var next = item.startDate
        while next <= today {
            dates.append(next)
            next = scheduleStep(next, item)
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
