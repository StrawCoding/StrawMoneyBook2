import Foundation

/// Lines fetched from the bank and the e-invoice platform that wait for the user to book or discard them.
public struct PendingImports: Codable, Equatable {
    public struct BankLine: Codable, Equatable, Identifiable {
        public let row: BankRow
        public let accountId: String
        public var id: String { row.id + "-" + accountId }

        public init(row: BankRow, accountId: String) { (self.row, self.accountId) = (row, accountId) }
    }

    public private(set) var bank: [BankLine] = []
    public private(set) var invoices: [EInvoice] = []
    /// Ids of the lines the user archived, so that the next fetch of the same days leaves them out.
    public private(set) var discarded: [String]?
    /// The archived lines themselves. Earlier versions kept only the ids; those lines join when a
    /// sync reads them again.
    public private(set) var archivedBank: [BankLine]?
    public private(set) var archivedInvoices: [EInvoice]?

    /// Lines the book seems to hold already. Not counted; the user can take one back (`force`).
    public private(set) var recordedBank: [RecordedBankLine]?
    public private(set) var recordedInvoices: [RecordedInvoice]?
    /// When each set-aside line was first set aside (a day key); "" once the user has cleared it.
    /// Keyed like `forced`.
    public private(set) var recordedSince: [String: String]?
    /// Line ids (bank) and "einvoice-<number>" that the user says are not in the book yet.
    public private(set) var forced: [String]?
    /// Entries booked by sync that the user has yet to look at.
    public private(set) var review: [String]?
    /// The ledger invoices would be booked into; only its entries count as their records.
    public var invoiceLedgerId: String?

    public init() {}

    /// Lines set aside because the book seems to hold them.
    public var excludedCount: Int { (recordedBank?.count ?? 0) + (recordedInvoices?.count ?? 0) }

    public var count: Int { bank.count + invoices.count }

    /// How long a set-aside line stays in view. It is still kept after that, so that a later fetch
    /// does not bring it up again and deleting the record it matched still returns it to the list.
    static let recordedDays = 7
    /// Several years of lines: what is archived is kept.
    static let archiveLimit = 20_000

    private func inView(_ id: String, today: String) -> Bool {
        guard let since = recordedSince?[id] else { return true }
        guard let from = CivilDate(dayKey: since)?.dayNumber, let now = CivilDate(dayKey: today)?.dayNumber else { return false }
        return now - from < Self.recordedDays
    }

    /// The set-aside lines still worth a look.
    public func recentRecorded(today: String) -> (bank: [RecordedBankLine], invoices: [RecordedInvoice]) {
        ((recordedBank ?? []).filter { inView($0.id, today: today) },
         (recordedInvoices ?? []).filter { inView("einvoice-" + $0.id, today: today) })
    }

    private var recordedKeys: [String] {
        (recordedBank ?? []).map(\.id) + (recordedInvoices ?? []).map { "einvoice-" + $0.id }
    }

    /// Dates the lines that are new to the set-aside ones and forgets those no longer among them.
    public mutating func stampRecorded(today: String) {
        let next = Dictionary(recordedKeys.map { ($0, recordedSince?[$0] ?? today) }, uniquingKeysWith: { a, _ in a })
        recordedSince = next.isEmpty ? nil : next
    }

    /// The user has looked: nothing set aside so far is shown again.
    public mutating func dismissRecorded(invoices: Bool) {
        var next = recordedSince ?? [:]
        for key in recordedKeys where key.hasPrefix("einvoice-") == invoices { next[key] = "" }
        recordedSince = next.isEmpty ? nil : next
    }

    /// Drops the waiting HuaNan lines from before the day the user chose. They are not marked as
    /// thrown away: choosing an earlier day brings them back with the next sync. What the user asked
    /// back line by line stays.
    public mutating func dropBank(before day: String) {
        let asked = Set(forced ?? [])
        func early(_ line: BankLine) -> Bool {
            line.row.id.hasPrefix("bank-hncb-") && line.row.dayKey < day && !asked.contains(line.id)
        }
        bank.removeAll(where: early)
        // What the user has archived from the set-aside lines stays with the archive.
        recordedBank = Self.list((recordedBank ?? []).filter { !early($0.line) || recordedSince?[$0.id] == "" }, limit: 1000)
    }

