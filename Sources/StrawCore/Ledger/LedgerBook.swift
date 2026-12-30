import Foundation

/// Two-decimal currency: 1 major unit = 100 minor units (SMB: `Math.round(major * 100)`).
public enum MoneyScale {
    public static func minor(fromMajor major: Double) throws -> MinorAmount {
        try Minor.normalize(major * 100)
    }
}

public enum CategoryKind: String, Codable, Equatable {
    case expense, income
}

public enum TransactionKind: String, Codable, Equatable, CaseIterable {
    case expense, income, transfer
    /// Signed cash movement from loans, claims or securities: not income, not expense.
    case adjust

    public var isFlow: Bool { self == .expense || self == .income }
}

/// Optional details of a transaction (SMB quick-add "附加資訊").
public struct TransactionExtras: Equatable {
    public var time: String?
    public var note: String
    public var includeInBudget: Bool
    public var includeInAnalysis: Bool
    public var isReimbursable: Bool

    public init(time: String? = nil, note: String = "", includeInBudget: Bool = true,
                includeInAnalysis: Bool = true, isReimbursable: Bool = false) {
        self.time = time
        self.note = note
        self.includeInBudget = includeInBudget
        self.includeInAnalysis = includeInAnalysis
        self.isReimbursable = isReimbursable
    }
}

public struct Ledger: Codable, Equatable, Identifiable {
    public let id: String
    public var name: String
    /// nil = calendar-month budget period; 1...31 = pay-cycle period starting on that day.
    public var payDay: Int?
    public var accountGroupOrder: [String]? = nil

    public init(id: String, name: String, payDay: Int? = nil) {
        self.id = id
        self.name = name
        self.payDay = payDay
    }
}

public struct Account: Codable, Equatable, Identifiable {
    public let id: String
    public let ledgerId: String
    public var name: String
    /// Starting balance in minor units (may be negative for a debt account).
    public var openingMinor: MinorAmount
    // Optional so files written by older builds still load.
    public var kind: AccountKind? = nil
    public var group: String? = nil
    public var includeInAssets: Bool? = nil
    public var includeInGroupStatistics: Bool? = nil
    public var creditLimitMinor: MinorAmount? = nil
    public var closeDay: Int? = nil
    public var dueDay: Int? = nil
    public var archived: Bool? = nil
    /// Deleted by the user but still named by old entries.
    public var deleted: Bool? = nil
    /// ISO currency code; nil means TWD.
    public var currency: String? = nil
    /// SF Symbol name; nil uses the default for the account kind.
    public var icon: String? = nil
}

public struct LedgerCategory: Codable, Equatable, Identifiable {
    public let id: String
    public let ledgerId: String
    public var name: String
    public var kind: CategoryKind
    /// SF Symbol name; nil for categories created before icons existed.
    public var icon: String? = nil
    public var group: String? = nil
    public var archived: Bool? = nil
    public var defaultReimbursable: Bool? = nil
    public var defaultInBudget: Bool? = nil
    public var defaultInAnalysis: Bool? = nil
    /// Deleted by the user but still named by old entries.
    public var deleted: Bool? = nil
}

public struct Transaction: Codable, Equatable, Identifiable {
    public let id: String
    public let ledgerId: String
    public var accountId: String
    /// Empty for transfers.
    public var categoryId: String
    public var kind: TransactionKind
    /// Signed minor amount: expense < 0, income > 0 (see `Posting`). Transfers store the moved amount, > 0.
    public var amountMinor: MinorAmount
    /// Calendar day, "YYYY-MM-DD" in the ledger's wall clock.
    public var dayKey: String
    public var note: String
    /// "HH:mm". The fields below are optional so files written by older builds still load.
    public var time: String? = nil
    /// Destination account of a transfer.
    public var peerAccountId: String? = nil
    public var includeInBudget: Bool? = nil
    public var includeInAnalysis: Bool? = nil
    public var isReimbursable: Bool? = nil
    /// TWD per unit of the account's currency when recorded; nil for TWD.
    public var rate: Double? = nil
    /// Amount received by a transfer between currencies.
    public var peerAmountMinor: MinorAmount? = nil
    /// The entry this one refunds (SMB `external_ref_id` of a refund).
    public var refundOf: String? = nil
    /// Card repayment aimed at one statement (its closing day); nil pays the oldest first.
    public var statementClose: String? = nil
}

