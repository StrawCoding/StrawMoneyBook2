import Foundation
import Combine
import StrawCore

/// App-layer owner of `LedgerBook`. Persists the whole book as one JSON file in Application Support.
@MainActor
final class BookStore: ObservableObject {
    @Published private(set) var book: LedgerBook
    @Published var activeLedgerId: String
    @Published var lastError: String? {
        didSet { if let lastError { AppLog.shared.write("錯誤：\(lastError)") } }
    }
    /// A success message shown as a popup over whatever screen is up.
    @Published var notice: String?
    let membership = Membership()
    private(set) lazy var cloud = CloudSync(store: self)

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
            loadFailure = L(error.localizedDescription)
            return
        }
        // First launch: nothing is written until the welcome steps finish.
        book = LedgerBook()
        activeLedgerId = ""
        loadFailure = nil
    }

    var needsSetup: Bool { book.ledgers.isEmpty }

    /// The first ledger and account, with SMB's default categories and add-on items.
    func completeSetup(ledger name: String, group: String, account: String, currency: String) -> Bool {
        var newId = ""
        let ok = mutate { book in
            let ledger = try book.addLedger(name: name)
            newId = ledger.id
            var profile = AccountProfile(name: account, group: group.isEmpty ? T("現金") : group)
            profile.currency = currency
            _ = try book.saveAccount(id: UUID().uuidString, ledgerId: ledger.id, profile: profile)
            book.seedDefaults(ledgerId: ledger.id)
            book.renameSeeded(ledgerId: ledger.id, L)
        }
        if ok { activeLedgerId = newId }
        return ok
    }

    /// Runs a mutation on a copy and commits it only after it has been saved.
    private func mutate(unlimited: Bool = false, _ change: (inout LedgerBook) throws -> Void) -> Bool {
        guard loadFailure == nil else { return false }
        var copy = book
        do {
            try change(&copy)
        } catch {
            lastError = L(error.localizedDescription)
            return false
        }
        if !unlimited && !membership.isMember, let feature = book.exceededLimit(by: copy) {
            lastError = L(feature.limitMessage) + T("。可到「設定 → 會員權益」升級。")
            return false
        }
        do {
            try LedgerFile.save(copy, to: fileURL)
        } catch {
            lastError = T("儲存失敗：\(L(error.localizedDescription))")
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

    func refreshDue() { runDue() }

    /// Records due subscriptions and automatic deposits; saves only when something changed.
    private func runDue() {
        guard loadFailure == nil else { return }
        var copy = book
        copy.upgradeDefaults()
        copy.runDue(today: today)
        guard copy != book else { return }
        do {
            try LedgerFile.save(copy, to: fileURL)
            book = copy
        } catch {
            lastError = T("儲存失敗：\(L(error.localizedDescription))")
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
    func deleteJar(id: String) -> Bool { mutate { try $0.deleteJar(id: id) } }
    @discardableResult
    func saveJar(_ jar: SavingsJar, name: String, includeInAssets: Bool) -> Bool {
        let ok = mutate { try $0.saveJar(jar, name: name, includeInAssets: includeInAssets) }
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
        // What fell due before archiving is recorded first.
        refreshToday()
        return mutate { try $0.setArchived(archived, accountId: accountId, today: today) }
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
    func arrangeCategories(_ order: [(id: String, group: String)]) -> Bool {
        let ledgerId = activeLedgerId
        return mutate { $0.arrangeCategories(ledgerId: ledgerId, order) }
    }

    @discardableResult
    func renameCategoryGroup(kind: CategoryKind, from old: String, to new: String) -> Bool {
        let ledgerId = activeLedgerId
        return mutate { $0.renameCategoryGroup(ledgerId: ledgerId, kind: kind, from: old, to: new) }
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
        let today = self.today
        return mutate {
            if let id, $0.isInClosedStatement(transactionId: id, today: today) { throw Self.closedStatement }
            _ = try $0.saveTransaction(id: id ?? UUID().uuidString, ledgerId: ledgerId, kind: kind,
                                       accountId: accountId, peerAccountId: peerAccountId, categoryId: categoryId,
                                       amountMajor: amountMajor, dayKey: dayKey, extras: extras)
        }
    }

    @discardableResult
    func deleteTransaction(id: String) -> Bool {
        let today = self.today
        return mutate {
            if $0.isInClosedStatement(transactionId: id, today: today) { throw Self.closedStatement }
            try $0.deleteTransaction(id: id)
        }
    }

    private static var closedStatement: StrawCoreError { StrawCoreError("已結帳的信用卡交易不可修改或刪除") }

    func setPayDay(_ day: Int?) -> Bool {
        let ledgerId = activeLedgerId
        let today = self.today
        return mutate { try $0.setPayDay(day, ledgerId: ledgerId, today: today) }
    }

    func clearError() { lastError = nil }

    var activePayDay: Int? { book.ledgers.first { $0.id == activeLedgerId }?.payDay }

    @discardableResult
    func periodKeys(after periodKey: String, count: Int) -> [String] {
        // Calendar keys are "YYYY-MM"; pay-cycle keys carry the start date.
        let digits = periodKey.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard count > 0, digits.count >= 2,
              let day = CivilDate(dayKey: String(format: "%04d-%02d-%02d", digits[0], digits[1],
                                                 digits.count > 2 ? digits[2] : 1)) else { return [] }
        return LedgerBook.periodKeys(after: day, count: count, payDay: activePayDay)
    }

    func saveBudgetItem(_ item: BudgetItem, alsoIn periodKeys: [String] = []) -> Bool {
        mutate { try $0.saveBudgetItem(item, alsoIn: periodKeys) }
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

    /// Runs a command on the book, then books anything that became due.
    @discardableResult
    func run(_ change: (inout LedgerBook) throws -> Void) -> Bool {
        let ok = mutate(change)
        if ok { runDue() }
        return ok
    }


    @discardableResult
    func addLedger(name: String) -> Bool {
        var newId = ""
        let ok = mutate { book in
            let ledger = try book.addLedger(name: name)
            newId = ledger.id
            _ = try book.addAccount(ledgerId: ledger.id, name: T("現金"))
            book.seedDefaults(ledgerId: ledger.id)
            book.renameSeeded(ledgerId: ledger.id, L)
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
        let today = self.today
        return mutate { book in
            let open = ids.filter { !book.isInClosedStatement(transactionId: $0, today: today) }
            skipped = ids.count - open.count + book.deleteTransactions(ids: open)
        } ? skipped : nil
    }

    func recategorize(_ ids: Set<String>, to categoryId: String) -> Int? {
        var skipped = 0
        let today = self.today
        return mutate { book in
            let open = ids.filter { !book.isInClosedStatement(transactionId: $0, today: today) }
            skipped = ids.count - open.count
            skipped += try book.recategorize(ids: open, categoryId: categoryId)
        } ? skipped : nil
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
    func saveAddon(name: String, isMinus: Bool) -> Bool {
        let ledgerId = activeLedgerId
        return mutate { try $0.saveAddon(ledgerId: ledgerId, name: name, isMinus: isMinus) }
    }
    @discardableResult
    func deleteAddon(id: String) -> Bool { mutate { $0.deleteAddon(id: id) } }
    @discardableResult
    func saveRule(_ rule: AutoRule) -> Bool { mutate { try $0.saveRule(rule) } }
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

    /// Merged contents from iCloud; never limited, since sync is a member feature.
    func applySync(_ items: SyncItems, ledgerId: String, joinSides: Bool) -> Bool {
        guard items != book.syncItems(ledgerId: ledgerId) else { return true }
        let ok = mutate(unlimited: true) { $0.applySync(items, ledgerId: ledgerId, joinSides: joinSides, learn: Automation.learn) }
        if ok && !book.ledgers.contains(where: { $0.id == activeLedgerId }) { activeLedgerId = book.ledgers.first?.id ?? "" }
        return ok
    }

    func backupData() -> Data? { try? JSONEncoder().encode(book) }

    /// Replaces the book with a full backup. The old file is kept beside it.
    /// Deletes the ledger files and starts over, as on a fresh install.
    func resetBook() {
        try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent())
        book = LedgerBook()
        activeLedgerId = ""
    }

    func restore(_ data: Data) -> Bool {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("restore-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: temp) }
        do {
            try data.write(to: temp)
            guard let restored = try LedgerFile.load(from: temp) else { return false }
            try LedgerFile.save(book, to: fileURL.deletingLastPathComponent().appendingPathComponent("before-restore.json"))
            cloud.disableAll()
            try LedgerFile.save(restored, to: fileURL)
            book = restored
            activeLedgerId = restored.ledgers.first?.id ?? ""
            cloud.forget(keeping: Set(restored.ledgers.map(\.id)))
            BankPortal.forgetProgress()
            InvoicePortal.forgetProgress()
            runDue()
            notice = T("備份還原成功")
            return true
        } catch {
            lastError = T("還原失敗：\(L(error.localizedDescription))")
            return false
        }
    }

    func importSMB(_ data: Data) -> ImportReport? {
        var report: ImportReport?
        // Moving over from SMB into an empty book is never limited; adding another book on top is.
        guard mutate(unlimited: book.transactions.isEmpty, { report = try $0.importSMBBackup(data) }) else { return nil }
        if activeLedgerId.isEmpty { activeLedgerId = book.ledgers.first?.id ?? "" }
        return report
    }

    func importCSV(_ text: String) -> ImportReport? {
        var report: ImportReport?
        let ledgerId = activeLedgerId
        return mutate { report = try $0.importCSV(text, ledgerId: ledgerId) } ? report : nil
    }

    /// What a repair import would put back, without changing anything.
    func previewRepair(_ data: Data, csv: Bool) throws -> RepairReport {
        var copy = book
        return try Self.repair(&copy, data, csv: csv, ledgerId: activeLedgerId)
    }

    func repairImport(_ data: Data, csv: Bool) -> Bool {
        let ledgerId = activeLedgerId
        do { try LedgerFile.save(book, to: beforeRepairURL) } catch {
            lastError = T("儲存失敗：\(L(error.localizedDescription))")
            return false
        }
        return mutate(unlimited: true) { _ = try Self.repair(&$0, data, csv: csv, ledgerId: ledgerId) }
    }

    private var beforeRepairURL: URL { fileURL.deletingLastPathComponent().appendingPathComponent("before-repair.json") }

    var canUndoRepair: Bool { FileManager.default.fileExists(atPath: beforeRepairURL.path) }

    /// Puts back the book as it was before the last repair import.
    func undoRepair() -> Bool {
        guard let data = try? Data(contentsOf: beforeRepairURL), restore(data) else { return false }
        try? FileManager.default.removeItem(at: beforeRepairURL)
        notice = T("已復原到修復匯入前")
        return true
    }

    private static func repair(_ book: inout LedgerBook, _ data: Data, csv: Bool, ledgerId: String) throws -> RepairReport {
        guard csv else { return try book.repairSMBBackup(data, into: ledgerId) }
        guard let text = String(data: data, encoding: .utf8) else { throw StrawCoreError("CSV 需為 UTF-8 編碼") }
        return try book.repairCSV(text, ledgerId: ledgerId)
    }

    /// Writes the ticked AI audit changes, keeping the book from before for undo.
    func applyAudit(_ plan: AuditPlan, picked: Set<Int>) -> Bool {
        // No way back, no change.
        // Kept aside until the change is in, so a failed try does not cost the earlier way back.
        let kept = beforeAuditURL.appendingPathExtension("new")
        defer { try? FileManager.default.removeItem(at: kept) }
        do { try LedgerFile.save(book, to: kept) } catch {
            lastError = T("儲存失敗：\(L(error.localizedDescription))")
            return false
        }
        let today = self.today
        guard mutate({ try $0.applyAudit(plan, picked: picked, today: today) }) else { return false }
        do {
            if FileManager.default.fileExists(atPath: beforeAuditURL.path) {
                _ = try FileManager.default.replaceItemAt(beforeAuditURL, withItemAt: kept)
            } else {
                try FileManager.default.moveItem(at: kept, to: beforeAuditURL)
            }
        } catch {
            AppLog.shared.write("查帳前備份無法儲存：\(error.localizedDescription)")
        }
        if book.ledgers.contains(where: { $0.id == plan.session.ledgerId }) { activeLedgerId = plan.session.ledgerId }
        return true
    }

    private var beforeAuditURL: URL { fileURL.deletingLastPathComponent().appendingPathComponent("before-audit.json") }

    var canUndoAudit: Bool { FileManager.default.fileExists(atPath: beforeAuditURL.path) }

    func undoAudit() -> Bool {
        guard let data = try? Data(contentsOf: beforeAuditURL), restore(data) else { return false }
        try? FileManager.default.removeItem(at: beforeAuditURL)
        notice = T("已復原到套用查帳前")
        return true
    }

    func takeError() -> String {
        defer { clearError() }
        return lastError ?? T("操作失敗")
    }

    // MARK: - Queries used by views

    var loans: [Loan] { (book.loans ?? []).filter { $0.ledgerId == activeLedgerId } }
    var claims: [ClaimSheet] { (book.claims ?? []).filter { $0.ledgerId == activeLedgerId } }
    var holdings: [Holding] { (book.holdings ?? []).filter { $0.ledgerId == activeLedgerId } }
    /// Row title: entries without a category show their note.
    func title(of tx: StrawCore.Transaction) -> String {
        if tx.kind == .transfer { return T("轉帳") }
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
    func dailyBudget(on day: CivilDate) -> DailyBudget.DayMetrics {
        book.dailyBudget(ledgerId: activeLedgerId, periodKey: budgetPeriod(containing: day).key, day: day)
    }
    var todayBudget: DailyBudget.DayMetrics {
        book.dailyBudget(ledgerId: activeLedgerId, periodKey: budgetPeriod(containing: today).key, day: today)
    }
    func breakdown(kind: CategoryKind, range: DayRange) -> (total: MinorAmount, shares: [CategoryShare]) {
        book.breakdown(ledgerId: activeLedgerId, kind: kind, range: range)
    }

    var activeAccounts: [Account] { book.orderedAccounts(ledgerId: activeLedgerId).filter { !$0.isArchived } }
    var archivedAccounts: [Account] { book.accounts(ledgerId: activeLedgerId).filter { $0.isArchived && $0.deleted != true } }
    var assetSummary: AssetSummary { book.assetSummary(ledgerId: activeLedgerId) }
    func categories(kind: CategoryKind) -> [LedgerCategory] {
        book.categories(ledgerId: activeLedgerId, kind: kind).filter { !$0.isArchived }
    }
    func archivedCategories(kind: CategoryKind) -> [LedgerCategory] {
        book.categories(ledgerId: activeLedgerId, kind: kind).filter { $0.isArchived && $0.deleted != true }
    }
    func search(_ keyword: String, from: CivilDate?, to: CivilDate?) -> [StrawCore.Transaction] {
        book.search(ledgerId: activeLedgerId, keyword: keyword, from: from, to: to)
    }
    func summary(in range: DayRange) -> PeriodSummary { book.summary(ledgerId: activeLedgerId, in: range) }
    func transactions(in range: DayRange) -> [StrawCore.Transaction] { book.transactions(ledgerId: activeLedgerId, in: range) }
    func balance(of account: Account) -> MinorAmount { book.balance(accountId: account.id) ?? account.openingMinor }
    func name(ofCategory id: String) -> String {
        if id.hasPrefix(addonSharePrefix) { return String(id.dropFirst(addonSharePrefix.count)) }
        return book.categories.first { $0.id == id }?.name ?? T("未分類")
    }
    var activeLedgerName: String { book.ledgers.first { $0.id == activeLedgerId }?.name ?? "" }
    func icon(ofCategory id: String) -> String {
        id.hasPrefix(addonSharePrefix) ? "fa-receipt" : book.categories.first { $0.id == id }?.icon ?? "tag.fill"
    }
    func name(ofAccount id: String) -> String { book.accounts.first { $0.id == id }?.name ?? "" }
    /// The account under a transaction's amount; both sides for a transfer.
    func accountLabel(of tx: StrawCore.Transaction) -> String {
        tx.kind == .transfer
            ? "\(name(ofAccount: tx.accountId)) → \(name(ofAccount: tx.peerAccountId ?? ""))"
            : name(ofAccount: tx.accountId)
    }
}

/// Kept outside the @MainActor class so it can serve as a default argument.
func defaultLedgerFileURL() -> URL {
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return base.appendingPathComponent("StrawMoneyBook2", isDirectory: true)
        .appendingPathComponent("ledger.json")
}
