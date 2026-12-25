import Foundation
import Combine
import StrawCore

/// App-layer owner of `LedgerBook`. Persists the whole book as one JSON file in Application Support.
@MainActor
final class BookStore: ObservableObject {
    @Published private(set) var book: LedgerBook
    @Published var activeLedgerId: String
    @Published var lastError: String?

    /// Set when an existing file could not be loaded. Nothing is written while this is set.
    let loadFailure: String?
    /// Drives the current budget period; refreshed on foreground and at midnight.
    @Published private(set) var today: CivilDate

    private let fileURL: URL

    init(fileURL: URL = defaultLedgerFileURL()) {
        self.fileURL = fileURL
        today = BookStore.civilDate(Date())
        defer { runDue() }
        do {
            if let loaded = try LedgerFile.load(from: fileURL), let first = loaded.ledgers.first {
                book = loaded
                activeLedgerId = first.id
                loadFailure = nil
                return
            }
        } catch {
            book = LedgerBook()
            activeLedgerId = ""
            loadFailure = error.localizedDescription
            return
        }
        var fresh = LedgerBook()
        let ledger = try! fresh.addLedger(name: "個人")
        _ = try! fresh.addAccount(ledgerId: ledger.id, name: "現金")
        for seed in BookStore.seedCategories {
            _ = try! fresh.saveCategory(ledgerId: ledger.id, profile: CategoryProfile(
                name: seed.0, kind: seed.1, group: BookStore.seedGroup(seed.0, seed.1), icon: seed.2))
        }
        book = fresh
        activeLedgerId = ledger.id
        loadFailure = nil
        do { try LedgerFile.save(fresh, to: fileURL) }
        catch { lastError = "儲存失敗：\(error.localizedDescription)" }
    }

    /// SMB `seed.service.js` zh-TW defaults, with SF Symbols standing in for the Font Awesome icons.
    private static let seedCategories: [(String, CategoryKind, String)] = [
        ("飲食", .expense, "fork.knife"), ("早餐", .expense, "cup.and.saucer.fill"),
        ("午餐", .expense, "takeoutbag.and.cup.and.straw.fill"), ("晚餐", .expense, "fork.knife.circle"),
        ("文具", .expense, "pencil"), ("書本", .expense, "book.fill"), ("學費", .expense, "graduationcap.fill"),
        ("購物", .expense, "cart.fill"), ("娛樂", .expense, "gamecontroller.fill"),
        ("生活用品", .expense, "lightbulb.fill"), ("電子工具", .expense, "laptopcomputer"),
        ("交通", .expense, "tram.fill"), ("醫療", .expense, "cross.case.fill"), ("請客", .expense, "person.2.fill"),
        ("薪資", .income, "dollarsign.circle.fill"), ("零用錢", .income, "banknote.fill"),
    ]

    private static func seedGroup(_ name: String, _ kind: CategoryKind) -> String {
        if kind == .income { return "收入" }
        if ["飲食", "早餐", "午餐", "晚餐"].contains(name) { return "飲食" }
        if ["文具", "書本", "學費"].contains(name) { return "教育" }
        if ["購物", "娛樂", "生活用品", "電子工具"].contains(name) { return "購物" }
        return "其他"
    }

    /// Runs a mutation on a copy and commits it only after it has been saved.
    private func mutate(_ change: (inout LedgerBook) throws -> Void) -> Bool {
        guard loadFailure == nil else { return false }
        var copy = book
        do {
            try change(&copy)
        } catch {
            lastError = error.localizedDescription
            return false
        }
        do {
            try LedgerFile.save(copy, to: fileURL)
        } catch {
            lastError = "儲存失敗：\(error.localizedDescription)"
            return false
        }
        book = copy
        return true
    }

    func refreshToday() {
        let now = BookStore.civilDate(Date())
        if now != today { today = now }
        runDue()
    }

