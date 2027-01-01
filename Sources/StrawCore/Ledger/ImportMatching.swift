import Foundation

/// A waiting line the book seems to hold already: kept aside instead of being dropped.
public struct RecordedBankLine: Codable, Equatable, Identifiable {
    public let line: PendingImports.BankLine
    /// The entry it was taken for.
    public let match: String
    public var id: String { line.id }
}

public struct RecordedInvoice: Codable, Equatable, Identifiable {
    public let invoice: EInvoice
    public let match: String
    public var id: String { invoice.number }
}

/// What a sync booked by itself.
public struct AutoImportResult: Equatable {
    /// New entries.
    public var added = 0
    /// Invoices and bank lines that turned out to be one purchase.
    public var merged = 0
    /// Entries nothing could name a category for: the user is asked to look at them.
    public var review: [String] = []
    /// Entries that a merge has given a category since.
    public var resolved: [String] = []

    public init() {}
}

extension LedgerBook {
    /// How much each side says about the category of one purchase: the shop's name on the invoice
    /// tells far more than a bank line, which often only names the card.
    static let merchantWeight = 0.7, summaryWeight = 0.3
    /// What is booked without anyone looking asks for more than what only fills in a form.
    static let autoThreshold = 0.5

    // MARK: - One purchase, two sources

    /// The bank posts the day of the purchase or a few days after.
    private static func postedAfter(bank: String, invoice: String, latest: Int = 3) -> Int? {
        guard let b = CivilDate(dayKey: bank)?.dayNumber, let i = CivilDate(dayKey: invoice)?.dayNumber,
              (-1...latest).contains(b - i) else { return nil }
        return abs(b - i)
    }

    /// Only a card payment has an invoice; a withdrawal or a transfer of the same size does not.
    static func paysByCard(_ summary: String, isCardRecord: Bool? = nil) -> Bool {
        isCardRecord == true || summary.contains("簽帳扣") || BankRow.isCardText(summary)
    }

    /// Entries that already stand for an invoice besides their own line.
    private var holdingInvoice: Set<String> {
        Set((importLog ?? []).filter { $0.id.hasPrefix("einvoice-") }.compactMap(\.pairedWith))
    }

    /// Invoice entries a bank line may take over.
    private var freeInvoiceEntries: [Transaction] {
        transactions.filter { $0.kind == .expense && $0.id.hasPrefix("einvoice-") }
    }

    /// Bank entries paid by card that no invoice has been matched with.
    private var freeCardEntries: [Transaction] {
        let used = holdingInvoice
        return transactions.filter {
            $0.kind == .expense && $0.id.hasPrefix("bank-") && !used.contains($0.id) && Self.paysByCard($0.note)
        }
    }

    // MARK: - Already recorded

    /// Fresh card payments an invoice entry already records: row id → entry id, nearest days first.
    func invoiceRecords(of rows: [BankRow], ledgerId: String, taken: Set<String> = []) -> [String: String] {
        let entries = freeInvoiceEntries.filter { $0.ledgerId == ledgerId && !taken.contains($0.id) }
        var candidates: [(gap: Int, row: String, entry: String)] = []
        for row in rows where row.amountMinor < 0 && !row.isTopUp && Self.paysByCard(row.summary, isCardRecord: row.isCardRecord) {
            for entry in entries where entry.amountMinor == row.amountMinor {
                if let gap = Self.postedAfter(bank: row.dayKey, invoice: entry.dayKey) { candidates.append((gap, row.id, entry.id)) }
            }
        }
        var out: [String: String] = [:], used: Set<String> = []
        for c in candidates.sorted(by: { ($0.gap, $0.row, $0.entry) < ($1.gap, $1.row, $1.entry) })
        where out[c.row] == nil && !used.contains(c.entry) {
            out[c.row] = c.entry
            used.insert(c.entry)
        }
        return out
    }

