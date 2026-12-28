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

    public func rows(accountId: String) -> [BankRow] { bank.filter { $0.accountId == accountId }.map(\.row) }

    /// Fetching the same days again adds nothing; what the book already has is left out.
    public mutating func add(_ rows: [BankRow], accountId: String, book: LedgerBook) {
        var all = self.rows(accountId: accountId)
        let have = Set(all.map(\.id))
        let gone = Set(discarded ?? [])
        all += rows.filter { !have.contains($0.id) && !gone.contains($0.id + "-" + accountId) }
        bank.removeAll { $0.accountId == accountId }
        // Matched against the book as one set, so two equal payments stay two.
        bank += book.newBankRows(all, accountId: accountId).map { BankLine(row: $0, accountId: accountId) }
    }

    public mutating func add(_ found: [EInvoice], book: LedgerBook) {
        let have = Set(invoices.map(\.number))
        invoices += found.filter { !have.contains($0.number) && !book.hasInvoice($0.number) }
    }

    /// Drops what has been booked since it was fetched.
    public mutating func prune(book: LedgerBook) {
        for accountId in Set(bank.map(\.accountId)) { add([], accountId: accountId, book: book) }
        invoices.removeAll { book.hasInvoice($0.number) }
    }

    public mutating func discard(bank ids: Set<String>, invoices numbers: Set<String>) {
        bank.removeAll { ids.contains($0.id) }
        if !ids.isEmpty { discarded = Array(((discarded ?? []) + ids.sorted()).suffix(500)) }
        invoices.removeAll { numbers.contains($0.number) }
    }
}