    private static func civilDate(_ date: Date) -> CivilDate {
        CivilDate(dayKey: DayKeys.key(for: date)) ?? CivilDate(year: 1970, month: 1, day: 1)
    }

    /// Records due subscriptions and automatic deposits; saves only when something changed.
    private func runDue() {
        guard loadFailure == nil else { return }
        var copy = book
        copy.runDue(today: today)
        guard copy != book else { return }
        do {
            try LedgerFile.save(copy, to: fileURL)
            book = copy
        } catch {
            lastError = "儲存失敗：\(error.localizedDescription)"
        }
    }

    // MARK: - Commands used by views

    @discardableResult
    func saveSubscription(_ sub: Subscription) -> Bool {
        let ok = mutate { try $0.saveSubscription(sub) }
        if ok { runDue() }
        return ok
    }

    @discardableResult
    func deleteSubscription(id: String) -> Bool {
        mutate { $0.deleteSubscription(id: id) }
    }

    @discardableResult
    func saveJar(_ jar: SavingsJar, name: String) -> Bool {
        let ok = mutate { try $0.saveJar(jar, name: name) }
        if ok { runDue() }
        return ok
    }

    @discardableResult
    func addAccount(name: String) -> Bool {
        let ledgerId = activeLedgerId
        return mutate { _ = try $0.addAccount(ledgerId: ledgerId, name: name) }
    }

    @discardableResult
    func saveAccount(id: String?, profile: AccountProfile) -> Bool {
        let ledgerId = activeLedgerId
        return mutate {
            _ = try $0.saveAccount(id: id ?? UUID().uuidString, ledgerId: ledgerId, profile: profile)
        }
    }

    @discardableResult
    func setArchived(_ archived: Bool, accountId: String) -> Bool {
        mutate { try $0.setArchived(archived, accountId: accountId) }
    }

    @discardableResult
    func saveCategory(id: String?, profile: CategoryProfile) -> Bool {
        let ledgerId = activeLedgerId
        return mutate {
            _ = try $0.saveCategory(id: id ?? UUID().uuidString, ledgerId: ledgerId, profile: profile)
        }
    }

    @discardableResult
    func setArchived(_ archived: Bool, categoryId: String) -> Bool {
        mutate { try $0.setArchived(archived, categoryId: categoryId) }
    }

    @discardableResult
    func addCategory(name: String, kind: CategoryKind) -> Bool {
        let ledgerId = activeLedgerId
        return mutate { _ = try $0.addCategory(ledgerId: ledgerId, name: name, kind: kind) }
    }

    @discardableResult
    func saveTransaction(id: String?, kind: TransactionKind, accountId: String, peerAccountId: String?,
                         categoryId: String, amountMajor: Double, dayKey: String, extras: TransactionExtras) -> Bool {
        let ledgerId = activeLedgerId
        return mutate {
            _ = try $0.saveTransaction(id: id ?? UUID().uuidString, ledgerId: ledgerId, kind: kind,
                                       accountId: accountId, peerAccountId: peerAccountId, categoryId: categoryId,
                                       amountMajor: amountMajor, dayKey: dayKey, extras: extras)
        }
    }

    @discardableResult
    func deleteTransaction(id: String) -> Bool {
        mutate { try $0.deleteTransaction(id: id) }
    }

    func setPayDay(_ day: Int?) -> Bool {
        let ledgerId = activeLedgerId
        return mutate { try $0.setPayDay(day, ledgerId: ledgerId) }
    }

    func clearError() { lastError = nil }

    var activePayDay: Int? { book.ledgers.first { $0.id == activeLedgerId }?.payDay }

    @discardableResult
    func saveBudgetItem(_ item: BudgetItem) -> Bool {
        mutate { try $0.saveBudgetItem(item) }
    }

    @discardableResult
    func deleteBudgetItem(id: String) -> Bool {
        mutate { $0.deleteBudgetItem(id: id) }
    }

