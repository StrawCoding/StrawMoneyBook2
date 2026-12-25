import Foundation

// MARK: - Shared budget pools

/// Several categories sharing one amount (SMB `budget_containers`).
public struct BudgetPool: Codable, Equatable, Identifiable {
    public let id: String
    public let ledgerId: String
    public var periodKey: String
    public var name: String
    /// Whole period, or per day when `isDaily`.
    public var amountMinor: MinorAmount
    public var isDaily: Bool
    public var categoryIds: [String]
    /// SMB `surplus_mode`: nil or true rolls what is left back into the pool, false saves it.
    public var rolls: Bool? = nil
    /// SMB pool child items: a category's own budget inside the pool.
    public var children: [PoolChild]? = nil

    public init(id: String = UUID().uuidString, ledgerId: String, periodKey: String, name: String,
                amountMinor: MinorAmount, isDaily: Bool = false, categoryIds: [String]) {
        self.id = id
        self.ledgerId = ledgerId
        self.periodKey = periodKey
        self.name = name
        self.amountMinor = amountMinor
        self.isDaily = isDaily
        self.categoryIds = categoryIds
    }

    var container: PoolContainer {
        PoolContainer(amountMinor: amountMinor, periodMode: isDaily ? .daily : .monthly,
                      surplusModeRaw: rolls == false ? "save" : "roll")
    }
}

public struct PoolChild: Codable, Equatable {
    public var categoryId: String
    public var amountMinor: MinorAmount
    public var isDaily: Bool
    public var ruleUnit: DayRuleUnit?
    public var ruleValues: [Int]

    public init(categoryId: String, amountMinor: MinorAmount, isDaily: Bool = false, ruleUnit: DayRuleUnit? = nil,
                ruleValues: [Int] = []) {
        self.categoryId = categoryId
        self.amountMinor = amountMinor
        self.isDaily = isDaily
        self.ruleUnit = ruleUnit
        self.ruleValues = ruleValues
    }

    /// The same daily rules as a budget item.
    public func item(of pool: BudgetPool) -> BudgetItem {
        BudgetItem(id: "\(pool.id)/\(categoryId)", ledgerId: pool.ledgerId, periodKey: pool.periodKey,
                   categoryId: categoryId, amountMinor: amountMinor, isDaily: isDaily, ruleUnit: ruleUnit,
                   ruleValues: ruleValues)
    }
}

/// SMB add-on item: a named amount added while bookkeeping.
public struct AddonTemplate: Codable, Equatable, Identifiable {
    public let id: String
    public let ledgerId: String
    public var name: String
    /// Preset amount; 0 means it is typed when used.
    public var amountMinor: MinorAmount
    public var isMinus: Bool? = nil
}

/// SMB auto-fill rule: text containing `keyword` picks a category and optionally an account.
public struct AutoRule: Codable, Equatable, Identifiable {
    public let id: String
    public let ledgerId: String
    public var keyword: String
    public var categoryId: String
    public var accountId: String?
}

extension LedgerBook {
    public func budgetPools(ledgerId: String, periodKey: String) -> [BudgetPool] {
        (budgetPools ?? []).filter { $0.ledgerId == ledgerId && $0.periodKey == periodKey }
    }

    public func poolStats(_ pool: BudgetPool, range: DayRange, day: CivilDate) -> PoolStats {
        let ids = Set(pool.categoryIds)
        var period: MinorAmount = 0, onDay: MinorAmount = 0
        for tx in netTransactions where tx.ledgerId == pool.ledgerId && tx.kind == .expense && tx.includeInBudget != false
            && ids.contains(tx.categoryId) && range.contains(tx.dayKey) {
            let spent = tx.baseMinor == .min ? .max : -tx.baseMinor
            period = saturatingAdd(period, spent)
            if tx.dayKey == day.description { onDay = saturatingAdd(onDay, spent) }
        }
        return SharedPool.stats(container: pool.container, period: range, spentPeriodMinor: period,
                                spentOnDayMinor: onDay, day: day)
    }

    /// Spending of each pooled category in the period, largest first, and the entries behind it.
    public func poolDetail(_ pool: BudgetPool, range: DayRange)
        -> (categories: [(id: String, spentMinor: MinorAmount)], entries: [Transaction]) {
        let ids = Set(pool.categoryIds)
        let entries = netTransactions.filter {
            $0.ledgerId == pool.ledgerId && $0.kind == .expense && $0.includeInBudget != false
                && ids.contains($0.categoryId) && range.contains($0.dayKey)
        }.sorted { $0.dayKey > $1.dayKey }
        var sums: [String: MinorAmount] = [:]
        for tx in entries { sums[tx.categoryId] = saturatingAdd(sums[tx.categoryId] ?? 0, tx.baseMinor == .min ? .max : -tx.baseMinor) }
        return (pool.categoryIds.map { (id: $0, spentMinor: sums[$0] ?? 0) }
            .sorted { ($0.spentMinor, $1.id) > ($1.spentMinor, $0.id) }, entries)
    }

