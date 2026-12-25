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

public struct Ledger: Codable, Equatable, Identifiable {
    public let id: String
    public var name: String
    /// nil = calendar-month budget period; 1...31 = pay-cycle period starting on that day.
    public var payDay: Int?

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
}

public struct LedgerCategory: Codable, Equatable, Identifiable {
    public let id: String
    public let ledgerId: String
    public var name: String
    public var kind: CategoryKind
}

public struct Transaction: Codable, Equatable, Identifiable {
    public let id: String
    public let ledgerId: String
    public var accountId: String
    public var categoryId: String
    public var kind: CategoryKind
    /// Signed minor amount as stored: expense < 0, income > 0 (see `Posting`).
    public var amountMinor: MinorAmount
    /// Calendar day, "YYYY-MM-DD" in the ledger's wall clock.
    public var dayKey: String
    public var note: String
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
    case kindMismatch(category: CategoryKind, transaction: CategoryKind)
    case invalidDay(String)
    case invalidPayDay(Int)
    case amountTooLarge

    public var description: String {
        switch self {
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
    public static let currentVersion = 1
    /// Largest single amount: 100,000,000,000.00.
    public static let maxAmountMinor: MinorAmount = 10_000_000_000_000

    public var version: Int = LedgerBook.currentVersion
    public private(set) var ledgers: [Ledger] = []
    public private(set) var accounts: [Account] = []
    public private(set) var categories: [LedgerCategory] = []
    public private(set) var transactions: [Transaction] = []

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

    @discardableResult
    public mutating func addCategory(
        ledgerId: String, name: String, kind: CategoryKind, id: String = UUID().uuidString
    ) throws -> LedgerCategory {
        try requireLedger(ledgerId)
        let category = LedgerCategory(id: id, ledgerId: ledgerId, name: try Self.cleanName(name), kind: kind)
        categories.append(category)
        return category
    }

    /// Sets the budget period mode for a ledger. Pass nil for calendar months.
    public mutating func setPayDay(_ payDay: Int?, ledgerId: String) throws {
        guard let index = ledgers.firstIndex(where: { $0.id == ledgerId }) else {
            throw LedgerBookError.notFound("帳本")
        }
        if let day = payDay, !(1...31).contains(day) {
            throw LedgerBookError.invalidPayDay(day)
        }
        ledgers[index].payDay = payDay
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
        try requireLedger(ledgerId)
        _ = try requireAccount(accountId, ledgerId: ledgerId)
        let category = try requireCategory(categoryId, ledgerId: ledgerId)
        guard category.kind == kind else {
            throw LedgerBookError.kindMismatch(category: category.kind, transaction: kind)
        }
        guard CivilDate(dayKey: dayKey) != nil else { throw LedgerBookError.invalidDay(dayKey) }

        let magnitude = try Minor.assertPositive(try MoneyScale.minor(fromMajor: amountMajor).asDouble)
        guard magnitude <= Self.maxAmountMinor else { throw LedgerBookError.amountTooLarge }
        let signed = try Posting.signedIncomeExpense(
            type: kind.rawValue, amountMinor: Double(magnitude)
        )
        let tx = Transaction(
            id: id, ledgerId: ledgerId, accountId: accountId, categoryId: categoryId,
            kind: kind, amountMinor: signed, dayKey: dayKey, note: note
        )
        transactions.append(tx)
        return tx
    }

    public mutating func deleteTransaction(id: String) throws {
        guard let index = transactions.firstIndex(where: { $0.id == id }) else {
            throw LedgerBookError.notFound("交易")
        }
        transactions.remove(at: index)
    }

    // MARK: - Queries

    /// Account balance = opening + all its transactions.
    public func balance(accountId: String) -> MinorAmount? {
        guard let account = accounts.first(where: { $0.id == accountId }) else { return nil }
        return transactions
            .filter { $0.accountId == accountId }
            .reduce(account.openingMinor) { saturatingAdd($0, $1.amountMinor) }
    }

    public func transactions(ledgerId: String, in range: DayRange) -> [Transaction] {
        // Newest day first; within a day, the most recently added first (array order is insertion order).
        transactions
            .enumerated()
            .filter { $0.element.ledgerId == ledgerId && range.contains($0.element.dayKey) }
            .sorted { ($0.element.dayKey, $0.offset) > ($1.element.dayKey, $1.offset) }
            .map(\.element)
    }

    public func summary(ledgerId: String, in range: DayRange) -> PeriodSummary {
        var income: MinorAmount = 0
        var expense: MinorAmount = 0
        for tx in transactions where tx.ledgerId == ledgerId && range.contains(tx.dayKey) {
            if tx.amountMinor >= 0 {
                income = saturatingAdd(income, tx.amountMinor)
            } else {
                expense = saturatingAdd(expense, tx.amountMinor == .min ? .max : -tx.amountMinor)
            }
        }
        return PeriodSummary(incomeMinor: income, expenseMinor: expense)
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
