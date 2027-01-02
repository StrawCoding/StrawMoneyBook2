import Foundation

/// What became of a line the bank showed.
public enum BankLineState: Equatable {
    /// In the book as this entry.
    case booked(String)
    /// In the list waiting for the user.
    case waiting
    /// Left out because this entry seems to be the same one.
    case recorded(String)
    /// Thrown away from the waiting list.
    case discarded
    /// Booked once, then deleted or taken back; the id of its import record.
    case removed(String)
    /// This entry (a top-up, a refund) was booked in its place.
    case paired(String)
    /// Another line of a card purchase, which the card's own line stands for.
    case cardLine
    /// A card purchase whose card record has not been read yet.
    case awaitingCard
    /// Nowhere: from before the start day, or never kept.
    case missing
}

extension LedgerBook {
    /// Where each line is now, in the order given.
    public func bankLineStates(_ lines: [PendingImports.BankLine], pending: PendingImports) -> [BankLineState] {
        let ids = Set(transactions.map(\.id))
        let waiting = Set(pending.bank.map(\.id)), thrown = Set(pending.discarded ?? [])
        let aside = Dictionary((pending.recordedBank ?? []).map { ($0.id, $0.match) }, uniquingKeysWith: { a, _ in a })
        let revoked = (importLog ?? []).filter { $0.revoked && $0.id.hasPrefix("bank-") }
        // Found by the line alone as well, whichever account it was booked into: an id is the line's
        // own followed by "-" and the account's.
        var revokedById: [String: ImportRecord] = [:]
        for record in revoked {
            for at in record.id.indices where record.id[at] == "-" {
                let row = String(record.id[..<at])
                if revokedById[row] == nil { revokedById[row] = record }
            }
        }
        for record in revoked { revokedById[record.id] = record }
        // Matched per account as one set, as the sync does, so that equal payments stay apart.
        var fresh: Set<String> = [], matches: [String: String] = [:], topUps: [String: String] = [:]
        for (accountId, group) in Dictionary(grouping: lines, by: \.accountId) {
            let found = matchBankRows(group.map(\.row), accountId: accountId, force: pending.forcedRows(accountId: accountId))
            fresh.formUnion(found.fresh.map { $0.id + "-" + accountId })
            for (rowId, entry) in topUpPairs(group.map(\.row), accountId: accountId) { topUps[rowId + "-" + accountId] = entry }
            for item in found.recorded { matches[item.row.id + "-" + accountId] = item.match }
        }
        return lines.map { line in
            if ids.contains(line.id) { return .booked(line.id) }
            if waiting.contains(line.id) { return .waiting }
            // Revoked in whichever account it was booked into.
            if let record = revokedById[line.id] ?? revokedById[line.row.id] {
                return record.pairedWith.map { .paired($0) } ?? .removed(record.id)
            }
            if thrown.contains(line.id) { return .discarded }
            if let entry = topUps[line.id] { return .paired(entry) }
            if line.row.isAccountAdvance { return fresh.contains(line.id) ? .awaitingCard : .cardLine }
            if let match = aside[line.id] ?? matches[line.id] { return .recorded(match) }
            return fresh.contains(line.id) ? .missing : .cardLine
        }
    }
}

extension BankRow {
    /// A transfer or a withdrawal: money moved, not a purchase, so no invoice can stand for it.
    var movesMoney: Bool {
        !LedgerBook.paysByCard(summary, isCardRecord: isCardRecord)
            && ["轉", "提款", "提現", "卡提", "ATM", "匯款"].contains(where: summary.contains)
    }
}
