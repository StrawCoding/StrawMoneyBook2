import Foundation

/// Lines fetched from the bank and the e-invoice platform that wait for the user to book or discard them.
public struct PendingImports: Codable, Equatable {
    public struct BankLine: Codable, Equatable, Identifiable {
        public let row: BankRow
        public let accountId: String
        public var id: String { row.id + "-" + accountId }
    }

    public private(set) var bank: [BankLine] = []
    public private(set) var invoices: [EInvoice] = []
    /// Bank lines the user threw away, so that the next fetch of the same days leaves them out.
    public private(set) var discarded: [String]?

    public init() {}

    public var count: Int { bank.count + invoices.count }

    /// Adds what was gathered while the kept list could not be read.
    public mutating func merge(_ other: PendingImports) {
        let gone = (discarded ?? []) + (other.discarded ?? []).filter { !(discarded ?? []).contains($0) }
        if !gone.isEmpty { discarded = Array(gone.suffix(500)) }
        let have = Set(bank.map(\.id)), numbers = Set(invoices.map(\.number))
        bank += other.bank.filter { !have.contains($0.id) }
        invoices += other.invoices.filter { !numbers.contains($0.number) }
        bank.removeAll { gone.contains($0.id) }
        invoices.removeAll { gone.contains("einvoice-" + $0.number) }
    }

    /// Reads the kept list; no file is an empty list. A file that cannot be decoded is renamed and
    /// kept (`setAside`). `items` is nil when the file is there but cannot be read or renamed: it
    /// must not be written over then.
    public static func load(from url: URL, now: Date = Date()) -> (items: PendingImports?, setAside: URL?) {
        guard FileManager.default.fileExists(atPath: url.path) else { return (PendingImports(), nil) }
        guard let data = try? Data(contentsOf: url) else { return (nil, nil) }
        if let items = try? JSONDecoder().decode(PendingImports.self, from: data) { return (items, nil) }
        let aside = url.appendingPathExtension("broken-\(Int(now.timeIntervalSince1970))")
        do { try FileManager.default.moveItem(at: url, to: aside) } catch { return (nil, nil) }
        return (PendingImports(), aside)
    }

    public func rows(accountId: String) -> [BankRow] { bank.filter { $0.accountId == accountId }.map(\.row) }

    /// Without what the user has thrown away; used before booking by itself.
    public func wanted(_ rows: [BankRow], accountId: String) -> [BankRow] {
        let gone = Set(discarded ?? [])
        return rows.filter { !gone.contains($0.id + "-" + accountId) }
    }

    public func wanted(_ invoices: [EInvoice]) -> [EInvoice] {
        let gone = Set(discarded ?? [])
        return invoices.filter { !gone.contains("einvoice-" + $0.number) }
    }

    /// Fetching the same days again adds nothing; what the book already has is left out.
    public mutating func add(_ rows: [BankRow], accountId: String, book: LedgerBook) {
        var all = self.rows(accountId: accountId)
        let have = Set(all.map(\.id))
        let gone = Set(discarded ?? [])
        // A later fetch that doubts a waiting line marks it.
        let marked = Set(rows.filter { $0.maybeRepeat == true }.map(\.id))
        for i in all.indices where marked.contains(all[i].id) { all[i].maybeRepeat = true }
        all += rows.filter { !have.contains($0.id) && !gone.contains($0.id + "-" + accountId) }
        bank.removeAll { $0.accountId == accountId }
        // Matched against the book as one set, so two equal payments stay two.
        bank += book.newBankRows(all, accountId: accountId).map { BankLine(row: $0, accountId: accountId) }
    }

    public mutating func add(_ found: [EInvoice], book: LedgerBook) {
        let have = Set(invoices.map(\.number))
        let gone = Set(discarded ?? [])
        invoices += found.filter {
            !have.contains($0.number) && !book.hasInvoice($0.number) && !gone.contains("einvoice-" + $0.number)
        }
    }

    /// Drops what has been booked since it was fetched.
    public mutating func prune(book: LedgerBook) {
        for accountId in Set(bank.map(\.accountId)) { add([], accountId: accountId, book: book) }
        invoices.removeAll { book.hasInvoice($0.number) }
    }

    public mutating func discard(bank ids: Set<String>, invoices numbers: Set<String>) {
        bank.removeAll { ids.contains($0.id) }
        let thrown = ids.sorted() + numbers.sorted().map { "einvoice-" + $0 }
        if !thrown.isEmpty { discarded = Array(((discarded ?? []) + thrown).suffix(500)) }
        invoices.removeAll { numbers.contains($0.number) }
    }
}
