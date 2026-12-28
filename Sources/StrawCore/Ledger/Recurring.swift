import Foundation

/// A repeat rule shared by subscriptions and savings-jar auto save.
public struct Recurrence: Codable, Equatable {
    public var startDay: String
    public var intervalValue: Int
    /// "day", "month" or "year".
    public var unit: String
    public var chargeDay: Int?
    public var paused: Bool
    /// Occurrences up to and including this day have been handled.
    public var doneThrough: String?

    public init(startDay: String, intervalValue: Int = 1, unit: String = "month", chargeDay: Int? = nil,
                paused: Bool = false, doneThrough: String? = nil) {
        self.startDay = startDay
        self.intervalValue = intervalValue
        self.unit = unit
        self.chargeDay = chargeDay
        self.paused = paused
        self.doneThrough = doneThrough
    }

    var item: SubscriptionItem? {
        CivilDate(dayKey: startDay).map {
            SubscriptionItem(startDate: $0, intervalValue: max(1, intervalValue), unit: SubscriptionUnit(raw: unit),
                             chargeDay: chargeDay, paused: paused)
        }
    }

    /// Unhandled occurrences up to `today`, oldest first. At most `limit` per run.
    public func due(through today: CivilDate, limit: Int = 400) -> [CivilDate] {
        guard let item else { return [] }
        let done = doneThrough.flatMap { CivilDate(dayKey: $0) }
        let dates = SubscriptionSchedule.chargeDates(through: today, item).filter { done == nil || $0 > done! }
        return Array(dates.prefix(limit))
    }

    /// Marks everything up to `day` as handled without recording it.
    mutating func skip(through day: CivilDate) {
        if let done = doneThrough.flatMap({ CivilDate(dayKey: $0) }), done >= day { return }
        doneThrough = day.description
    }

    public func next(after today: CivilDate) -> CivilDate? {
        guard let item, !paused else { return nil }
        return SubscriptionSchedule.nextChargeDate(item, today: today)
    }
}

public struct Subscription: Codable, Equatable, Identifiable {
    public let id: String
    public let ledgerId: String
    public var name: String
    public var amountMinor: MinorAmount
    public var accountId: String
    public var categoryId: String
    public var note: String
    public var rule: Recurrence

    public init(id: String = UUID().uuidString, ledgerId: String, name: String, amountMinor: MinorAmount,
                accountId: String, categoryId: String, note: String = "", rule: Recurrence) {
        self.id = id
        self.ledgerId = ledgerId
        self.name = name
        self.amountMinor = amountMinor
        self.accountId = accountId
        self.categoryId = categoryId
        self.note = note
        self.rule = rule
    }
}

/// A savings jar is an account with a goal and optional automatic deposits.
public struct SavingsJar: Codable, Equatable, Identifiable {
    /// The jar's account.
    public let id: String
    public let ledgerId: String
    public var targetMinor: MinorAmount?
    public var autoSourceAccountId: String?
    public var autoAmountMinor: MinorAmount?
    public var autoRule: Recurrence?

    public init(id: String = UUID().uuidString, ledgerId: String, targetMinor: MinorAmount? = nil,
                autoSourceAccountId: String? = nil, autoAmountMinor: MinorAmount? = nil, autoRule: Recurrence? = nil) {
        self.id = id
        self.ledgerId = ledgerId
        self.targetMinor = targetMinor
        self.autoSourceAccountId = autoSourceAccountId
        self.autoAmountMinor = autoAmountMinor
        self.autoRule = autoRule
    }
}

public struct CardStatus: Equatable {
    public let debtMinor: MinorAmount
    public let availableMinor: MinorAmount?
    public let utilization: Double?
    /// Last closed statement, when the card has a close day.
    public let statementCloseDay: CivilDate?
    public let statementBalanceMinor: MinorAmount
    public let remainingMinor: MinorAmount
    public let dueDay: CivilDate?
    public let isOverdue: Bool
}

extension LedgerBook {

    public mutating func saveSubscription(_ sub: Subscription) throws {
        var sub = sub
        sub.name = try Self.cleanName(sub.name)
        guard accounts.contains(where: { $0.id == sub.accountId && $0.ledgerId == sub.ledgerId }) else {
            throw LedgerBookError.notFound("帳戶")
        }
        guard categories.contains(where: { $0.id == sub.categoryId && $0.ledgerId == sub.ledgerId && $0.kind == .expense })
        else { throw LedgerBookError.notFound("支出分類") }
        try validate(amount: sub.amountMinor)
        try validate(rule: sub.rule)
        var list = subscriptions ?? []
        if let i = list.firstIndex(where: { $0.id == sub.id }) { list[i] = sub } else { list.append(sub) }
        subscriptions = list
    }

    public mutating func deleteSubscription(id: String) {
        subscriptions = (subscriptions ?? []).filter { $0.id != id }
    }