/// Inclusive day range used for summaries.
public struct DayRange: Equatable {
    public let start: CivilDate
    public let end: CivilDate

    public init(start: CivilDate, end: CivilDate) {
        self.start = start
        self.end = end
    }

    public init?(period: BudgetPeriod) {
        guard let s = CivilDate(dayKey: period.startDate), let e = CivilDate(dayKey: period.endDate) else { return nil }
        self.init(start: s, end: e)
    }

    public func contains(_ dayKey: String) -> Bool {
        guard let d = CivilDate(dayKey: dayKey) else { return false }
        return d >= start && d <= end
    }
}

/// Sums clamp at the Int64 limits instead of trapping, so bad stored data can never crash-loop the app.
func saturatingAdd(_ a: MinorAmount, _ b: MinorAmount) -> MinorAmount {
    let (sum, overflow) = a.addingReportingOverflow(b)
    return overflow ? (b > 0 ? .max : .min) : sum
}

public struct PeriodSummary: Equatable {
    public let incomeMinor: MinorAmount
    public let expenseMinor: MinorAmount   // positive magnitude
    public var netMinor: MinorAmount { saturatingAdd(incomeMinor, -max(-MinorAmount.max, expenseMinor)) }
}

public enum LedgerBookError: Error, Equatable, CustomStringConvertible, LocalizedError {
    public var errorDescription: String? { description }
    case emptyName
    case notFound(String)
    case wrongLedger(String)
    case kindMismatch(category: CategoryKind, transaction: TransactionKind)
    case sameAccount
    case invalidDay(String)
    case invalidPayDay(Int)
    case amountTooLarge

    public var description: String {
        switch self {
        case .sameAccount: return "轉出與轉入帳戶不可相同"
        case .emptyName: return "名稱不可為空"
        case .notFound(let what): return "找不到\(what)"
        case .wrongLedger(let what): return "\(what) 不屬於此帳本"
        case .kindMismatch(let c, let t): return "分類為\(c.rawValue)，不可用於\(t.rawValue)交易"
        case .invalidDay(let d): return "日期格式錯誤：\(d)"
        case .amountTooLarge: return "金額超過上限"
        case .invalidPayDay(let d): return "發薪日需介於 1 到 31，目前為 \(d)"
        }
    }
}

/// The whole local data set. Pure value type: UI and storage live outside StrawCore.
public struct LedgerBook: Codable, Equatable {
    public static let currentVersion = 7
    /// Largest single amount: 100,000,000,000.00.
    public static let maxAmountMinor: MinorAmount = 10_000_000_000_000

    public var version: Int = LedgerBook.currentVersion
    public internal(set) var ledgers: [Ledger] = []
    public internal(set) var accounts: [Account] = []
    public internal(set) var categories: [LedgerCategory] = []
    public internal(set) var transactions: [Transaction] = []
    /// Optional so files written by older builds still load. Changed only through `BudgetBook.swift`.
    public internal(set) var budgetItems: [BudgetItem]? = nil
    public internal(set) var subscriptions: [Subscription]? = nil
    public internal(set) var jars: [SavingsJar]? = nil
    public internal(set) var loans: [Loan]? = nil
    public internal(set) var claims: [ClaimSheet]? = nil
    public internal(set) var advances: [Advance]? = nil
    public internal(set) var reimbursements: [Reimbursement]? = nil
    public internal(set) var holdings: [Holding]? = nil
    public internal(set) var budgetPools: [BudgetPool]? = nil
    public internal(set) var budgetSaveRules: [BudgetSaveRule]? = nil
    public internal(set) var addons: [AddonTemplate]? = nil
    public internal(set) var autoRules: [AutoRule]? = nil
    /// Categorising rules for imported bank entries and invoices (`ImportRules.swift`).
    public internal(set) var importRules: [ImportRule]? = nil
    /// What sync booked, for taking it back (`ImportLog.swift`).
    public internal(set) var importLog: [ImportRecord]? = nil
    public internal(set) var rates: [String: Double]? = nil
    public internal(set) var securitiesCostMode: Bool? = nil
    /// Carrier invoice numbers already booked.
    public internal(set) var importedInvoices: [String]? = nil
    /// SMB `retroactiveMode == "delta"`: settled auto-saves follow later corrections.
    public internal(set) var budgetSaveFollowsChanges: Bool? = nil

