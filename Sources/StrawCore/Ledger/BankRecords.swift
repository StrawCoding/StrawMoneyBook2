import Foundation

/// What the bank pages said, kept on this device: the lines for AI 查帳, and each bank account's
/// balance to hold the book against. A year of lines is a few hundred kilobytes.
public struct BankRecords: Codable, Equatable {
    public struct Balance: Codable, Equatable {
        /// The book account the bank account goes into.
        public var accountId: String
        public var minor: MinorAmount
        /// The day the bank was last asked.
        public var checked: String
    }

    /// A book account whose balance is not what the bank says.
    public struct Mismatch: Equatable, Identifiable {
        public let accountId: String
        public let bankMinor: MinorAmount
        public let bookMinor: MinorAmount
        public var id: String { accountId }
        var signature: String { String(bankMinor - bookMinor) }
    }

    /// The date picker reaches a year back; a little more is kept.
    static let keptDays = 400

    public private(set) var lines: [PendingImports.BankLine] = []
    /// Keyed by the bank's account number.
    public private(set) var balances: [String: Balance] = [:]
    /// Book accounts the user does not want to hear about again.
    public private(set) var muted: [String] = []
    /// Book account → the difference the user passed over.
    public private(set) var skipped: [String: String] = [:]

    public init() {}

    public mutating func keep(_ rows: [BankRow], accountId: String, today: CivilDate) {
        var byId = Dictionary(lines.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
        for row in rows {
            let line = PendingImports.BankLine(row: row, accountId: accountId)
            byId[line.id] = line
        }
        let oldest = today.adding(days: -Self.keptDays).description
        lines = byId.values.filter { $0.row.dayKey >= oldest }.sorted { ($0.row.dayKey, $0.id) < ($1.row.dayKey, $1.id) }
    }

    /// The balance after the newest of `rows`, which come from one page in the page's own order.
    public static func latestBalance(_ rows: [BankRow]) -> MinorAmount? {
        let found = rows.compactMap { row in
            row.balance.flatMap { text in
                BankRow.minor(text).map { (row: row, balance: text.contains("-") ? -abs($0) : $0) }
            }
        }
        guard found.count > 1 else { return found.first?.balance }
        // Which way the page runs shows in which way the balances add up.
        var forward = 0, backward = 0
        for i in 1..<found.count {
            if found[i].balance == found[i - 1].balance + found[i].row.amountMinor { forward += 1 }
            if found[i - 1].balance == found[i].balance + found[i - 1].row.amountMinor { backward += 1 }
        }
        if forward > backward { return found.last?.balance }
        if backward > forward { return found.first?.balance }
        return found.max { ($0.row.dayKey, $0.row.time ?? "") <= ($1.row.dayKey, $1.row.time ?? "") }?.balance
    }

    /// `minor` nil: the bank had no new lines, so what it said before still stands.
    public mutating func note(bankAccount: String, accountId: String, minor: MinorAmount?, today: CivilDate) {
        if let minor {
            balances[bankAccount] = Balance(accountId: accountId, minor: minor, checked: today.description)
        } else if balances[bankAccount]?.accountId == accountId {
            balances[bankAccount]?.checked = today.description
        }
    }

    /// Accounts that differ, judged only on what the bank said today. `mapping`: bank account →
    /// book account; an account fed by several bank accounts is held against their sum.
    public func mismatches(book: LedgerBook, mapping: [String: String], today: CivilDate) -> [Mismatch] {
        var out: [Mismatch] = []
        for accountId in Set(mapping.values).sorted() where !accountId.isEmpty && !muted.contains(accountId) {
            guard let account = book.accounts.first(where: { $0.id == accountId }), account.deleted != true,
                  account.archived != true, account.currencyCode == LedgerBook.baseCurrency else { continue }
            let feeding = mapping.filter { $0.value == accountId }.keys.map { balances[$0] }
            guard feeding.allSatisfy({ $0?.accountId == accountId && $0?.checked == today.description }),
                  var have = book.balance(accountId: accountId) else { continue }
            // The bank knows nothing of what is dated ahead.
            var later = book
            later.transactions.removeAll { $0.dayKey <= today.description }
            if let ahead = later.balance(accountId: accountId) { have -= ahead - account.openingMinor }
            let bank = feeding.reduce(MinorAmount(0)) { $0 + ($1?.minor ?? 0) }
            let found = Mismatch(accountId: accountId, bankMinor: bank, bookMinor: have)
            if bank != have && skipped[accountId] != found.signature { out.append(found) }
        }
        return out
    }

    /// Not now: asked again once either side changes.
    public mutating func skip(_ mismatch: Mismatch) { skipped[mismatch.accountId] = mismatch.signature }

    public mutating func mute(_ accountId: String) {
        if !muted.contains(accountId) { muted.append(accountId) }
    }

    public mutating func unmuteAll() { (muted, skipped) = ([], [:]) }
}
