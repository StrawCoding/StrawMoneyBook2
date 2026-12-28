import Foundation

// SMB `budget-save.service.js`: move what a budget did not spend from one account to another.

public struct BudgetSaveRule: Codable, Equatable, Identifiable {
    public enum Scope: String, Codable { case item, pool, total }

    public let id: String
    public let ledgerId: String
    public let periodKey: String
    public let scope: Scope
    /// Budget item or pool id; empty for the whole period.
    public let refId: String
    public var sourceAccountId: String
    public var targetAccountId: String
    /// Days or periods already settled, so a deleted transfer is not made again.
    public var done: [String]
    /// Imported rules leave earlier periods alone.
    public var fromDay: String?
    /// Amount moved per settled key, for following later corrections.
    public var moved: [String: MinorAmount]? = nil

    public init(ledgerId: String, periodKey: String, scope: Scope, refId: String = "",
                sourceAccountId: String, targetAccountId: String, fromDay: String? = nil) {
        self.id = "\(scope.rawValue):\(scope == .total ? "\(ledgerId):\(periodKey)" : refId)"
        self.ledgerId = ledgerId
        self.periodKey = periodKey
        self.scope = scope
        self.refId = refId
        self.sourceAccountId = sourceAccountId
        self.targetAccountId = targetAccountId
        self.done = []
        self.fromDay = fromDay
    }
}

extension LedgerBook {
    /// "2026-03" or "pay:2026-03-05:2026-04-04".
    static func range(ofPeriodKey key: String) -> DayRange? {
        let parts = key.split(separator: ":").map(String.init)
        if parts.count == 3, parts[0] == "pay", let start = CivilDate(dayKey: parts[1]), let end = CivilDate(dayKey: parts[2]) {
            return DayRange(start: start, end: end)
        }
        guard let start = CivilDate(dayKey: key + "-01") else { return nil }
        return DayRange(start: start, end: CivilDate(year: start.year, month: start.month,
                                                     day: CivilDate.daysIn(year: start.year, month: start.month)))
    }

    public mutating func saveBudgetSaveRule(_ rule: BudgetSaveRule) throws {
        let jarIds = Set((jars ?? []).map(\.id))
        let own = accounts.filter { $0.ledgerId == rule.ledgerId && $0.currencyCode == Self.baseCurrency }.map(\.id)
        guard own.contains(rule.sourceAccountId), own.contains(rule.targetAccountId) else {
            throw StrawCoreError("請選擇新台幣帳戶")
        }
        guard rule.sourceAccountId != rule.targetAccountId else { throw StrawCoreError("轉出與轉入帳戶不可相同") }
        guard jarIds.contains(rule.targetAccountId) else { throw StrawCoreError("轉入帳戶必須是存錢筒") }
        guard !jarIds.contains(rule.sourceAccountId) else { throw StrawCoreError("存錢罐不可作為轉出帳戶") }
        var list = budgetSaveRules ?? []
        var rule = rule
        if let i = list.firstIndex(where: { $0.id == rule.id }) {
            rule.done = list[i].done
            rule.moved = list[i].moved
            list[i] = rule
        } else {
            list.append(rule)
        }
        budgetSaveRules = list
    }

    public mutating func setBudgetSaveFollowsChanges(_ on: Bool) { budgetSaveFollowsChanges = on ? true : nil }

    public mutating func deleteBudgetSaveRule(id: String) {
        budgetSaveRules = (budgetSaveRules ?? []).filter { $0.id != id }
    }

    private func spentForBudget(ledgerId: String, categories: Set<String>, in range: DayRange) -> MinorAmount {
        netTransactions.reduce(0) { total, tx in
            guard tx.ledgerId == ledgerId, tx.kind == .expense, tx.includeInBudget != false,
                  categories.contains(tx.categoryId), range.contains(tx.dayKey) else { return total }
            return saturatingAdd(total, tx.baseMinor == .min ? .max : -tx.baseMinor)
        }
    }

