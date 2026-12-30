import Foundation

/// How a daily-average item picks its days (SMB `day_rule_unit`).
public enum DayRuleUnit: String, Codable, Equatable, CaseIterable {
    case weekday, monthday
}

/// One category budget inside one period (SMB `budget_items`, scope "category").
public struct BudgetItem: Codable, Equatable, Identifiable {
    public let id: String
    public let ledgerId: String
    public var periodKey: String
    public var categoryId: String
    /// Fixed: the whole period. Daily: per matching day.
    public var amountMinor: MinorAmount
    public var isDaily: Bool
    public var ruleUnit: DayRuleUnit?
    /// weekday: 1 = Monday ... 7 = Sunday. monthday: 1...31.
    public var ruleValues: [Int]

    public init(id: String = UUID().uuidString, ledgerId: String, periodKey: String, categoryId: String,
                amountMinor: MinorAmount, isDaily: Bool = false, ruleUnit: DayRuleUnit? = nil, ruleValues: [Int] = []) {
        self.id = id
        self.ledgerId = ledgerId
        self.periodKey = periodKey
        self.categoryId = categoryId
        self.amountMinor = amountMinor
        self.isDaily = isDaily
        self.ruleUnit = ruleUnit
        self.ruleValues = ruleValues
    }

    public var rule: DailyBudgetRule {
        guard isDaily, let unit = ruleUnit else { return .none }
        return DailyBudgetRule.make(unit: unit.rawValue, values: ruleValues.map(Double.init))
    }

    /// SMB `resolveBudgetItemForPeriod`: daily amounts are multiplied by the matching days in the period.
    public func resolvedMinor(in range: DayRange) -> MinorAmount {
        guard isDaily else { return max(0, amountMinor) }
        var day = range.start
        var count: MinorAmount = 0
        while day <= range.end {
            if DailyBudget.isActive(rule: rule, on: day) { count += 1 }
            day = day.adding(days: 1)
        }
        let (value, overflow) = max(0, amountMinor).multipliedReportingOverflow(by: count)
        return overflow ? .max : value
    }
}

public struct BudgetRow: Equatable, Identifiable {
    public let item: BudgetItem
    public let budgetMinor: MinorAmount
    public let spentMinor: MinorAmount
    public var remainMinor: MinorAmount { saturatingAdd(budgetMinor, -max(-MinorAmount.max, spentMinor)) }
    public var usedRatio: Double { BudgetOverview.ratio(spentMinor, budgetMinor) }
    public var id: String { item.id }
}

public struct BudgetOverview: Equatable {
    public let rows: [BudgetRow]
    public let budgetMinor: MinorAmount
    public let spentMinor: MinorAmount
    public var remainMinor: MinorAmount { saturatingAdd(budgetMinor, -max(-MinorAmount.max, spentMinor)) }
    public var usedRatio: Double { Self.ratio(spentMinor, budgetMinor) }
    public var isOver: Bool { spentMinor > budgetMinor }

    static func ratio(_ spent: MinorAmount, _ budget: MinorAmount) -> Double {
        budget > 0 ? Double(spent) / Double(budget) : 0
    }
}

extension LedgerBook {
    public static func periodKey(containing day: CivilDate, payDay: Int?) -> String {
        payDay.map { PayCycle.period(containing: day, payDay: $0).key }
            ?? PayCycle.calendarMonth(year: day.year, month: day.month).key
    }

    public func budgetItems(ledgerId: String, periodKey: String) -> [BudgetItem] {
        (budgetItems ?? []).filter { $0.ledgerId == ledgerId && $0.periodKey == periodKey }
    }