    mutating func append(_ transaction: Transaction) { transactions.append(transaction) }
    mutating func append(_ account: Account) { accounts.append(account) }
    mutating func append(_ category: LedgerCategory) { categories.append(category) }
    mutating func removeTransaction(id: String) { transactions.removeAll { $0.id == id } }

    public init() {}

    // MARK: - Ledgers, accounts, categories

    @discardableResult
    public mutating func addLedger(id: String = UUID().uuidString, name: String) throws -> Ledger {
        let ledger = Ledger(id: id, name: try Self.cleanName(name))
        ledgers.append(ledger)
        return ledger
    }

    @discardableResult
    public mutating func addAccount(
        ledgerId: String, name: String, openingMinor: MinorAmount = 0, id: String = UUID().uuidString
    ) throws -> Account {
        try requireLedger(ledgerId)
        let account = Account(id: id, ledgerId: ledgerId, name: try Self.cleanName(name), openingMinor: openingMinor)
        accounts.append(account)
        return account
    }

    /// Creates the account, or updates it when `id` already exists.
    @discardableResult
    public mutating func saveAccount(
        id: String = UUID().uuidString, ledgerId: String, profile: AccountProfile
    ) throws -> Account {
        try requireLedger(ledgerId)
        let name = try Self.cleanName(profile.name)
        for day in [profile.closeDay, profile.dueDay].compactMap({ $0 }) where !(1...31).contains(day) {
            throw LedgerBookError.invalidPayDay(day)
        }
        let limit = Self.maxAmountMinor
        guard profile.openingMinor >= -limit, profile.openingMinor <= limit,
              (0...limit).contains(profile.creditLimitMinor ?? 0) else { throw LedgerBookError.amountTooLarge }
        let credit = profile.kind == .credit
        let group = profile.group.trimmingCharacters(in: .whitespacesAndNewlines)
        var account = Account(id: id, ledgerId: ledgerId, name: name,
                              openingMinor: credit ? -profile.openingMinor : profile.openingMinor)
        account.kind = profile.kind
        account.group = credit || group.isEmpty ? nil : group
        account.includeInAssets = profile.includeInAssets
        account.includeInGroupStatistics = profile.includeInGroupStatistics
        account.creditLimitMinor = credit ? profile.creditLimitMinor : nil
        account.closeDay = credit ? profile.closeDay : nil
        account.dueDay = credit ? profile.dueDay : nil
        account.icon = profile.icon.isEmpty ? nil : profile.icon
        let code = profile.currency.uppercased()
        guard code.count == 3 else { throw StrawCoreError("幣別格式錯誤") }
        account.currency = code == Self.baseCurrency ? nil : code
        if let old = accounts.first(where: { $0.id == id }), old.currencyCode != code,
           transactions.contains(where: { $0.accountId == id || $0.peerAccountId == id }) {
            throw StrawCoreError("已有交易的帳戶不能改幣別")
        }
        if let index = accounts.firstIndex(where: { $0.id == id }) {
            guard accounts[index].ledgerId == ledgerId else { throw LedgerBookError.wrongLedger("帳戶") }
            account.archived = accounts[index].archived
            accounts[index] = account
        } else {
            accounts.append(account)
        }
        return account
    }

    /// Archived accounts keep their history but disappear from lists and pickers.
    /// Restoring with `today` drops the subscription charges missed while archived.
    public mutating func setArchived(_ archived: Bool, accountId: String, today: CivilDate? = nil) throws {
        guard let index = accounts.firstIndex(where: { $0.id == accountId }) else {
            throw LedgerBookError.notFound("帳戶")
        }
        if !archived, accounts[index].isArchived, let today, var subs = subscriptions {
            for i in subs.indices where subs[i].accountId == accountId { subs[i].rule.skip(through: today) }
            subscriptions = subs
        }
        accounts[index].archived = archived
    }

    @discardableResult
    public mutating func addCategory(
        ledgerId: String, name: String, kind: CategoryKind, id: String = UUID().uuidString, icon: String? = nil
    ) throws -> LedgerCategory {
        try requireLedger(ledgerId)
        let category = LedgerCategory(id: id, ledgerId: ledgerId, name: try Self.cleanName(name), kind: kind, icon: icon)
        categories.append(category)
        return category
    }

