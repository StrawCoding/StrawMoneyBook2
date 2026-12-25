/// Shared budget pool (monthly or daily-rate container). Port of SMB `budget-pool-daily.js`.
///
/// todayAllowance = floor(max(0, periodBudget - spentBefore) / remainingDays)
public enum PoolPeriodMode: Equatable { case monthly, daily }

public enum PoolSurplusMode: String, Equatable { case save, roll }

public struct PoolContainer: Equatable {
    public var amountMinor: Int64
    public var periodMode: PoolPeriodMode
    /// Raw `surplus_mode` string as stored (nil when absent).
    public var surplusModeRaw: String?
    /// Legacy flag: `budget_save_enabled`.
    public var budgetSaveEnabled: Bool

    public init(amountMinor: Int64, periodMode: PoolPeriodMode, surplusModeRaw: String? = nil, budgetSaveEnabled: Bool = false) {
        self.amountMinor = amountMinor
        self.periodMode = periodMode
        self.surplusModeRaw = surplusModeRaw
        self.budgetSaveEnabled = budgetSaveEnabled
    }

    /// SMB `normalizeContainerSurplusMode`: explicit value wins; otherwise the legacy flag decides.
    public var surplusMode: PoolSurplusMode {
        switch surplusModeRaw?.trimmingWhitespace() {
        case "save": return .save
        case "roll": return .roll
        default: return budgetSaveEnabled ? .save : .roll
        }
    }
}

public struct PoolStats: Equatable {
    public let surplusMode: PoolSurplusMode
    public let periodBudgetMinor: Int64
    public let spentPeriodMinor: Int64
    public let spentBeforeMinor: Int64
    public let spentOnDayMinor: Int64
    public let remainingDays: Int
    public let todayAllowanceMinor: Int64
    public let todayRemainMinor: Int64
    public let periodRemainMinor: Int64
    public let isOver: Bool
    public let isPeriodOver: Bool
}

public enum SharedPool {

    /// Inclusive day count of the period (SMB `daysInPeriod`, at least 1).
    public static func days(in period: DayRange) -> Int {
        max(1, period.end.dayNumber - period.start.dayNumber + 1)
    }

    /// Days from `day` (inclusive) to period end. 0 when the day is after the period.
    public static func remainingDays(period: DayRange, day: CivilDate) -> Int {
        if day > period.end { return 0 }
        let effectiveStart = max(period.start, day)
        return max(1, period.end.dayNumber - effectiveStart.dayNumber + 1)
    }

    public static func periodBudget(_ container: PoolContainer, period: DayRange) -> Int64 {
        let amount = max(0, container.amountMinor)
        switch container.periodMode {
        case .monthly: return amount
        case .daily: return amount * Int64(days(in: period))
        }
    }

    public static func todayAllowance(periodBudget: Int64, spentBefore: Int64, remainingDays: Int) -> Int64 {
        let days = Int64(max(1, remainingDays))
        let remaining = max(0, periodBudget - spentBefore)
        return remaining / days
    }

    public static func stats(
        container: PoolContainer,
        period: DayRange,
        spentPeriodMinor: Int64,
        spentOnDayMinor: Int64,
        day: CivilDate
    ) -> PoolStats {
        let budget = periodBudget(container, period: period)
        let spentPeriod = max(0, spentPeriodMinor)
        let spentOnDay = max(0, spentOnDayMinor)
        let spentBefore = max(0, spentPeriod - spentOnDay)
        let remaining = remainingDays(period: period, day: day)
        let allowance = remaining > 0
            ? todayAllowance(periodBudget: budget, spentBefore: spentBefore, remainingDays: remaining)
            : 0
        return PoolStats(
            surplusMode: container.surplusMode,
            periodBudgetMinor: budget,
            spentPeriodMinor: spentPeriod,
            spentBeforeMinor: spentBefore,
            spentOnDayMinor: spentOnDay,
            remainingDays: remaining,
            todayAllowanceMinor: allowance,
            todayRemainMinor: allowance - spentOnDay,
            periodRemainMinor: budget - spentPeriod,
            isOver: allowance > 0 && spentOnDay > allowance,
            isPeriodOver: budget > 0 && spentPeriod > budget
        )
    }

    /// SMB `resolvePoolReservedMinor`.
    public static func reservedMinor(
        container: PoolContainer,
        period: DayRange,
        spentPeriodMinor: Int64,
        spentOnDayMinor: Int64,
        remainingDaysInclusive: Int,
        includeReferenceDay: Bool
    ) -> Int64 {
        let amount = max(0, container.amountMinor)
        if container.surplusMode == .save && container.periodMode == .daily {
            if remainingDaysInclusive <= 0 || amount <= 0 { return 0 }
            return amount * Int64(remainingDaysInclusive)
        }
        let budget = periodBudget(container, period: period)
        let spentPeriod = max(0, spentPeriodMinor)
        let spentOnDay = max(0, spentOnDayMinor)
        let spentBefore = max(0, spentPeriod - spentOnDay)
        let remaining = max(0, remainingDaysInclusive)
        if remaining <= 0 { return 0 }
        let allowance = todayAllowance(periodBudget: budget, spentBefore: spentBefore, remainingDays: remaining)
        let potFromToday = max(0, budget - spentBefore)
        if includeReferenceDay { return potFromToday }
        return max(0, potFromToday - allowance)
    }
}

private extension String {
    /// JS-style trim for the ASCII whitespace that can appear in stored settings.
    func trimmingWhitespace() -> String {
        var s = Substring(self)
        while let f = s.first, f.isWhitespace { s.removeFirst() }
        while let l = s.last, l.isWhitespace { s.removeLast() }
        return String(s)
    }
}