    @discardableResult
    func copyBudget(from source: String, to target: String) -> Bool {
        let ledgerId = activeLedgerId
        return mutate { _ = $0.copyBudget(ledgerId: ledgerId, from: source, to: target) }
    }

    @discardableResult
    func addLoan(counterparty: String, isLend: Bool, amount: MinorAmount, day: String, accountId: String, note: String) -> Bool {
        let ledgerId = activeLedgerId
        return mutate { try $0.addLoan(ledgerId: ledgerId, counterparty: counterparty, isLend: isLend,
                                       principalMinor: amount, dayKey: day, accountId: accountId, note: note) }
    }
    @discardableResult
    func repayLoan(id: String, principal: MinorAmount, interest: MinorAmount, day: String, accountId: String) -> Bool {
        mutate { try $0.repayLoan(loanId: id, principalMinor: principal, interestMinor: interest, dayKey: day, accountId: accountId) }
    }
    @discardableResult
    func deleteLoan(id: String) -> Bool { mutate { $0.deleteLoan(id: id) } }
    @discardableResult
    func createClaim(title: String, transactionIds: [String]) -> Bool {
        let ledgerId = activeLedgerId, day = today.description
        return mutate { try $0.createClaim(ledgerId: ledgerId, title: title, transactionIds: transactionIds, day: day) }
    }
    @discardableResult
    func payClaim(id: String, accountId: String, day: String) -> Bool {
        mutate { try $0.payClaim(id: id, accountId: accountId, day: day) }
    }
    @discardableResult
    func deleteClaim(id: String) -> Bool { mutate { $0.deleteClaim(id: id) } }
    @discardableResult
    func addHolding(symbol: String, name: String) -> Bool {
        let ledgerId = activeLedgerId
        return mutate { try $0.addHolding(ledgerId: ledgerId, symbol: symbol, name: name) }
    }
    @discardableResult
    func trade(holdingId: String, isBuy: Bool, quantity: Double, price: Double, fee: MinorAmount,
               day: String, accountId: String) -> Bool {
        mutate { try $0.trade(holdingId: holdingId, isBuy: isBuy, quantity: quantity, priceMajor: price,
                              feeMinor: fee, dayKey: day, accountId: accountId) }
    }
    @discardableResult
    func setPrice(holdingId: String, price: Double) -> Bool {
        let day = today.description
        return mutate { try $0.setPrice(holdingId: holdingId, priceMajor: price, day: day) }
    }
    @discardableResult
    func deleteHolding(id: String) -> Bool { mutate { $0.deleteHolding(id: id) } }

    @discardableResult
    func addLedger(name: String) -> Bool {
        var newId = ""
        let ok = mutate { book in
            let ledger = try book.addLedger(name: name)
            newId = ledger.id
            _ = try book.addAccount(ledgerId: ledger.id, name: "現金")
            for seed in BookStore.seedCategories {
                _ = try book.saveCategory(ledgerId: ledger.id, profile: CategoryProfile(
                    name: seed.0, kind: seed.1, group: BookStore.seedGroup(seed.0, seed.1), icon: seed.2))
            }
        }
        if ok { activeLedgerId = newId }
        return ok
    }

    @discardableResult
    func renameLedger(id: String, name: String) -> Bool {
        mutate { try $0.renameLedger(id: id, name: name) }
    }

    @discardableResult
    func deleteLedger(id: String) -> Bool {
        let ok = mutate { try $0.deleteLedger(id: id) }
        if ok && activeLedgerId == id { activeLedgerId = book.ledgers.first?.id ?? "" }
        return ok
    }

    func deleteTransactions(_ ids: Set<String>) -> Int? {
        var skipped = 0
        return mutate { skipped = $0.deleteTransactions(ids: ids) } ? skipped : nil
    }

    func recategorize(_ ids: Set<String>, to categoryId: String) -> Int? {
        var skipped = 0
        return mutate { skipped = try $0.recategorize(ids: ids, categoryId: categoryId) } ? skipped : nil
    }