    /// Creates or replaces an item. One item per category per period.
    public mutating func saveBudgetItem(_ item: BudgetItem) throws {
        guard ledgers.contains(where: { $0.id == item.ledgerId }) else { throw LedgerBookError.notFound("帳本") }
        guard categories.contains(where: { $0.id == item.categoryId && $0.ledgerId == item.ledgerId && $0.kind == .expense })
        else { throw LedgerBookError.notFound("支出分類") }
        guard item.amountMinor > 0 else { throw StrawCoreError("預算金額必須大於 0") }
        guard item.amountMinor <= Self.maxAmountMinor else { throw LedgerBookError.amountTooLarge }
        if item.isDaily && (item.rule == .none || item.rule == .weekday([]) || item.rule == .monthday([])) {
            throw StrawCoreError("請選擇日均的日期")
        }
        var list = budgetItems ?? []
        guard !budgetPools(ledgerId: item.ledgerId, periodKey: item.periodKey)
            .contains(where: { $0.categoryIds.contains(item.categoryId) })
        else { throw StrawCoreError("這個分類已在共享額度池") }
        guard !list.contains(where: { $0.id != item.id && $0.ledgerId == item.ledgerId
            && $0.periodKey == item.periodKey && $0.categoryId == item.categoryId })
        else { throw StrawCoreError("這個分類本期已經有預算") }
        if let index = list.firstIndex(where: { $0.id == item.id }) { list[index] = item } else { list.append(item) }
        budgetItems = list
    }

    /// SMB `saveBudgetItemRange`: the same new item in several periods, all or nothing.
    public mutating func saveBudgetItem(_ item: BudgetItem, alsoIn periodKeys: [String]) throws {
        var copy = self
        try copy.saveBudgetItem(item)
        for key in periodKeys where key != item.periodKey {
            do {
                try copy.saveBudgetItem(BudgetItem(ledgerId: item.ledgerId, periodKey: key, categoryId: item.categoryId,
                                                   amountMinor: item.amountMinor, isDaily: item.isDaily,
                                                   ruleUnit: item.ruleUnit, ruleValues: item.ruleValues))
            } catch {
                throw StrawCoreError("\(key)：\(error.localizedDescription)")
            }
        }
        self = copy
    }

    /// Keys of the periods after the one containing `day`.
    public static func periodKeys(after day: CivilDate, count: Int, payDay: Int?) -> [String] {
        var keys: [String] = []
        var cursor = day
        while keys.count < count {
            let period = payDay.map { PayCycle.period(containing: cursor, payDay: $0) }
                ?? PayCycle.calendarMonth(year: cursor.year, month: cursor.month)
            guard let end = CivilDate(dayKey: period.endDate) else { break }
            cursor = end.adding(days: 1)
            keys.append(periodKey(containing: cursor, payDay: payDay))
        }
        return keys
    }

    public mutating func deleteBudgetItem(id: String) {
        budgetItems = (budgetItems ?? []).filter { $0.id != id }
    }

    public func hasBudget(ledgerId: String, periodKey: String) -> Bool {
        !budgetItems(ledgerId: ledgerId, periodKey: periodKey).isEmpty
            || !budgetPools(ledgerId: ledgerId, periodKey: periodKey).isEmpty
    }