    /// Invoices some entry already records, typed in by hand or booked from a card or bank:
    /// number → entry id. Each entry accounts for one invoice.
    public func recordedInvoices(_ invoices: [EInvoice], ledgerId: String = "", taken: Set<String> = []) -> [String: String] {
        let used = holdingInvoice.union(taken)
        var candidates: [(gap: Int, number: String, entry: String)] = []
        for tx in transactions where tx.kind == .expense && !tx.id.hasPrefix("einvoice-") && !tx.isLoanEntry && !used.contains(tx.id)
            && (ledgerId.isEmpty || tx.ledgerId == ledgerId) {
            guard let day = CivilDate(dayKey: tx.dayKey)?.dayNumber else { continue }
            let imported = tx.id.hasPrefix("bank-") || tx.id.hasPrefix("card-")
            // A bank line that is no card payment is only a hint (`doubtful`), never a record.
            if tx.id.hasPrefix("bank-") && !Self.paysByCard(tx.note) { continue }
            for invoice in invoices where tx.amountMinor == -MinorAmount(invoice.amount) * 100 {
                if imported {
                    // The bank books some card records up to a week late.
                    let latest = tx.id.hasPrefix("bank-") && BankRow.isCardText(tx.note) ? 8 : 3
                    if let gap = Self.postedAfter(bank: tx.dayKey, invoice: invoice.dayKey, latest: latest) {
                        candidates.append((gap, invoice.number, tx.id))
                    }
                } else if let other = CivilDate(dayKey: invoice.dayKey)?.dayNumber, abs(day - other) <= 1 {
                    candidates.append((abs(day - other), invoice.number, tx.id))
                }
            }
        }
        var out: [String: String] = [:], given: Set<String> = []
        for c in candidates.sorted(by: { ($0.gap, $0.number, $0.entry) < ($1.gap, $1.number, $1.entry) })
        where out[c.number] == nil && !given.contains(c.entry) {
            out[c.number] = c.entry
            given.insert(c.entry)
        }
        return out
    }

    // MARK: - Category from both sides

    /// Rules first, the shop before the bank line. Then what was learned about the shop, weighed
    /// together with what was learned about the bank line; without that, the shipped words for the
    /// shop come before a guess from the bank line alone. nil when none of them can tell.
    func mergedCategory(ledgerId: String, amountMinor: MinorAmount, merchant: String, summary: String,
                        dayKey: String, time: String?, accountId: String, learn: Bool) -> String? {
        for text in [merchant, summary] {
            if let id = importCategory(ledgerId: ledgerId, kind: .expense, amountMinor: amountMinor, text: text,
                                       dayKey: dayKey, time: time, accountId: accountId) { return id }
        }
        guard learn else { return nil }
        if let id = rememberedCategory(ledgerId: ledgerId, kind: .expense, text: merchant) { return id }
        let own = categories.filter { $0.ledgerId == ledgerId }
        let usable = Set(own.filter { $0.kind == .expense && $0.archived != true }.map(\.id))
        let model = categoryModel(ledgerId: ledgerId, kind: .expense)
        func sure(_ text: String) -> CategoryModel.Guess? {
            guard let guess = model.guess(CategoryModel.Entry(text: text, amountMinor: amountMinor, dayKey: dayKey,
                                                             time: time, accountId: accountId)),
                  guess.confidence >= Self.autoThreshold, guess.coverage >= 0.5, usable.contains(guess.categoryId) else { return nil }
            return guess
        }
        let shop = sure(merchant), line = sure(summary)
        if let shop {
            if let line, line.categoryId != shop.categoryId,
               Self.summaryWeight * line.confidence > Self.merchantWeight * shop.confidence { return line.categoryId }
            return shop.categoryId
        }
        return SeedModel.category(of: merchant, kind: .expense, among: own)
            ?? rememberedCategory(ledgerId: ledgerId, kind: .expense, text: summary)
            ?? line?.categoryId
            ?? SeedModel.category(of: summary, kind: .expense, among: own)
    }

    // MARK: - Booking by itself

    /// Keeps an invoice that a bank entry stands for from being booked again.
    private mutating func keepInvoice(_ entry: Transaction, number: String, into bankId: String, batch: String) {
        var list = importLog ?? []
        list.removeAll { $0.id == entry.id }
        list.append(ImportRecord(id: entry.id, ledgerId: entry.ledgerId, batch: batch, entry: entry,
                                 revoked: true, pairedWith: bankId))
        importLog = list
        if !(importedInvoices ?? []).contains(number) { importedInvoices = (importedInvoices ?? []) + [number] }
    }

