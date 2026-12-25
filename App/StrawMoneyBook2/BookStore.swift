import Foundation
import Combine
import StrawCore

/// App-layer owner of `LedgerBook`. Persists the whole book as one JSON file in Application Support.
@MainActor
final class BookStore: ObservableObject {
    @Published private(set) var book: LedgerBook
    @Published var activeLedgerId: String
    @Published var lastError: String?

    private let fileURL: URL

    init(fileURL: URL = defaultLedgerFileURL()) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           let loaded = try? JSONDecoder().decode(LedgerBook.self, from: data),
           let first = loaded.ledgers.first {
            book = loaded
            activeLedgerId = first.id
        } else {
            var fresh = LedgerBook()
            let ledger = try! fresh.addLedger(name: "個人")
            _ = try! fresh.addAccount(ledgerId: ledger.id, name: "現金")
            _ = try! fresh.addCategory(ledgerId: ledger.id, name: "餐飲", kind: .expense)
            _ = try! fresh.addCategory(ledgerId: ledger.id, name: "交通", kind: .expense)
            _ = try! fresh.addCategory(ledgerId: ledger.id, name: "薪水", kind: .income)
            book = fresh
            activeLedgerId = ledger.id
            save()
        }
    }


    private func save() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(book).write(to: fileURL, options: .atomic)
        } catch {
            lastError = "儲存失敗：\(error.localizedDescription)"
        }
    }

    /// Runs a mutation on a copy and only commits (and saves) when it succeeds.
    private func mutate(_ change: (inout LedgerBook) throws -> Void) -> Bool {
        var copy = book
        do {
            try change(&copy)
            book = copy
            save()
            return true
        } catch {
            lastError = (error as? LedgerBookError)?.description ?? error.localizedDescription
            return false
        }
    }

    // MARK: - Commands used by views

    @discardableResult
    func addAccount(name: String) -> Bool {
        let ledgerId = activeLedgerId
        return mutate { _ = try $0.addAccount(ledgerId: ledgerId, name: name) }
    }

    @discardableResult
    func addCategory(name: String, kind: CategoryKind) -> Bool {
        let ledgerId = activeLedgerId
        return mutate { _ = try $0.addCategory(ledgerId: ledgerId, name: name, kind: kind) }
    }

    @discardableResult
    func addTransaction(accountId: String, categoryId: String, kind: CategoryKind,
                        amountMajor: Double, dayKey: String, note: String) -> Bool {
        let ledgerId = activeLedgerId
        return mutate {
            _ = try $0.addTransaction(ledgerId: ledgerId, accountId: accountId, categoryId: categoryId,
                                      kind: kind, amountMajor: amountMajor, dayKey: dayKey, note: note)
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

    /// Budget period containing today. Computed on every call so it rolls over at midnight and month end.
    func currentPeriod(now: Date = Date()) -> DayRange {
        let today = CivilDate(dayKey: DayKeys.key(for: now)) ?? CivilDate(year: 1970, month: 1, day: 1)
        return book.period(ledgerId: activeLedgerId, containing: today) ?? DayKeys.currentMonthRange()
    }

    var activePayDay: Int? { book.ledgers.first { $0.id == activeLedgerId }?.payDay }

    // MARK: - Queries used by views

    var activeAccounts: [Account] { book.accounts(ledgerId: activeLedgerId) }
    func categories(kind: CategoryKind) -> [LedgerCategory] { book.categories(ledgerId: activeLedgerId, kind: kind) }
    func summary(in range: DayRange) -> PeriodSummary { book.summary(ledgerId: activeLedgerId, in: range) }
    func transactions(in range: DayRange) -> [Transaction] { book.transactions(ledgerId: activeLedgerId, in: range) }
    func balance(of account: Account) -> MinorAmount { book.balance(accountId: account.id) ?? account.openingMinor }
    func name(ofCategory id: String) -> String { book.categories.first { $0.id == id }?.name ?? "未分類" }
    func name(ofAccount id: String) -> String { book.accounts.first { $0.id == id }?.name ?? "" }
}

/// Kept outside the @MainActor class so it can serve as a default argument.
func defaultLedgerFileURL() -> URL {
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return base.appendingPathComponent("StrawMoneyBook2", isDirectory: true)
        .appendingPathComponent("ledger.json")
}