    /// SMB `copyPreviousMonthBudget`, limited to an empty target. Returns how many items were copied.
    @discardableResult
    public mutating func copyBudget(ledgerId: String, from source: String, to target: String) -> Int {
        // Only into a period with no budget yet, so nothing set there is ever replaced.
        guard source != target, hasBudget(ledgerId: ledgerId, periodKey: source),
              !hasBudget(ledgerId: ledgerId, periodKey: target) else { return 0 }
        budgetSaveRules?.removeAll { $0.ledgerId == ledgerId && $0.periodKey == target }
        let deleted = Set(categories.filter { $0.deleted == true }.map(\.id))
        let copies = budgetItems(ledgerId: ledgerId, periodKey: source)
            .filter { !deleted.contains($0.categoryId) }
            .map { BudgetItem(ledgerId: ledgerId, periodKey: target, categoryId: $0.categoryId,
                              amountMinor: $0.amountMinor, isDaily: $0.isDaily,
                              ruleUnit: $0.ruleUnit, ruleValues: $0.ruleValues) }
        budgetItems = (budgetItems ?? []) + copies
        // Automatic saving follows the copied budgets.
        let sources = budgetItems(ledgerId: ledgerId, periodKey: source)
        for rule in (budgetSaveRules ?? []) where rule.ledgerId == ledgerId && rule.periodKey == source {
            var ref = ""
            if rule.scope == .item {
                guard let category = sources.first(where: { $0.id == rule.refId })?.categoryId,
                      let copy = copies.first(where: { $0.categoryId == category }) else { continue }
                ref = copy.id
            } else if rule.scope == .pool {
                continue   // follows the pools below, once they have their new ids
            }
            try? saveBudgetSaveRule(BudgetSaveRule(ledgerId: ledgerId, periodKey: target, scope: rule.scope, refId: ref,
                                                   sourceAccountId: rule.sourceAccountId,
                                                   targetAccountId: rule.targetAccountId))
        }
        var taken = Set(budgetItems(ledgerId: ledgerId, periodKey: target).map(\.categoryId)
            + budgetPools(ledgerId: ledgerId, periodKey: target).flatMap(\.categoryIds))
        var pools: [BudgetPool] = []
        for var pool in budgetPools(ledgerId: ledgerId, periodKey: source) where taken.isDisjoint(with: pool.categoryIds) {
            pool.categoryIds.removeAll { deleted.contains($0) }
            pool.children?.removeAll { deleted.contains($0.categoryId) }
            if pool.categoryIds.isEmpty { continue }
            taken.formUnion(pool.categoryIds)
            pools.append(BudgetPool(ledgerId: ledgerId, periodKey: target, name: pool.name, amountMinor: pool.amountMinor,
                                    isDaily: pool.isDaily, categoryIds: pool.categoryIds))
            pools[pools.count - 1].rolls = pool.rolls
            pools[pools.count - 1].children = pool.children
        }
        if !pools.isEmpty { budgetPools = (budgetPools ?? []) + pools }
        for rule in (budgetSaveRules ?? []) where rule.ledgerId == ledgerId && rule.periodKey == source && rule.scope == .pool {
            guard let name = budgetPools(ledgerId: ledgerId, periodKey: source).first(where: { $0.id == rule.refId })?.name,
                  let copy = pools.first(where: { $0.name == name }) else { continue }
            try? saveBudgetSaveRule(BudgetSaveRule(ledgerId: ledgerId, periodKey: target, scope: .pool, refId: copy.id,
                                                   sourceAccountId: rule.sourceAccountId,
                                                   targetAccountId: rule.targetAccountId))
        }
        return copies.count + pools.count
    }

    /// Spent = expenses flagged for the budget, as positive amounts, per category.
    private func budgetSpent(ledgerId: String, in range: DayRange) -> [String: MinorAmount] {
        var spent: [String: MinorAmount] = [:]
        for tx in netTransactions where tx.ledgerId == ledgerId && tx.kind == .expense
            && tx.includeInBudget != false && range.contains(tx.dayKey) {
            spent[tx.categoryId] = saturatingAdd(spent[tx.categoryId] ?? 0, tx.baseMinor == .min ? .max : -tx.baseMinor)
        }
        return spent
    }

    public func budgetOverview(ledgerId: String, periodKey: String, range: DayRange) -> BudgetOverview {
        let spent = budgetSpent(ledgerId: ledgerId, in: range)
        let rows = budgetItems(ledgerId: ledgerId, periodKey: periodKey).map {
            BudgetRow(item: $0, budgetMinor: $0.resolvedMinor(in: range), spentMinor: spent[$0.categoryId] ?? 0)
        }
        let pools = budgetPools(ledgerId: ledgerId, periodKey: periodKey)
            .map { poolStats($0, range: range, day: range.start) }
        return BudgetOverview(
            rows: rows,
            budgetMinor: pools.reduce(rows.reduce(0) { saturatingAdd($0, $1.budgetMinor) }) {
                saturatingAdd($0, $1.periodBudgetMinor) },
            spentMinor: pools.reduce(rows.reduce(0) { saturatingAdd($0, $1.spentMinor) }) {
                saturatingAdd($0, $1.spentPeriodMinor) })
    }