    /// Creates the jar account when needed and stores its goal and auto-save rule.
    public mutating func saveJar(_ jar: SavingsJar, name: String, includeInAssets: Bool? = nil) throws {
        if let target = jar.targetMinor { try validate(amount: target) }
        if let rule = jar.autoRule {
            guard let source = jar.autoSourceAccountId, source != jar.id,
                  accounts.contains(where: { $0.id == source && $0.ledgerId == jar.ledgerId }) else {
                throw LedgerBookError.notFound("轉出帳戶")
            }
            if (jars ?? []).contains(where: { $0.id == source }) { throw StrawCoreError("自動存錢來源帳戶不可為存錢罐") }
            let currency = accounts.first { $0.id == jar.id }?.currencyCode ?? Self.baseCurrency
            guard accounts.first(where: { $0.id == source })?.currencyCode == currency else {
                throw StrawCoreError("自動存錢來源帳戶需與存錢罐幣別相同")
            }
            try validate(amount: jar.autoAmountMinor ?? 0)
            try validate(rule: rule)
        }
        var profile = accounts.first { $0.id == jar.id }?.profile ?? AccountProfile(name: name, group: "存錢筒")
        profile.name = name
        // SMB: a new jar stays out of total assets unless asked otherwise.
        let isNew = !accounts.contains { $0.id == jar.id }
        profile.includeInAssets = includeInAssets ?? (isNew ? false : profile.includeInAssets)
        try saveAccount(id: jar.id, ledgerId: jar.ledgerId, profile: profile)
        var list = jars ?? []
        if let i = list.firstIndex(where: { $0.id == jar.id }) { list[i] = jar } else { list.append(jar) }
        jars = list
    }

    /// Records every subscription charge and automatic deposit that is due. Safe to call repeatedly.
    @discardableResult
    public mutating func runDue(today: CivilDate) -> Int {
        var created = 0
        var subs = subscriptions ?? []
        for i in subs.indices {
            let sub = subs[i]
            // Days the app was not opened on are recorded on the next run, each under its own date.
            // An archived account is not charged, and those days are not made up later.
            if accounts.contains(where: { $0.id == sub.accountId && $0.archived == true }) {
                subs[i].rule.skip(through: today)
                continue
            }
            for date in sub.rule.due(through: today) {
                let id = "sub-\(sub.id)-\(date)"
                if !transactions.contains(where: { $0.id == id }) {
                    // A missing account or category stops this subscription; it is retried next time.
                    guard (try? saveTransaction(
                        id: id, ledgerId: sub.ledgerId, kind: .expense, accountId: sub.accountId,
                        categoryId: sub.categoryId, amountMajor: Double(sub.amountMinor) / 100, dayKey: date.description,
                        extras: TransactionExtras(note: "訂閱扣款：\(sub.name)" + (sub.note.isEmpty ? "" : "\n\(sub.note)")))) != nil else { break }
                    created += 1
                }
                subs[i].rule.doneThrough = date.description
            }
        }
        if subscriptions != nil { subscriptions = subs }

        var all = jars ?? []
        for i in all.indices {
            let jar = all[i]
            guard let rule = jar.autoRule, let source = jar.autoSourceAccountId, let amount = jar.autoAmountMinor,
                  accounts.first(where: { $0.id == jar.id })?.isArchived == false else { continue }
            for date in rule.due(through: today) {
                let id = "jar-\(jar.id)-\(date)"
                if !transactions.contains(where: { $0.id == id }) {
                    guard (try? saveTransaction(
                        id: id, ledgerId: jar.ledgerId, kind: .transfer, accountId: source, peerAccountId: jar.id,
                        amountMajor: Double(amount) / 100, dayKey: date.description,
                        extras: TransactionExtras(note: "自動存錢"))) != nil else { break }
                    created += 1
                }
                all[i].autoRule?.doneThrough = date.description
            }
        }
        if jars != nil { jars = all }
        created += runBudgetSave(today: today)
        return created + settleDueTrades(today: today)
    }

    /// Statement view of a credit account. A negative balance is debt.
    public func cardStatus(accountId: String, today: CivilDate) -> CardStatus? {
        guard let account = accounts.first(where: { $0.id == accountId }), account.accountKind == .credit,
              let balance = balance(accountId: accountId) else { return nil }
        let debt = max(0, -max(balance, -MinorAmount.max))
        let limit = account.creditLimitMinor
        var close: CivilDate?
        var statement: MinorAmount = 0
        var remaining: MinorAmount = 0
        var due: CivilDate?
        if let closeDay = account.closeDay {
            let open = CreditPeriod.period(containing: today, closeDay: closeDay)
            let lastClose = open.start.adding(days: -1)
            close = lastClose
            var atClose = account.openingMinor
            var paid: MinorAmount = 0
            for row in history(accountId: accountId) {
                guard let day = CivilDate(dayKey: row.transaction.dayKey) else { continue }
                if day <= lastClose { atClose = saturatingAdd(atClose, row.changeMinor) }
                else if day <= today && row.changeMinor > 0 && row.transaction.refundSourceId == nil { paid = saturatingAdd(paid, row.changeMinor) }
            }
            statement = max(0, -max(atClose, -MinorAmount.max))
            remaining = CreditPeriod.remainingMinor(closingBalanceMinor: statement, paidMinor: paid)
            due = account.dueDay.map { CreditPeriod.dueDate(closeDate: lastClose, paymentDueDay: $0) }
        }
        return CardStatus(
            debtMinor: debt,
            availableMinor: limit.map { max(0, $0 - min(debt, $0)) },
            utilization: limit.flatMap { $0 > 0 ? Double(debt) / Double($0) : nil },
            statementCloseDay: close, statementBalanceMinor: statement, remainingMinor: remaining, dueDay: due,
            isOverdue: remaining > 0 && due.map { today > $0 } == true)
    }

    private func validate(amount: MinorAmount) throws {
        guard amount > 0 else { throw StrawCoreError("金額必須大於 0") }
        guard amount <= Self.maxAmountMinor else { throw LedgerBookError.amountTooLarge }
    }

    private func validate(rule: Recurrence) throws {
        guard let start = CivilDate(dayKey: rule.startDay), start.year >= 2000 else {
            throw LedgerBookError.invalidDay(rule.startDay)
        }
        guard (1...999).contains(rule.intervalValue) else { throw StrawCoreError("週期必須介於 1 到 999") }
    }
}