    /// Whether the user has changed the category since sync booked the entry.
    private func categoryEdited(_ entry: Transaction) -> Bool {
        guard !entry.categoryId.isEmpty else { return false }
        guard let record = (importLog ?? []).first(where: { $0.id == entry.id }) else { return true }
        return record.confirmed == true || record.entry.categoryId != entry.categoryId
    }

    /// Whether the entry is still as sync booked it; one the user has worked on is not replaced.
    private func untouched(_ entry: Transaction) -> Bool {
        guard let record = (importLog ?? []).first(where: { $0.id == entry.id }) else { return false }
        let was = record.entry
        return was.accountId == entry.accountId && was.amountMinor == entry.amountMinor
            && was.dayKey == entry.dayKey && was.note == entry.note
    }

    /// The user has seen these entries with their categories and accepted them.
    public mutating func markConfirmed(ids: Set<String>) {
        guard var list = importLog else { return }
        for i in list.indices where ids.contains(list[i].id) && !list[i].revoked {
            guard transactions.contains(where: { $0.id == list[i].id }) else { continue }
            list[i].confirmed = true
        }
        importLog = list
    }

    /// The user says these are purchases of their own.
    public mutating func markSeparate(ids: Set<String>) {
        guard var list = importLog else { return }
        for i in list.indices where ids.contains(list[i].id) { list[i].separate = true }
        importLog = list
    }

    /// An invoice merged on another device may have arrived by iCloud next to the entry standing for it.
    mutating func dropMergedInvoices() {
        let present = Set(transactions.map(\.id))
        for record in importLog ?? [] where record.id.hasPrefix("einvoice-") && record.revoked {
            if let into = record.pairedWith, present.contains(into), present.contains(record.id),
               !isManaged(record.id), !transactions.contains(where: { $0.refundSourceId == record.id }),
               let dropped = transactions.first(where: { $0.id == record.id }),
               let i = transactions.firstIndex(where: { $0.id == into }) {
                let chosen = !dropped.categoryId.isEmpty
                    && (record.confirmed == true || dropped.categoryId != record.entry.categoryId)
                if chosen && !categoryEdited(transactions[i]) {
                    transactions[i].categoryId = dropped.categoryId
                    markConfirmed(ids: [into])
                }
                removeTransaction(id: record.id)
            }
        }
    }

    /// Two devices may each have booked one side of a purchase before seeing the other's. After a
    /// sync, an invoice entry and a bank entry of which only one was here before are joined, when
    /// neither has been booked by hand and no other entry could be meant. `known`: the ids held before.
    mutating func mergeAcrossDevices(ledgerId: String, known: Set<String>, learn: Bool) {
        // Every entry that could be meant counts as a rival, also those that may not be joined.
        let invoices = freeInvoiceEntries.filter { $0.ledgerId == ledgerId }
        let debits = freeCardEntries.filter { $0.ledgerId == ledgerId }
        var used: Set<String> = []
        for sameDay in [true, false] {
            func fits(_ bank: Transaction, _ invoice: Transaction) -> Bool {
                !used.contains(bank.id) && !used.contains(invoice.id) && bank.amountMinor == invoice.amountMinor
                    && (!sameDay || bank.dayKey == invoice.dayKey)
                    && Self.postedAfter(bank: bank.dayKey, invoice: invoice.dayKey) != nil
            }
            var pairs: [(Transaction, Transaction)] = []
            for old in invoices {
                let found = debits.filter { fits($0, old) }
                if found.count == 1 && invoices.filter({ fits(found[0], $0) }).count == 1 { pairs.append((old, found[0])) }
            }
            for (old, bank) in pairs {
                used.formUnion([old.id, bank.id])
                join(old, into: bank, known: known, learn: learn)
            }
        }
    }