    /// SMB `computePeriodReservedMinor`: what daily budgets and rolling pools still hold back.
    public func reservedMinor(ledgerId: String, periodKey: String, range: DayRange, day: CivilDate,
                              includeDay: Bool) -> MinorAmount {
        guard day <= range.end else { return 0 }
        let first = max(range.start, includeDay ? day : day.adding(days: 1))
        var total: MinorAmount = 0
        for item in budgetItems(ledgerId: ledgerId, periodKey: periodKey) where item.isDaily && first <= range.end {
            total = saturatingAdd(total, item.resolvedMinor(in: DayRange(start: first, end: range.end)))
        }
        let remaining = SharedPool.remainingDays(period: range, day: day)
        for pool in budgetPools(ledgerId: ledgerId, periodKey: periodKey)
            where pool.isDaily || pool.container.surplusMode == .roll {
            let stats = poolStats(pool, range: range, day: day)
            total = saturatingAdd(total, SharedPool.reservedMinor(
                container: pool.container, period: range, spentPeriodMinor: stats.spentPeriodMinor,
                spentOnDayMinor: stats.spentOnDayMinor, remainingDaysInclusive: remaining, includeReferenceDay: includeDay))
        }
        return total
    }

    /// "當日可用": daily-average items active on `day` (SMB `resolveHomeDailyBudgetMetricsForDay`).
    public func dailyBudget(ledgerId: String, periodKey: String, day: CivilDate) -> DailyBudget.DayMetrics {
        let spent = budgetSpent(ledgerId: ledgerId, in: DayRange(start: day, end: day))
        return DailyBudget.metrics(
            day: day,
            items: budgetItems(ledgerId: ledgerId, periodKey: periodKey)
                .map { DailyBudget.Item(categoryId: $0.categoryId, amountMinor: $0.amountMinor, rule: $0.rule) },
            spentRows: spent.map { DailyBudget.SpentRow(categoryId: $0.key, day: day, spentMinor: $0.value) })
    }
}

/// Analysis rows made from add-ons carry this prefix instead of a category id.
public let addonSharePrefix = "addon:"

public struct CategoryShare: Equatable, Identifiable {
    public let categoryId: String
    public let amountMinor: MinorAmount
    public let count: Int
    public let ratio: Double
    public var id: String { categoryId }
}

extension LedgerBook {
    /// Analysis by category, largest first. Only entries flagged "紀錄收支" are counted.
    public func breakdown(ledgerId: String, kind: CategoryKind, range: DayRange) -> (total: MinorAmount, shares: [CategoryShare]) {
        let wanted: TransactionKind = kind == .income ? .income : .expense
        var sums: [String: (MinorAmount, Int)] = [:]
        var total: MinorAmount = 0
        for tx in netTransactions where tx.ledgerId == ledgerId && tx.kind == wanted
            && tx.includeInAnalysis != false && range.contains(tx.dayKey) {
            let magnitude = tx.baseMinor == .min ? .max : abs(tx.baseMinor)
            // Fully refunded entries disappear, as in SMB.
            guard magnitude > 0 else { continue }
            // SMB `analysis-breakdown.js`: surcharges are listed on their own, out of the category's share.
            let plus = AddonNote.items(tx.note).filter { $0.minor > 0 }
                .map { (label: $0.label, minor: MinorAmount((Double($0.minor) * (tx.rate ?? 1)).rounded())) }
            let extra = plus.reduce(MinorAmount(0)) { saturatingAdd($0, $1.minor) }
            var left = magnitude
            for part in plus {
                let value = extra <= magnitude ? part.minor
                    : min(left, MinorAmount((Double(part.minor) / Double(extra) * Double(magnitude)).rounded()))
                guard value > 0 else { continue }
                let old = sums[addonSharePrefix + part.label] ?? (0, 0)
                sums[addonSharePrefix + part.label] = (saturatingAdd(old.0, value), old.1 + 1)
                left -= value
            }
            if left > 0 {
                let old = sums[tx.categoryId] ?? (0, 0)
                sums[tx.categoryId] = (saturatingAdd(old.0, left), old.1 + 1)
            }
            total = saturatingAdd(total, magnitude)
        }
        let shares = sums.map {
            CategoryShare(categoryId: $0.key, amountMinor: $0.value.0, count: $0.value.1,
                          ratio: total > 0 ? Double($0.value.0) / Double(total) : 0)
        }
        .sorted { ($0.amountMinor, $1.categoryId) > ($1.amountMinor, $0.categoryId) }
        return (total, shares)
    }
}