    var cardDues: [(id: String, name: String, due: CivilDate, amount: String)] {
        book.accounts.filter { $0.accountKind == .credit && !$0.isArchived }.compactMap { account in
            guard let status = cardStatus(account.id), status.remainingMinor > 0, let due = status.dueDay else { return nil }
            return (account.id, account.name, due, MoneyFormat.text(status.remainingMinor))
        }
    }

    @discardableResult
    func setRate(currency: String, rate: Double) -> Bool { mutate { try $0.setRate(currency: currency, rate: rate) } }
    @discardableResult
    func saveBudgetPool(_ pool: BudgetPool) -> Bool { mutate { try $0.saveBudgetPool(pool) } }
    @discardableResult
    func deleteBudgetPool(id: String) -> Bool { mutate { $0.deleteBudgetPool(id: id) } }
    @discardableResult
    func saveAddon(name: String, amount: MinorAmount) -> Bool {
        let ledgerId = activeLedgerId
        return mutate { try $0.saveAddon(ledgerId: ledgerId, name: name, amountMinor: amount) }
    }
    @discardableResult
    func deleteAddon(id: String) -> Bool { mutate { $0.deleteAddon(id: id) } }
    @discardableResult
    func saveRule(keyword: String, categoryId: String, accountId: String?) -> Bool {
        let ledgerId = activeLedgerId
        return mutate { try $0.saveRule(ledgerId: ledgerId, keyword: keyword, categoryId: categoryId, accountId: accountId) }
    }
    @discardableResult
    func deleteRule(id: String) -> Bool { mutate { $0.deleteRule(id: id) } }

    var addons: [AddonTemplate] { (book.addons ?? []).filter { $0.ledgerId == activeLedgerId } }
    var rules: [AutoRule] { (book.autoRules ?? []).filter { $0.ledgerId == activeLedgerId } }
    /// Balance converted to TWD at the current rate, for totals.
    func baseBalance(of account: Account) -> MinorAmount {
        let value = balance(of: account)
        guard let rate = book.rate(of: account.currencyCode), rate != 1 else { return value }
        return (try? Minor.normalize(Double(value) * rate)) ?? value
    }
    /// "USD 10.00" for foreign accounts, plain for TWD.
    func money(_ minor: MinorAmount, accountId: String, signed: Bool = false) -> String {
        let code = book.accounts.first { $0.id == accountId }?.currencyCode ?? LedgerBook.baseCurrency
        let text = MoneyFormat.text(minor, signed: signed)
        return code == LedgerBook.baseCurrency ? text : "\(code) \(text)"
    }

    func backupData() -> Data? { try? JSONEncoder().encode(book) }