    /// Creates the category, or updates it when `id` already exists.
    @discardableResult
    public mutating func saveCategory(
        id: String = UUID().uuidString, ledgerId: String, profile: CategoryProfile
    ) throws -> LedgerCategory {
        try requireLedger(ledgerId)
        let group = profile.group.trimmingCharacters(in: .whitespacesAndNewlines)
        var category = LedgerCategory(id: id, ledgerId: ledgerId, name: try Self.cleanName(profile.name),
                                      kind: profile.kind, icon: profile.icon)
        category.group = group.isEmpty ? nil : group
        category.defaultReimbursable = profile.kind == .expense && profile.defaultReimbursable
        category.defaultInBudget = profile.defaultInBudget
        category.defaultInAnalysis = profile.defaultInAnalysis
        if let index = categories.firstIndex(where: { $0.id == id }) {
            guard categories[index].ledgerId == ledgerId else { throw LedgerBookError.wrongLedger("分類") }
            guard categories[index].kind == profile.kind else {
                throw LedgerBookError.kindMismatch(category: categories[index].kind,
                                                   transaction: profile.kind == .income ? .income : .expense)
            }
            category.archived = categories[index].archived
            category.deleted = categories[index].deleted
            categories[index] = category
        } else {
            categories.append(category)
        }
        return category
    }

    public mutating func setArchived(_ archived: Bool, categoryId: String) throws {
        guard let index = categories.firstIndex(where: { $0.id == categoryId }) else {
            throw LedgerBookError.notFound("分類")
        }
        categories[index].archived = archived
    }

    /// Sets the budget period mode for a ledger. Pass nil for calendar months.
    /// With `today`, the current budgets move along to the new period when it has none (SMB `applyLedgerBudgetPeriodSettings`).
    public mutating func setPayDay(_ payDay: Int?, ledgerId: String, today: CivilDate? = nil) throws {
        guard let index = ledgers.firstIndex(where: { $0.id == ledgerId }) else {
            throw LedgerBookError.notFound("帳本")
        }
        if let day = payDay, !(1...31).contains(day) {
            throw LedgerBookError.invalidPayDay(day)
        }
        let old = ledgers[index].payDay
        ledgers[index].payDay = payDay
        guard let today, old != payDay else { return }
        let source = Self.periodKey(containing: today, payDay: old)
        let target = Self.periodKey(containing: today, payDay: payDay)
        if budgetItems(ledgerId: ledgerId, periodKey: target).isEmpty
            && budgetPools(ledgerId: ledgerId, periodKey: target).isEmpty {
            copyBudget(ledgerId: ledgerId, from: source, to: target)
        }
    }

    /// Budget period containing `today` for this ledger (calendar month, or pay cycle when set).
    public func period(ledgerId: String, containing today: CivilDate) -> DayRange? {
        guard let ledger = ledgers.first(where: { $0.id == ledgerId }) else { return nil }
        if let payDay = ledger.payDay {
            let period = PayCycle.period(containing: today, payDay: payDay)
            return DayRange(start: CivilDate(dayKey: period.startDate)!, end: CivilDate(dayKey: period.endDate)!)
        }
        return DayRange(period: PayCycle.calendarMonth(year: today.year, month: today.month))
    }

    // MARK: - Transactions

    /// Adds an expense or income. `amountMajor` is the typed value (e.g. 12.5), already evaluated.
    @discardableResult
    public mutating func addTransaction(
        ledgerId: String,
        accountId: String,
        categoryId: String,
        kind: CategoryKind,
        amountMajor: Double,
        dayKey: String,
        note: String = "",
        id: String = UUID().uuidString
    ) throws -> Transaction {
        let tx = try makeTransaction(
            id: id, ledgerId: ledgerId, kind: kind == .income ? .income : .expense, accountId: accountId,
            peerAccountId: nil, categoryId: categoryId, amountMajor: amountMajor, dayKey: dayKey,
            extras: TransactionExtras(note: note))
        transactions.append(tx)
        return tx
    }