    /// What is left to move for each unsettled key of a rule.
    private func unsettled(_ rule: BudgetSaveRule, today: CivilDate) -> [(key: String, day: CivilDate, amount: MinorAmount)] {
        guard let range = Self.range(ofPeriodKey: rule.periodKey) else { return [] }
        let from = rule.fromDay.flatMap { CivilDate(dayKey: $0) }
        func wanted(_ key: String, _ day: CivilDate) -> Bool {
            day < today && (from.map { day >= $0 } ?? true)
                && (!rule.done.contains(key) || budgetSaveFollowsChanges == true && rule.moved?[key] != nil)
        }
        func left(_ budget: MinorAmount, _ categories: [String], _ span: DayRange) -> MinorAmount {
            max(0, saturatingAdd(budget, -max(-MinorAmount.max,
                                              spentForBudget(ledgerId: rule.ledgerId, categories: Set(categories), in: span))))
        }
        let pools = budgetPools(ledgerId: rule.ledgerId, periodKey: rule.periodKey)
        let children = pools.flatMap { pool in (pool.children ?? []).map { $0.item(of: pool) } }
        let items = budgetItems(ledgerId: rule.ledgerId, periodKey: rule.periodKey)
        func poolLeft(_ pool: BudgetPool) -> MinorAmount {
            left(poolStats(pool, range: range, day: range.end).periodBudgetMinor, pool.categoryIds, range)
        }

        if rule.scope == .item, let item = (items + children).first(where: { $0.id == rule.refId }), item.isDaily {
            var out: [(String, CivilDate, MinorAmount)] = []
            var day = range.start
            while day <= range.end {
                if DailyBudget.isActive(rule: item.rule, on: day), wanted(day.description, day) {
                    out.append((day.description, day,
                                left(item.amountMinor, [item.categoryId], DayRange(start: day, end: day))))
                }
                day = day.adding(days: 1)
            }
            return out
        }
        guard wanted(rule.periodKey, range.end) else { return [] }
        let amount: MinorAmount
        switch rule.scope {
        case .item:
            guard let item = (items + children).first(where: { $0.id == rule.refId }) else { return [] }
            amount = left(item.resolvedMinor(in: range), [item.categoryId], range)
        case .pool:
            guard let pool = pools.first(where: { $0.id == rule.refId }) else { return [] }
            amount = poolLeft(pool)
        case .total:
            // SMB adds up the category items only, never a pool's own amount, and skips what has its own rule.
            let ruled = Set((budgetSaveRules ?? []).filter { $0.scope != .total }.map(\.refId))
            let inRuledPool = Set(pools.filter { ruled.contains($0.id) }.flatMap(\.categoryIds))
            amount = items.filter { !ruled.contains($0.id) && !inRuledPool.contains($0.categoryId) }.reduce(0) {
                saturatingAdd($0, left($1.resolvedMinor(in: range), [$1.categoryId], range))
            }
        }
        return [(rule.periodKey, range.end, amount)]
    }

    /// Makes the transfers that are due. A source account without enough money is retried later.
    @discardableResult
    public mutating func runBudgetSave(today: CivilDate) -> Int {
        var created = 0
        for index in (budgetSaveRules ?? []).indices {
            let rule = budgetSaveRules![index]
            guard let source = accounts.first(where: { $0.id == rule.sourceAccountId }),
                  accounts.contains(where: { $0.id == rule.targetAccountId }) else { continue }
            for entry in unsettled(rule, today: today) {
                let before = rule.moved?[entry.key] ?? 0
                let change = rule.done.contains(entry.key) ? entry.amount - before : entry.amount
                if change != 0 {
                    // A negative change takes the difference back out of the jar.
                    let from = change > 0 ? source.id : rule.targetAccountId
                    let to = change > 0 ? rule.targetAccountId : source.id
                    let value = abs(change)
                    if accounts.first(where: { $0.id == from })?.accountKind != .credit,
                       (balance(accountId: from) ?? 0) < value { break }
                    let prefix = "bsave-\(rule.id)-\(entry.key)"
                    var id = prefix + (rule.done.contains(entry.key) ? "-\(before)-\(entry.amount)" : "")
                    // The same correction can come round again. Only the latest transfer being this one
                    // means it is already made.
                    let made = transactions.filter { $0.id == prefix || $0.id.hasPrefix(prefix + "-") }
                    let latest = made.last.map { $0.id == id || $0.id.hasPrefix(id + "#") } ?? false
                    if !latest && made.contains(where: { $0.id == id }) { id += "#\(made.count)" }
                    if !latest {
                        guard (try? saveTransaction(
                            id: id, ledgerId: rule.ledgerId, kind: .transfer, accountId: from,
                            peerAccountId: to, amountMajor: Double(value) / 100, dayKey: entry.day.description,
                            extras: TransactionExtras(note: "預算結餘 \(entry.key)"))) != nil else { break }
                        created += 1
                    }
                }
                budgetSaveRules![index].moved = (budgetSaveRules![index].moved ?? [:]).merging([entry.key: entry.amount]) { $1 }
                if rule.done.contains(entry.key) { continue }
                budgetSaveRules![index].done.append(entry.key)
            }
        }
        return created
    }
}