    /// Replaces the book with a full backup. The old file is kept beside it.
    func restore(_ data: Data) -> Bool {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("restore-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: temp) }
        do {
            try data.write(to: temp)
            guard let restored = try LedgerFile.load(from: temp) else { return false }
            try LedgerFile.save(book, to: fileURL.deletingLastPathComponent().appendingPathComponent("before-restore.json"))
            try LedgerFile.save(restored, to: fileURL)
            book = restored
            activeLedgerId = restored.ledgers.first?.id ?? ""
            runDue()
            return true
        } catch {
            lastError = "還原失敗：\(error.localizedDescription)"
            return false
        }
    }

    func importSMB(_ data: Data) -> ImportReport? {
        var report: ImportReport?
        return mutate { report = try $0.importSMBBackup(data) } ? report : nil
    }

    func importCSV(_ text: String) -> ImportReport? {
        var report: ImportReport?
        let ledgerId = activeLedgerId
        return mutate { report = try $0.importCSV(text, ledgerId: ledgerId) } ? report : nil
    }

    func takeError() -> String {
        defer { clearError() }
        return lastError ?? "操作失敗"
    }

    // MARK: - Queries used by views

    var loans: [Loan] { (book.loans ?? []).filter { $0.ledgerId == activeLedgerId } }
    var claims: [ClaimSheet] { (book.claims ?? []).filter { $0.ledgerId == activeLedgerId } }
    var holdings: [Holding] { (book.holdings ?? []).filter { $0.ledgerId == activeLedgerId } }
    /// Row title: entries without a category show their note.
    func title(of tx: StrawCore.Transaction) -> String {
        if tx.kind == .transfer { return "轉帳" }
        return tx.categoryId.isEmpty ? tx.note : name(ofCategory: tx.categoryId)
    }

    var subscriptions: [Subscription] { (book.subscriptions ?? []).filter { $0.ledgerId == activeLedgerId } }
    var jars: [SavingsJar] {
        let active = Set(activeAccounts.map(\.id))
        return (book.jars ?? []).filter { $0.ledgerId == activeLedgerId && active.contains($0.id) }
    }
    func balance(ofAccountId id: String) -> MinorAmount { book.balance(accountId: id) ?? 0 }
    func cardStatus(_ accountId: String) -> CardStatus? { book.cardStatus(accountId: accountId, today: today) }

    func budgetPeriod(containing day: CivilDate) -> (key: String, range: DayRange) {
        (LedgerBook.periodKey(containing: day, payDay: activePayDay),
         HomeFeed.range(.month, anchor: day, payDay: activePayDay))
    }
    func budgetOverview(containing day: CivilDate) -> BudgetOverview {
        let period = budgetPeriod(containing: day)
        return book.budgetOverview(ledgerId: activeLedgerId, periodKey: period.key, range: period.range)
    }
    var todayBudget: DailyBudget.DayMetrics {
        book.dailyBudget(ledgerId: activeLedgerId, periodKey: budgetPeriod(containing: today).key, day: today)
    }
    func breakdown(kind: CategoryKind, range: DayRange) -> (total: MinorAmount, shares: [CategoryShare]) {
        book.breakdown(ledgerId: activeLedgerId, kind: kind, range: range)
    }

    var activeAccounts: [Account] { book.accounts(ledgerId: activeLedgerId).filter { !$0.isArchived } }
    var archivedAccounts: [Account] { book.accounts(ledgerId: activeLedgerId).filter { $0.isArchived } }
    var assetSummary: AssetSummary { book.assetSummary(ledgerId: activeLedgerId) }
    func categories(kind: CategoryKind) -> [LedgerCategory] {
        book.categories(ledgerId: activeLedgerId, kind: kind).filter { !$0.isArchived }
    }
    func archivedCategories(kind: CategoryKind) -> [LedgerCategory] {
        book.categories(ledgerId: activeLedgerId, kind: kind).filter { $0.isArchived }
    }
    func search(_ keyword: String, from: CivilDate?, to: CivilDate?) -> [StrawCore.Transaction] {
        book.search(ledgerId: activeLedgerId, keyword: keyword, from: from, to: to)
    }
    func summary(in range: DayRange) -> PeriodSummary { book.summary(ledgerId: activeLedgerId, in: range) }
    func transactions(in range: DayRange) -> [StrawCore.Transaction] { book.transactions(ledgerId: activeLedgerId, in: range) }
    func balance(of account: Account) -> MinorAmount { book.balance(accountId: account.id) ?? account.openingMinor }
    func name(ofCategory id: String) -> String { book.categories.first { $0.id == id }?.name ?? "未分類" }
    var activeLedgerName: String { book.ledgers.first { $0.id == activeLedgerId }?.name ?? "" }
    func icon(ofCategory id: String) -> String { book.categories.first { $0.id == id }?.icon ?? "tag.fill" }
    func name(ofAccount id: String) -> String { book.accounts.first { $0.id == id }?.name ?? "" }
}

/// Kept outside the @MainActor class so it can serve as a default argument.
func defaultLedgerFileURL() -> URL {
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return base.appendingPathComponent("StrawMoneyBook2", isDirectory: true)
        .appendingPathComponent("ledger.json")
}