    /// Adds any kind, or replaces the transaction with the same id (keeping its place in the list).
    @discardableResult
    public mutating func saveTransaction(
        id: String = UUID().uuidString,
        ledgerId: String,
        kind: TransactionKind,
        accountId: String,
        peerAccountId: String? = nil,
        categoryId: String = "",
        amountMajor: Double,
        dayKey: String,
        extras: TransactionExtras = TransactionExtras(),
        allowNoCategory: Bool = false
    ) throws -> Transaction {
        var tx = try makeTransaction(
            id: id, ledgerId: ledgerId, kind: kind, accountId: accountId, peerAccountId: peerAccountId,
            categoryId: categoryId, amountMajor: amountMajor, dayKey: dayKey, extras: extras,
            allowNoCategory: allowNoCategory)
        try requireUnmanaged(id)
        if let old = transactions.first(where: { $0.id == id }) {
            // Fields the form does not carry.
            tx.refundOf = old.refundOf
            if old.kind == tx.kind && old.peerAccountId == tx.peerAccountId { tx.statementClose = old.statementClose }
            if let refunded = refund(of: id),
               tx.kind != old.kind || abs(tx.amountMinor) < abs(refunded.amountMinor) {
                throw StrawCoreError("這筆交易已有退款，金額不可小於退款金額，也不能改類型")
            }
        }
        if let index = transactions.firstIndex(where: { $0.id == id }) {
            guard transactions[index].ledgerId == ledgerId else { throw LedgerBookError.wrongLedger("交易") }
            transactions[index] = tx
        } else {
            transactions.append(tx)
        }
        return tx
    }

    private func makeTransaction(
        id: String, ledgerId: String, kind: TransactionKind, accountId: String, peerAccountId: String?,
        categoryId: String, amountMajor: Double, dayKey: String, extras: TransactionExtras, allowNoCategory: Bool = false
    ) throws -> Transaction {
        try requireLedger(ledgerId)
        _ = try requireAccount(accountId, ledgerId: ledgerId)
        guard kind != .adjust else { throw StrawCoreError("此類交易由借貸、請款或證券產生") }
        if kind != .transfer && (jars ?? []).contains(where: { $0.id == accountId }) {
            throw StrawCoreError("存錢罐僅支援存入與提取，請使用轉帳")
        }
        var peer: String?
        var usedCategory = ""
        if kind == .transfer {
            guard let destination = peerAccountId, !destination.isEmpty else { throw LedgerBookError.notFound("轉入帳戶") }
            _ = try requireAccount(destination, ledgerId: ledgerId)
            guard destination != accountId else { throw LedgerBookError.sameAccount }
            peer = destination
        } else if !(allowNoCategory && categoryId.isEmpty) {
            // Imports may leave an entry uncategorised; a category that is given still has to fit.
            let category = try requireCategory(categoryId, ledgerId: ledgerId)
            guard category.kind.rawValue == kind.rawValue else {
                throw LedgerBookError.kindMismatch(category: category.kind, transaction: kind)
            }
            usedCategory = categoryId
        }
        guard CivilDate(dayKey: dayKey) != nil else { throw LedgerBookError.invalidDay(dayKey) }

        let magnitude = try Minor.assertPositive(try MoneyScale.minor(fromMajor: amountMajor).asDouble)
        guard magnitude <= Self.maxAmountMinor else { throw LedgerBookError.amountTooLarge }
        let stored = kind == .transfer
            ? magnitude
            : try Posting.signedIncomeExpense(type: kind.rawValue, amountMinor: Double(magnitude))
        var result = Transaction(
            id: id, ledgerId: ledgerId, accountId: accountId, categoryId: usedCategory,
            kind: kind, amountMinor: stored, dayKey: dayKey, note: extras.note, time: extras.time,
            peerAccountId: peer, includeInBudget: extras.includeInBudget,
            includeInAnalysis: extras.includeInAnalysis, isReimbursable: kind == .expense && extras.isReimbursable)
        try applyRates(&result)
        return result
    }

    private func applyRates(_ tx: inout Transaction) throws {
        func currency(_ id: String) -> String { accounts.first { $0.id == id }?.currencyCode ?? Self.baseCurrency }
        func required(_ code: String) throws -> Double {
            guard let value = rate(of: code) else { throw StrawCoreError("請先到設定填寫 \(code) 匯率") }
            return value
        }
        let source = currency(tx.accountId)
        let old = transactions.first { $0.id == tx.id && $0.accountId == tx.accountId }
        if source != Self.baseCurrency { tx.rate = try old?.rate ?? required(source) }
        if tx.kind == .transfer, let peer = tx.peerAccountId, currency(peer) != source {
            if let old, old.peerAccountId == peer, old.amountMinor == tx.amountMinor {
                tx.peerAmountMinor = old.peerAmountMinor
            } else {
                tx.peerAmountMinor = try Minor.normalize(
                    Double(tx.amountMinor) * (tx.rate ?? 1) / required(currency(peer)))
            }
        }
    }