    /// Adds what was gathered while the kept list could not be read.
    public mutating func merge(_ other: PendingImports) {
        let gone = (discarded ?? []) + (other.discarded ?? []).filter { !(discarded ?? []).contains($0) }
        if !gone.isEmpty { discarded = Array(gone.suffix(Self.archiveLimit)) }
        archive(bank: other.archivedBank ?? [], invoices: other.archivedInvoices ?? [])
        let have = Set(bank.map(\.id)), numbers = Set(invoices.map(\.number))
        bank += other.bank.filter { !have.contains($0.id) }
        invoices += other.invoices.filter { !numbers.contains($0.number) }
        bank.removeAll { gone.contains($0.id) }
        invoices.removeAll { gone.contains("einvoice-" + $0.number) }
        let lines = Set(bank.map(\.id) + (recordedBank ?? []).map(\.id))
        recordedBank = Self.list((recordedBank ?? []) + (other.recordedBank ?? []).filter { !lines.contains($0.id) })
            .map { $0.filter { !gone.contains($0.id) } }
        let papers = Set(invoices.map(\.number) + (recordedInvoices ?? []).map(\.id))
        recordedInvoices = Self.list((recordedInvoices ?? []) + (other.recordedInvoices ?? []).filter { !papers.contains($0.id) })
            .map { $0.filter { !gone.contains("einvoice-" + $0.id) } }
        if let since = other.recordedSince { recordedSince = since.merging(recordedSince ?? [:]) { _, mine in mine } }
        forced = Self.list((forced ?? []) + (other.forced ?? []).filter { !(forced ?? []).contains($0) }, limit: Self.archiveLimit)
        review = Self.list((review ?? []) + (other.review ?? []).filter { !(review ?? []).contains($0) })
    }

    /// Keeps these with the archived lines. Only what is marked as archived stays there.
    private mutating func archive(bank lines: [BankLine], invoices list: [EInvoice]) {
        let gone = Set(discarded ?? [])
        let held = Set((archivedBank ?? []).map(\.id)), papers = Set((archivedInvoices ?? []).map(\.number))
        archivedBank = Self.list(((archivedBank ?? []) + lines.filter { !held.contains($0.id) }).filter { gone.contains($0.id) },
                                 limit: Self.archiveLimit)
        archivedInvoices = Self.list(((archivedInvoices ?? []) + list.filter { !papers.contains($0.number) })
            .filter { gone.contains("einvoice-" + $0.number) }, limit: Self.archiveLimit)
    }