    public mutating func saveBudgetPool(_ pool: BudgetPool) throws {
        var pool = pool
        pool.name = try Self.cleanName(pool.name)
        guard pool.amountMinor > 0 else { throw StrawCoreError("預算金額必須大於 0") }
        guard pool.amountMinor <= Self.maxAmountMinor else { throw LedgerBookError.amountTooLarge }
        let expense = Set(categories.filter { $0.ledgerId == pool.ledgerId && $0.kind == .expense }.map(\.id))
        guard !pool.categoryIds.isEmpty, pool.categoryIds.allSatisfy(expense.contains) else {
            throw StrawCoreError("請選擇支出分類")
        }
        let others = budgetPools(ledgerId: pool.ledgerId, periodKey: pool.periodKey)
            .filter { $0.id != pool.id }.flatMap(\.categoryIds)
        let taken = Set(others + budgetItems(ledgerId: pool.ledgerId, periodKey: pool.periodKey).map(\.categoryId))
        guard taken.isDisjoint(with: pool.categoryIds) else { throw StrawCoreError("有分類本期已經有預算") }
        pool.children = pool.children.map { $0.filter { $0.amountMinor > 0 && pool.categoryIds.contains($0.categoryId) } }
        var list = budgetPools ?? []
        if let i = list.firstIndex(where: { $0.id == pool.id }) { list[i] = pool } else { list.append(pool) }
        budgetPools = list
    }

    public mutating func deleteBudgetPool(id: String) {
        budgetPools = (budgetPools ?? []).filter { $0.id != id }
    }

    public mutating func saveAddon(id: String = UUID().uuidString, ledgerId: String, name: String,
                                   amountMinor: MinorAmount = 0, isMinus: Bool = false) throws {
        guard amountMinor >= 0, amountMinor <= Self.maxAmountMinor else { throw StrawCoreError("金額必須大於 0") }
        addons = (addons ?? []).filter { $0.id != id }
            + [AddonTemplate(id: id, ledgerId: ledgerId, name: try Self.cleanName(name), amountMinor: amountMinor,
                             isMinus: isMinus)]
    }

    public mutating func deleteAddon(id: String) { addons = (addons ?? []).filter { $0.id != id } }

    public mutating func saveRule(id: String = UUID().uuidString, ledgerId: String, keyword: String,
                                  categoryId: String, accountId: String?) throws {
        guard categories.contains(where: { $0.id == categoryId && $0.ledgerId == ledgerId }) else {
            throw LedgerBookError.notFound("分類")
        }
        autoRules = (autoRules ?? []).filter { $0.id != id }
            + [AutoRule(id: id, ledgerId: ledgerId, keyword: try Self.cleanName(keyword),
                        categoryId: categoryId, accountId: accountId)]
    }

    public mutating func deleteRule(id: String) { autoRules = (autoRules ?? []).filter { $0.id != id } }

    /// Longest matching keyword wins.
    public func matchingRule(_ text: String, ledgerId: String) -> AutoRule? {
        (autoRules ?? []).filter { $0.ledgerId == ledgerId && text.localizedCaseInsensitiveContains($0.keyword) }
            .max { $0.keyword.count < $1.keyword.count }
    }

    // MARK: - Foreign currency

    public static let baseCurrency = "TWD"

    /// TWD for one unit of `currency`; nil when not set.
    public func rate(of currency: String) -> Double? {
        currency == Self.baseCurrency ? 1 : rates?[currency]
    }

    /// Sets the manual rate and fills entries that were recorded without one (e.g. imported).
    public mutating func setRate(currency: String, rate: Double) throws {
        let code = currency.uppercased()
        guard code.count == 3, code != Self.baseCurrency, rate.isFinite, rate > 0, rate < 1_000_000 else {
            throw StrawCoreError("匯率或幣別格式錯誤")
        }
        rates = (rates ?? [:]).merging([code: rate]) { _, new in new }
        let ids = Set(accounts.filter { $0.currencyCode == code }.map(\.id))
        for i in transactions.indices where ids.contains(transactions[i].accountId) && transactions[i].rate == nil {
            transactions[i].rate = rate
        }
    }

    /// TWD per unit of each currency, from a table of units per US dollar.
    public static func twdRates(unitsPerUSD: [String: Double], codes: [String]) -> [String: Double] {
        guard let twd = unitsPerUSD[baseCurrency], twd.isFinite, twd > 0 else { return [:] }
        var out: [String: Double] = [:]
        for code in codes where code != baseCurrency {
            if let units = unitsPerUSD[code], units.isFinite, units > 0 { out[code] = twd / units }
        }
        return out
    }

    func toBase(_ minor: MinorAmount, accountId: String) -> MinorAmount {
        guard let account = accounts.first(where: { $0.id == accountId }), account.currencyCode != Self.baseCurrency,
              let rate = rate(of: account.currencyCode) else { return minor }
        return (try? Minor.normalize(Double(minor) * rate)) ?? minor
    }
}

extension Account {
    public var currencyCode: String { currency ?? LedgerBook.baseCurrency }
}

extension Transaction {
    /// Amount in the base currency, at the rate recorded with the entry.
    public var baseMinor: MinorAmount {
        guard let rate else { return amountMinor }
        return (try? Minor.normalize(Double(amountMinor) * rate)) ?? amountMinor
    }
}
