import Foundation

/// Home period filter, mirroring SMB `useHomePeriodFilter`: all / year / month (or pay cycle) / day.
public enum HomeFilterMode: String, CaseIterable, Equatable {
    case all, year, month, day
}

public struct HomeDayGroup: Equatable, Identifiable {
    public let dayKey: String
    public let items: [Transaction]
    public let incomeMinor: MinorAmount
    public let expenseMinor: MinorAmount
    public var id: String { dayKey }
}

public enum HomeFeed {
    private static let everything = DayRange(
        start: CivilDate(year: 1, month: 1, day: 1), end: CivilDate(year: 9999, month: 12, day: 31))

    /// `anchor` is any day inside the wanted period.
    public static func range(_ mode: HomeFilterMode, anchor: CivilDate, payDay: Int?) -> DayRange {
        switch mode {
        case .all:
            return everything
        case .year:
            return DayRange(start: CivilDate(year: anchor.year, month: 1, day: 1),
                            end: CivilDate(year: anchor.year, month: 12, day: 31))
        case .day:
            return DayRange(start: anchor, end: anchor)
        case .month:
            let period = payDay.map { PayCycle.period(containing: anchor, payDay: $0) }
                ?? PayCycle.calendarMonth(year: anchor.year, month: anchor.month)
            return DayRange(period: period)!
        }
    }

    /// Anchor for the previous (-1) or next (+1) period.
    public static func step(_ mode: HomeFilterMode, anchor: CivilDate, payDay: Int?, by direction: Int) -> CivilDate {
        switch mode {
        case .all:
            return anchor
        case .year:
            return CivilDate(year: anchor.year + direction, month: anchor.month,
                             day: min(anchor.day, CivilDate.daysIn(year: anchor.year + direction, month: anchor.month)))
        case .day:
            return anchor.adding(days: direction)
        case .month:
            let current = range(.month, anchor: anchor, payDay: payDay)
            return direction < 0 ? current.start.adding(days: -1) : current.end.adding(days: 1)
        }
    }

    public static func title(_ mode: HomeFilterMode, anchor: CivilDate, payDay: Int?) -> String {
        switch mode {
        case .all: return "全部交易"
        case .year: return "\(anchor.year) 年"
        case .day: return anchor.description
        case .month:
            if payDay != nil {
                let r = range(.month, anchor: anchor, payDay: payDay)
                return "\(r.start)–\(r.end)"
            }
            return "\(anchor.year) 年 \(anchor.month) 月"
        }
    }

    /// Groups rows already sorted newest first. Transfers are listed but not counted as income or expense.
    public static func groups(_ rows: [Transaction]) -> [HomeDayGroup] {
        var order: [String] = []
        var byDay: [String: [Transaction]] = [:]
        for tx in rows {
            if byDay[tx.dayKey] == nil { order.append(tx.dayKey) }
            byDay[tx.dayKey, default: []].append(tx)
        }
        return order.map { day in
            let items = byDay[day]!
            var income: MinorAmount = 0
            var expense: MinorAmount = 0
            for tx in items where tx.kind.isFlow {
                let amount = tx.baseMinor
                if amount >= 0 { income = saturatingAdd(income, amount) }
                else { expense = saturatingAdd(expense, amount == .min ? .max : -amount) }
            }
            return HomeDayGroup(dayKey: day, items: items, incomeMinor: income, expenseMinor: expense)
        }
    }
}