    private mutating func join(_ old: Transaction, into bank: Transaction, known: Set<String>, learn: Bool) {
        let records = Dictionary((importLog ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // An entry accepted without a category was put in by hand: it stays a line of its own.
        func byHand(_ tx: Transaction) -> Bool { tx.categoryId.isEmpty && records[tx.id]?.confirmed == true }
        guard known.contains(bank.id) != known.contains(old.id), !byHand(bank), !byHand(old),
              records[bank.id]?.separate != true, records[old.id]?.separate != true,
              untouched(bank), untouched(old), replaceable(bank), replaceable(old) else { return }
        let bankChosen = categoryEdited(bank), oldChosen = categoryEdited(old)
        var entry = bank
        if !bankChosen {
            entry.categoryId = oldChosen ? old.categoryId
                : mergedCategory(ledgerId: bank.ledgerId, amountMinor: bank.amountMinor, merchant: old.note,
                                 summary: bank.note, dayKey: old.dayKey, time: bank.time,
                                 accountId: bank.accountId, learn: learn)
                    ?? (bank.categoryId.isEmpty ? old.categoryId : bank.categoryId)
        }
        entry.dayKey = old.dayKey
        entry.note = Self.joined(bank.note, old.note)
        entry.includeInBudget = bank.includeInBudget ?? old.includeInBudget
        entry.includeInAnalysis = bank.includeInAnalysis ?? old.includeInAnalysis
        entry.isReimbursable = bank.isReimbursable == true || old.isReimbursable == true ? true : bank.isReimbursable
        removeTransaction(id: old.id)
        moveReimbursement(from: old.id, to: bank.id)
        keepInvoice(old, number: String(old.id.dropFirst("einvoice-".count)), into: bank.id,
                    batch: records[old.id]?.batch ?? "")
        if let i = transactions.firstIndex(where: { $0.id == bank.id }) { transactions[i] = entry }
        if let r = importLog?.firstIndex(where: { $0.id == bank.id }) {
            var kept = entry
            // A category the user chose must go on showing as their choice.
            if bankChosen || oldChosen { kept.categoryId = entry.categoryId; importLog?[r].confirmed = true }
            importLog?[r].entry = kept
        }
    }

    private static func joined(_ summary: String, _ merchant: String) -> String {
        merchant.isEmpty || summary.contains(merchant) ? summary : summary + " " + merchant
    }

    /// Books bank rows by themselves. A card payment that an invoice also shows becomes one entry in
    /// the bank account, its category judged from both. Lines that cannot be settled are left out
    /// (`skip` and doubtful ones): the caller puts them in the pending list.
    /// `waiting`: invoices not booked yet, which would go into ledger `invoiceLedgerId`.
    public mutating func autoImportBankRows(_ rows: [BankRow], ledgerId: String, accountId: String,
                                            waiting: [EInvoice] = [], invoiceLedgerId: String = "",
                                            batch: String = LedgerBook.batchStamp(), learn: Bool = true,
                                            skip: Set<String> = [], forced: Set<String> = [],
                                            into: String? = nil) throws -> AutoImportResult {
        var copy = self
        var result = AutoImportResult()
        guard let account = accounts.first(where: { $0.id == accountId && $0.ledgerId == ledgerId }),
              account.archived != true, account.deleted != true, account.currencyCode == Self.baseCurrency else {
            // Reports what is wrong with the account.
            _ = try copy.importBankRows(rows, ledgerId: ledgerId, accountId: accountId, learn: learn)
            return result
        }
        let matched = matchBankRows(rows, accountId: accountId)
        // Also the rows an invoice entry of this same account would have swallowed.
        let open = matched.fresh + matched.recorded.filter { $0.match.hasPrefix("einvoice-") }.map(\.row)
        // Lines the user has said are not in the book stay theirs to write.
        var held = skip.union(forced).union(rows.filter(\.isAccountAdvance).map(\.id))

        struct Candidate { let key: String; let amount: MinorAmount; let dayKey: String; let merchant: String
            let entry: Transaction?; let invoice: EInvoice? }
        var candidates = freeInvoiceEntries.filter { $0.ledgerId == ledgerId && replaceable($0) && untouched($0) }.map {
            Candidate(key: $0.id, amount: $0.amountMinor, dayKey: $0.dayKey, merchant: $0.note, entry: $0, invoice: nil)
        }
        if invoiceLedgerId == ledgerId {
            candidates += waiting.filter { !hasInvoice($0.number) }.map {
                Candidate(key: "einvoice-\($0.number)", amount: -MinorAmount($0.amount) * 100, dayKey: $0.dayKey,
                          merchant: $0.merchant, entry: nil, invoice: $0)
            }
        }
        if let into { candidates = candidates.filter { $0.key == into } }
        func fits(_ row: BankRow, _ c: Candidate) -> Bool {
            row.amountMinor == c.amount && Self.postedAfter(bank: row.dayKey, invoice: c.dayKey) != nil
        }
        let payments = open.filter { row in
            row.amountMinor < 0 && !row.isTopUp && !held.contains(row.id)
                && Self.paysByCard(row.summary, isCardRecord: row.isCardRecord)
        }
        var merged: [(BankRow, Candidate)] = []
        var usedRows: Set<String> = [], usedKeys: Set<String> = []
        // One to one only. The same day is settled first, so that a purchase made every day still pairs.
        for sameDay in [true, false] {
            let rows = payments.filter { !usedRows.contains($0.id) }
            func match(_ row: BankRow, _ c: Candidate) -> Bool {
                !usedKeys.contains(c.key) && fits(row, c) && (!sameDay || row.dayKey == c.dayKey)
            }
            var pairs: [(BankRow, Candidate)] = []
            for row in rows {
                let found = candidates.filter { match(row, $0) }
                if found.count == 1 && rows.filter({ match($0, found[0]) }).count == 1 { pairs.append((row, found[0])) }
            }
            for (row, c) in pairs {
                usedRows.insert(row.id)
                usedKeys.insert(c.key)
            }
            merged += pairs
        }
        // What fits but cannot be told apart waits; so does a card record posted up to a week late.
        for row in payments where !usedRows.contains(row.id) {
            let late = row.isCardRecord == true && candidates.contains {
                !usedKeys.contains($0.key) && row.amountMinor == $0.amount
                    && Self.postedAfter(bank: row.dayKey, invoice: $0.dayKey, latest: 8) != nil
            }
            if late || candidates.contains(where: { fits(row, $0) }) { held.insert(row.id) }
        }
        held.formUnion(merged.map { $0.0.id })
        // Whatever else an invoice seems to have booked waits for the user.
        held.formUnion(copy.doubtful(rows))
        // Refunds go in after the merged purchases; one with no purchase to go with waits for the user.
        let refunds = open.filter { copy.isRefund($0) && !held.contains($0.id) }
        held.formUnion(refunds.map(\.id))

        let before = copy.transactions.count
        result.added = try copy.importBankRows(rows, ledgerId: ledgerId, accountId: accountId, batch: batch,
                                               learn: learn, skip: held, minimum: Self.autoThreshold)
        result.review = copy.transactions.dropFirst(min(before, copy.transactions.count))
            .filter { ($0.kind == .expense || $0.kind == .income) && $0.categoryId.isEmpty }.map(\.id)

        let mergedAt = copy.transactions.count
        for (row, candidate) in merged {
            let id = "\(row.id)-\(accountId)"
            let old = candidate.entry
            var category = copy.mergedCategory(ledgerId: ledgerId, amountMinor: row.amountMinor, merchant: candidate.merchant,
                                               summary: row.summary, dayKey: candidate.dayKey, time: row.time,
                                               accountId: accountId, learn: learn) ?? old?.categoryId ?? ""
            if let old, copy.categoryEdited(old) { category = old.categoryId }
            var entry = Transaction(id: id, ledgerId: ledgerId, accountId: accountId, categoryId: category, kind: .expense,
                                    amountMinor: row.amountMinor, dayKey: candidate.dayKey,
                                    note: Self.joined(row.summary, candidate.merchant), time: row.time ?? old?.time)
            if let old {
                (entry.includeInBudget, entry.includeInAnalysis, entry.isReimbursable) =
                    (old.includeInBudget, old.includeInAnalysis, old.isReimbursable)
                copy.removeTransaction(id: old.id)
                copy.moveReimbursement(from: old.id, to: id)
                copy.keepInvoice(old, number: String(old.id.dropFirst("einvoice-".count)), into: id, batch: batch)
                result.resolved.append(old.id)
            } else if let invoice = candidate.invoice {
                let claim = learn && copy.reimbursableModel(ledgerId: ledgerId).saysReimbursable(CategoryModel.Entry(
                    text: invoice.merchant, amountMinor: row.amountMinor, dayKey: invoice.dayKey,
                    accountId: accountId, categoryId: category))
                if claim { entry.isReimbursable = true }
                let booked = Transaction(id: candidate.key, ledgerId: ledgerId, accountId: accountId, categoryId: category,
                                         kind: .expense, amountMinor: row.amountMinor, dayKey: invoice.dayKey,
                                         note: invoice.merchant)
                copy.keepInvoice(booked, number: invoice.number, into: id, batch: batch)
            }
            if category.isEmpty { result.review.append(id) }
            copy.append(entry)
            result.merged += 1
        }
        copy.logImports(after: mergedAt, batch: batch)
        for row in refunds where copy.refundSource(of: row, accountId: accountId) != nil {
            let others = Set(rows.map(\.id)).subtracting([row.id])
            let at = copy.transactions.count
            _ = try copy.importBankRows(rows, ledgerId: ledgerId, accountId: accountId, batch: batch,
                                        learn: learn, skip: others)
            if copy.transactions.count > at { result.added += 1 }
        }
        self = copy
        return result
    }

    /// Books invoices by themselves. One whose card payment the bank already booked joins that entry;
    /// one recorded in some other way, or that cannot be told apart, is left for the pending list.
    /// Without `accountId` only the joining happens. Nothing is guessed in: what cannot be told is
    /// booked without a category and asked about.
    public mutating func autoImportInvoices(_ invoices: [EInvoice], ledgerId: String, accountId: String?,
                                            batch: String = LedgerBook.batchStamp(), learn: Bool = true,
                                            forced: Set<String> = [], into: String? = nil) throws -> AutoImportResult {
        var copy = self
        var result = AutoImportResult()
        let fresh = invoices.filter { !hasInvoice($0.number) && !forced.contains("einvoice-" + $0.number) }
        let entries = freeCardEntries.filter {
            $0.ledgerId == ledgerId && replaceable($0) && (into == nil || $0.id == into)
        }
        func fits(_ invoice: EInvoice, _ tx: Transaction) -> Bool {
            tx.amountMinor == -MinorAmount(invoice.amount) * 100
                // Named by the user, a late card record may be joined too.
                && Self.postedAfter(bank: tx.dayKey, invoice: invoice.dayKey, latest: into == nil ? 3 : 8) != nil
        }
        // One to one only, the same day first, as on the bank side.
        var pairs: [String: String] = [:], usedEntries: Set<String> = []
        for sameDay in [true, false] {
            let open = fresh.filter { pairs[$0.number] == nil }
            func match(_ invoice: EInvoice, _ tx: Transaction) -> Bool {
                !usedEntries.contains(tx.id) && fits(invoice, tx) && (!sameDay || tx.dayKey == invoice.dayKey)
            }
            var found: [(String, String)] = []
            for invoice in open {
                let fitting = entries.filter { match(invoice, $0) }
                if fitting.count == 1 && open.filter({ match($0, fitting[0]) }).count == 1 {
                    found.append((invoice.number, fitting[0].id))
                }
            }
            for (number, id) in found {
                pairs[number] = id
                usedEntries.insert(id)
            }
        }
        var left: [EInvoice] = []
        for invoice in fresh {
            guard let id = pairs[invoice.number], let i = copy.transactions.firstIndex(where: { $0.id == id }) else {
                left.append(invoice)
                continue
            }
            var entry = copy.transactions[i]
            let summary = entry.note
            if !copy.categoryEdited(entry),
               let category = copy.mergedCategory(ledgerId: ledgerId, amountMinor: entry.amountMinor, merchant: invoice.merchant,
                                                  summary: summary, dayKey: invoice.dayKey, time: entry.time,
                                                  accountId: entry.accountId, learn: learn) {
                entry.categoryId = category
                // What sync chose, so that a later change by the user still shows as one.
                if let r = copy.importLog?.firstIndex(where: { $0.id == entry.id }) {
                    copy.importLog?[r].entry.categoryId = category
                }
                result.resolved.append(entry.id)
            }
            entry.note = Self.joined(summary, invoice.merchant)
            copy.transactions[i] = entry
            copy.keepInvoice(Transaction(id: "einvoice-\(invoice.number)", ledgerId: ledgerId, accountId: entry.accountId,
                                         categoryId: entry.categoryId, kind: .expense, amountMinor: entry.amountMinor,
                                         dayKey: invoice.dayKey, note: invoice.merchant),
                             number: invoice.number, into: entry.id, batch: batch)
            result.merged += 1
        }
        if let accountId {
            let recorded = copy.recordedInvoices(left, ledgerId: ledgerId)
            let doubtful = copy.doubtful(left)
            // Two equal card payments fit: the user says which.
            let unsure = Set(left.filter { invoice in
                entries.contains { !usedEntries.contains($0.id) && fits(invoice, $0) }
            }.map(\.number))
            let plain = left.filter { recorded[$0.number] == nil && !doubtful.contains($0.number) && !unsure.contains($0.number) }
            if !plain.isEmpty {
                result.added += try copy.importInvoices(plain, ledgerId: ledgerId, accountId: accountId, categoryId: "",
                                                        batch: batch, learn: learn, minimum: Self.autoThreshold).imported
                result.review = plain.map { "einvoice-\($0.number)" }.filter { id in
                    copy.transactions.contains { $0.id == id && $0.categoryId.isEmpty }
                }
            }
        }
        self = copy
        return result
    }

    private mutating func moveReimbursement(from old: String, to new: String) {
        guard var list = reimbursements, let i = list.firstIndex(where: { $0.id == old }) else { return }
        let r = list[i]
        list[i] = Reimbursement(id: new, ledgerId: r.ledgerId, targetMinor: r.targetMinor, settledDay: r.settledDay,
                                accountId: r.accountId, cashMinor: r.cashMinor, advances: r.advances)
        reimbursements = list
    }

    /// Where a booked purchase is now: a merge may have moved it to the bank entry.
    private func bookedIndex(_ id: String) -> Int? {
        let now = (importLog ?? []).first { $0.id == id }?.pairedWith
        return transactions.firstIndex { $0.id == id } ?? transactions.firstIndex { $0.id == now }
    }

    /// The user does not want this entry; sync will not book it again.
    public mutating func excludeImport(id: String) throws {
        guard let i = bookedIndex(id) else { return }
        try deleteTransaction(id: transactions[i].id)
    }

    /// The user says this money coming in is a claim sheet being paid: the sheet takes it over.
    public mutating func receiveClaim(claimId: String, byImport id: String) throws {
        guard let i = bookedIndex(id) else { throw LedgerBookError.notFound("交易") }
        let entry = transactions[i]
        guard entry.kind == .income, entry.amountMinor > 0 else { throw StrawCoreError("只有收入可以當請款入帳") }
        guard let sheet = (claims ?? []).first(where: { $0.id == claimId && $0.ledgerId == entry.ledgerId }) else {
            throw LedgerBookError.notFound("未收款的請款單")
        }
        var copy = self
        try copy.deleteTransaction(id: entry.id)
        let paymentId = UUID().uuidString
        // The bank line is spent on this payment, and comes back if the payment is deleted.
        if let i = copy.importLog?.firstIndex(where: { $0.id == entry.id }) {
            copy.importLog?[i].pairedWith = "claim-\(claimId)-\(paymentId)"
        }
        try copy.payClaim(id: claimId, accountId: entry.accountId, day: entry.dayKey, amountMinor: entry.amountMinor,
                          paymentId: paymentId, note: "請款入帳：\(sheet.title)" + (entry.note.isEmpty ? "" : "（\(entry.note)）"))
        self = copy
    }

    /// The user's answer for an entry that was booked without a category.
    public mutating func confirmImport(id: String, categoryId: String, reimbursable: Bool? = nil) throws {
        // A merge may have moved the purchase to the bank entry while the question was open.
        let now = (importLog ?? []).first { $0.id == id }?.pairedWith
        guard let i = transactions.firstIndex(where: { $0.id == id })
                ?? transactions.firstIndex(where: { $0.id == now }) else { return }
        let entry = transactions[i]
        if !categoryId.isEmpty {
            let kind: CategoryKind = entry.amountMinor < 0 ? .expense : .income
            guard categories.contains(where: { $0.id == categoryId && $0.ledgerId == entry.ledgerId && $0.kind == kind }) else {
                throw LedgerBookError.notFound("分類")
            }
        }
        transactions[i].categoryId = categoryId
        if let reimbursable, transactions[i].kind == .expense { transactions[i].isReimbursable = reimbursable }
        markConfirmed(ids: [transactions[i].id])
    }
}