    /// Entries created by loans, claims or securities (or listed on a claim sheet) change only there.
    public func isManaged(_ id: String) -> Bool {
        transactions.contains { $0.id == id && ($0.kind == .adjust || $0.id.hasPrefix("int-") || $0.id.hasPrefix("pnl-")) }
            || (claims ?? []).contains { $0.transactionIds.contains(id) }
            || (reimbursements ?? []).contains { $0.id == id && $0.settled }
    }

    private func requireUnmanaged(_ id: String) throws {
        if isManaged(id) { throw StrawCoreError("這筆交易由借貸、請款單、證券或匯入調整管理，不能在這裡修改") }
    }

    public mutating func deleteTransaction(id: String) throws {
        // Refunds are read-only but removable, and go away with their source.
        if !transactions.contains(where: { $0.id == id && $0.refundSourceId != nil }) { try requireUnmanaged(id) }
        guard let index = transactions.firstIndex(where: { $0.id == id }) else {
            throw LedgerBookError.notFound("交易")
        }
        let removed = transactions.remove(at: index)
        transactions.removeAll { $0.refundSourceId == id }
        rememberRemovedImport(removed)
    }

    // MARK: - Queries

    /// Account balance = opening + all its transactions.
    public func balance(accountId: String) -> MinorAmount? {
        guard let account = accounts.first(where: { $0.id == accountId }) else { return nil }
        return transactions.reduce(account.openingMinor) { total, tx in
            if tx.kind == .transfer {
                if tx.accountId == accountId { return saturatingAdd(total, -max(-MinorAmount.max, tx.amountMinor)) }
                if tx.peerAccountId == accountId { return saturatingAdd(total, tx.peerAmountMinor ?? tx.amountMinor) }
                return total
            }
            return tx.accountId == accountId ? saturatingAdd(total, tx.amountMinor) : total
        }
    }

    public func transactions(ledgerId: String, in range: DayRange) -> [Transaction] {
        // Newest day first, then latest time; ties go to the most recently added (array order).
        transactions
            .enumerated()
            .filter { $0.element.ledgerId == ledgerId && range.contains($0.element.dayKey) }
            .sorted { ($0.element.dayKey, $0.element.time ?? "", $0.offset) > ($1.element.dayKey, $1.element.time ?? "", $1.offset) }
            .map(\.element)
    }

    public func summary(ledgerId: String, in range: DayRange) -> PeriodSummary {
        homeTotals(transactions.filter { $0.ledgerId == ledgerId && range.contains($0.dayKey) })
    }

    public func accounts(ledgerId: String) -> [Account] { accounts.filter { $0.ledgerId == ledgerId } }
    public func categories(ledgerId: String, kind: CategoryKind? = nil) -> [LedgerCategory] {
        categories.filter { $0.ledgerId == ledgerId && (kind == nil || $0.kind == kind) }
    }

    // MARK: - Validation helpers

    private func requireLedger(_ id: String) throws {
        guard ledgers.contains(where: { $0.id == id }) else { throw LedgerBookError.notFound("帳本") }
    }

    private func requireAccount(_ id: String, ledgerId: String) throws -> Account {
        guard let account = accounts.first(where: { $0.id == id }) else { throw LedgerBookError.notFound("帳戶") }
        guard account.ledgerId == ledgerId else { throw LedgerBookError.wrongLedger("帳戶") }
        return account
    }

    private func requireCategory(_ id: String, ledgerId: String) throws -> LedgerCategory {
        guard let category = categories.first(where: { $0.id == id }) else { throw LedgerBookError.notFound("分類") }
        guard category.ledgerId == ledgerId else { throw LedgerBookError.wrongLedger("分類") }
        return category
    }

    static func cleanName(_ raw: String) throws -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw LedgerBookError.emptyName }
        return name
    }
}

private extension MinorAmount {
    var asDouble: Double { Double(self) }
}