    /// An empty list is left out of the file; the newest are kept.
    private static func list<T>(_ items: [T], limit: Int = 500) -> [T]? {
        items.isEmpty ? nil : Array(items.suffix(limit))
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

    /// Row ids of this account that the user took back from what was set aside.
    public func forcedRows(accountId: String) -> Set<String> {
        Set((forced ?? []).filter { $0.hasSuffix("-" + accountId) }.map { String($0.dropLast(accountId.count + 1)) })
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

    /// Fetching the same days again adds nothing; what the book already has is left out, and what it
    /// only seems to have is set aside.
    public mutating func add(_ rows: [BankRow], accountId: String, book: LedgerBook) {
        var all = self.rows(accountId: accountId)
        all += (recordedBank ?? []).filter { $0.line.accountId == accountId }.map(\.line.row)
        let have = Set(all.map(\.id))
        let gone = Set(discarded ?? [])
        archive(bank: rows.filter { !$0.isAccountAdvance }.map { BankLine(row: $0, accountId: accountId) }, invoices: [])
        // A later fetch that doubts a waiting line marks it.
        let marked = Set(rows.filter { $0.maybeRepeat == true }.map(\.id))
        for i in all.indices where marked.contains(all[i].id) { all[i].maybeRepeat = true }
        all += rows.filter { !have.contains($0.id) && !gone.contains($0.id + "-" + accountId) }
        all.sort { ($0.dayKey, $0.id) < ($1.dayKey, $1.id) }
        bank.removeAll { $0.accountId == accountId }
        var aside = (recordedBank ?? []).filter { $0.line.accountId != accountId }
        let mine = forcedRows(accountId: accountId)
        // Matched against the book as one set, so two equal payments stay two.
        let matched = book.matchBankRows(all, accountId: accountId, force: mine)
        let ledgerId = book.accounts.first { $0.id == accountId }?.ledgerId ?? ""
        let invoiced = book.invoiceRecords(of: matched.fresh.filter { !mine.contains($0.id) }, ledgerId: ledgerId,
                                           taken: Set(aside.map(\.match) + matched.recorded.map(\.match)))
        for row in matched.fresh where !row.isAccountAdvance {
            let line = BankLine(row: row, accountId: accountId)
            if let match = invoiced[row.id] { aside.append(RecordedBankLine(line: line, match: match)) } else { bank.append(line) }
        }
        aside += matched.recorded.filter { !$0.row.isAccountAdvance }.map { RecordedBankLine(line: BankLine(row: $0.row, accountId: accountId), match: $0.match) }
        // The cap drops the oldest days, whichever account they are in.
        recordedBank = Self.list(aside.sorted { ($0.line.row.dayKey, $0.id) < ($1.line.row.dayKey, $1.id) }, limit: 1000)
    }

    public mutating func add(_ found: [EInvoice], book: LedgerBook) {
        var all = invoices + (recordedInvoices ?? []).map(\.invoice)
        let have = Set(all.map(\.number))
        let gone = Set(discarded ?? [])
        archive(bank: [], invoices: found)
        var seen = have
        all += found.filter { seen.insert($0.number).inserted }
        var listed: Set<String> = []
        all.removeAll { !listed.insert($0.number).inserted }
        all.removeAll { book.hasInvoice($0.number) || gone.contains("einvoice-" + $0.number) }
        let mine = Set(forced ?? [])
        let matches = book.recordedInvoices(all.filter { !mine.contains("einvoice-" + $0.number) },
                                            ledgerId: invoiceLedgerId ?? "")
        all.sort { ($0.dayKey, $0.number) > ($1.dayKey, $1.number) }
        invoices = all.filter { matches[$0.number] == nil }
        recordedInvoices = Self.list(all.compactMap { invoice in
            matches[invoice.number].map { RecordedInvoice(invoice: invoice, match: $0) }
        }.reversed(), limit: 1000)
    }

    /// Drops what has been booked since it was fetched, and looks again at what was set aside.
    public mutating func prune(book: LedgerBook) {
        for accountId in Set(bank.map(\.accountId) + (recordedBank ?? []).map(\.line.accountId)).sorted() {
            add([], accountId: accountId, book: book)
        }
        add([], book: book)
        review = Self.list((review ?? []).filter { id in book.transactions.contains { $0.id == id } })
    }

    /// The user says these set-aside lines are not in the book: they wait like any other.
    public mutating func force(bank ids: Set<String>, invoices numbers: Set<String>, book: LedgerBook) {
        let added = ids.sorted() + numbers.sorted().map { "einvoice-" + $0 }
        forced = Self.list((forced ?? []).filter { !added.contains($0) } + added, limit: Self.archiveLimit)
        prune(book: book)
    }

    /// The user wants these lines after all: they wait like any other. Returns how many could not be
    /// put back, as the book holds them or something else stands for them; those stay archived.
    public mutating func takeBack(bank lines: [BankLine], invoices list: [EInvoice], book: LedgerBook) -> Int {
        let ids = lines.map(\.id) + list.map { "einvoice-" + $0.number }
        let asked = Set(ids)
        discarded = Self.list((discarded ?? []).filter { !asked.contains($0) }, limit: Self.archiveLimit)
        forced = Self.list((forced ?? []).filter { !asked.contains($0) } + ids, limit: Self.archiveLimit)
        archive(bank: [], invoices: [])
        for (accountId, group) in Dictionary(grouping: lines, by: \.accountId) {
            add(group.map(\.row), accountId: accountId, book: book)
        }
        if !list.isEmpty { add(list, book: book) }
        let waiting = Set(bank.map(\.id) + invoices.map { "einvoice-" + $0.number })
        let refused = asked.subtracting(waiting)
        guard !refused.isEmpty else { return 0 }
        forced = Self.list((forced ?? []).filter { !refused.contains($0) }, limit: Self.archiveLimit)
        discarded = Self.list((discarded ?? []) + ids.filter(refused.contains), limit: Self.archiveLimit)
        archive(bank: lines.filter { refused.contains($0.id) }, invoices: list.filter { refused.contains("einvoice-" + $0.number) })
        return refused.count
    }

    public mutating func queueReview(_ ids: [String], resolved: [String] = []) {
        let done = Set(resolved)
        let kept = (review ?? []).filter { !done.contains($0) }
        review = Self.list(kept + ids.filter { !kept.contains($0) }, limit: 1000)
    }

    public mutating func finishReview(_ ids: Set<String>) {
        review = Self.list((review ?? []).filter { !ids.contains($0) }, limit: 1000)
    }

    /// Takes back a `discard`.
    public mutating func restore(bank lines: [BankLine], invoices list: [EInvoice], book: LedgerBook) {
        let back = Set(lines.map(\.id) + list.map { "einvoice-" + $0.number })
        discarded = Self.list((discarded ?? []).filter { !back.contains($0) }, limit: Self.archiveLimit)
        archive(bank: [], invoices: [])
        for (accountId, group) in Dictionary(grouping: lines, by: \.accountId) {
            add(group.map(\.row), accountId: accountId, book: book)
        }
        add(list, book: book)
    }

    /// Archives the lines: out of the list and of later syncs, but kept (`takeBack`).
    public mutating func discard(bank ids: Set<String>, invoices numbers: Set<String>) {
        let lines = (bank + (recordedBank ?? []).map(\.line)).filter { ids.contains($0.id) }
        let papers = (invoices + (recordedInvoices ?? []).map(\.invoice)).filter { numbers.contains($0.number) }
        bank.removeAll { ids.contains($0.id) }
        recordedBank = Self.list((recordedBank ?? []).filter { !ids.contains($0.id) }, limit: 1000)
        recordedInvoices = Self.list((recordedInvoices ?? []).filter { !numbers.contains($0.id) }, limit: 1000)
        let thrown = ids.sorted() + numbers.sorted().map { "einvoice-" + $0 }
        if !thrown.isEmpty { discarded = Array(((discarded ?? []) + thrown).suffix(Self.archiveLimit)) }
        invoices.removeAll { numbers.contains($0.number) }
        archive(bank: lines, invoices: papers)
    }

    /// The set-aside lines no longer in view: cleared by the user, or there for a week.
    public func hiddenRecorded(today: String) -> (bank: [RecordedBankLine], invoices: [RecordedInvoice]) {
        ((recordedBank ?? []).filter { !inView($0.id, today: today) },
         (recordedInvoices ?? []).filter { !inView("einvoice-" + $0.id, today: today) })
    }
}
