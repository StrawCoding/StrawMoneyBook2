import Foundation

/// One entry booked by bank or invoice sync, so that it can be taken back later.
public struct ImportRecord: Codable, Equatable, Identifiable {
    /// The entry's id.
    public let id: String
    public let ledgerId: String
    /// When the sync that booked it ran, "yyyy-MM-dd HH:mm:ss". Entries of one run share it.
    public let batch: String
    /// The entry as booked, or as it was when revoked, so it can be put back.
    public var entry: Transaction
    public var revoked: Bool
    /// On a bank debit: the card top-up transfer that stands for it.
    /// On an invoice (`einvoice-`): the bank entry that stands for it.
    public var pairedWith: String? = nil
    /// The user has seen the category and accepted it; sync no longer changes it.
    public var confirmed: Bool? = nil
    /// The user wrote it although the book seemed to hold it: a purchase of its own.
    public var separate: Bool? = nil
}

extension LedgerBook {
    public static func batchStamp(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }

    /// Records the entries added after the first `count`. Old records are dropped, revoked ones never.
    mutating func logImports(after count: Int, batch: String) {
        guard transactions.count > count else { return }
        var list = importLog ?? []
        let added = transactions[count...].map {
            ImportRecord(id: $0.id, ledgerId: $0.ledgerId, batch: batch, entry: $0, revoked: false)
        }
        let ids = Set(added.map(\.id))
        list.removeAll { ids.contains($0.id) }
        list += added
        var spare = list.filter { !$0.revoked }.count - 1000
        if spare > 0 {
            list.removeAll { record in
                guard spare > 0, !record.revoked else { return false }
                spare -= 1
                return true
            }
        }
        importLog = list
    }

    /// What sync booked and the user deleted stays out of later syncs.
    mutating func rememberRemovedImport(_ entry: Transaction) {
        // A deleted refund or claim receipt gives its bank line back as well.
        releasePairs(transferIds: [entry.id])
        guard ["bank-", "einvoice-", "card-"].contains(where: entry.id.hasPrefix) else { return }
        var list = importLog ?? []
        if let index = list.firstIndex(where: { $0.id == entry.id }) {
            list[index].entry = entry
            list[index].revoked = true
        } else {
            list.append(ImportRecord(id: entry.id, ledgerId: entry.ledgerId, batch: Self.batchStamp(),
                                     entry: entry, revoked: true))
        }
        importLog = list
    }

    /// Deletes the entries and remembers them, so that sync does not book them again.
    public mutating func revokeImports(ids: Set<String>) throws {
        var list = importLog ?? []
        for index in list.indices where ids.contains(list[index].id) && !list[index].revoked {
            if let current = transactions.first(where: { $0.id == list[index].id }) {
                list[index].entry = current
                try deleteTransaction(id: current.id)
            }
            list[index].revoked = true
        }
        importLog = list
        releasePairs(transferIds: ids)
    }

    /// Without its transfer, the bank debit it stood for is booked again.
    mutating func releasePairs(transferIds: Set<String>) {
        var list = importLog ?? []
        // An invoice merged into a deleted entry goes with it; only a top-up's debit comes back.
        for index in list.indices
        where !list[index].id.hasPrefix("einvoice-") && list[index].pairedWith.map(transferIds.contains) == true {
            let entry = list[index].entry
            if accounts.contains(where: { $0.id == entry.accountId }) {
                if !transactions.contains(where: { $0.id == entry.id }) { append(entry) }
                list[index].revoked = false
            }
            list[index].pairedWith = nil
        }
        importLog = list
    }

    /// Books revoked entries again.
    public mutating func restoreImports(ids: Set<String>) throws {
        var list = importLog ?? []
        // A debit its top-up transfer stands for is not booked a second time.
        var back: [Transaction] = []
        for index in list.indices where ids.contains(list[index].id) && list[index].revoked && list[index].pairedWith == nil {
            let entry = list[index].entry
            guard accounts.contains(where: { $0.id == entry.accountId }) else { throw LedgerBookError.notFound("帳戶") }
            if !transactions.contains(where: { $0.id == entry.id }) {
                append(entry)
                back.append(entry)
            }
            list[index].revoked = false
        }
        importLog = list
        // A refund went with its purchase; its bank line is booked again.
        releasePairs(transferIds: Set(back.map { "refund-" + $0.id }))
        // A top-up transfer that returns takes the place of its bank debit again.
        for transfer in back where transfer.kind == .transfer && transfer.id.hasPrefix("card-") { pairDebit(of: transfer) }
    }
}
