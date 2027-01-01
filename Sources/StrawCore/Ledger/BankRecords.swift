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

    /// The days whose account lines have all been read from one bank account.
    public struct Coverage: Codable, Equatable {
        public var accountId: String
        public var from: String
        public var to: String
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

    /// Keyed by the bank's account number. Absent in files written before it was recorded.
    public private(set) var covered: [String: Coverage]?

    public init() {}

    public mutating func cover(bankAccount: String, accountId: String, from: CivilDate, to: CivilDate) {
        var next = Coverage(accountId: accountId, from: from.description, to: to.description)
        // Joined to what was read before only when no day is left out between them.
        if let old = covered?[bankAccount], old.accountId == accountId, let end = CivilDate(dayKey: old.to),
           let begin = CivilDate(dayKey: old.from), next.from <= end.adding(days: 1).description,
           next.to >= begin.adding(days: -1).description {
            next.from = min(next.from, old.from)
            next.to = max(next.to, old.to)
        }
        next.from = max(next.from, to.adding(days: -Self.keptDays).description)
        covered = (covered ?? [:]).merging([bankAccount: next]) { $1 }
    }

    /// Whether the account lines of every bank account going into these book accounts have been read
    /// for all of `range` up to today. `mapping`: bank account → book account.
    public func covers(_ range: DayRange, accountIds: Set<String>, mapping: [String: String], today: CivilDate) -> Bool {
        let end = min(range.end, today).description
        return mapping.filter { accountIds.contains($0.value) }.allSatisfy { bank, accountId in
            guard let read = covered?[bank], read.accountId == accountId else { return false }
            return read.from <= range.start.description && read.to >= end
        }
    }

    public mutating func keep(_ rows: [BankRow], accountId: String, today: CivilDate) {
        var byId = Dictionary(lines.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
        for row in rows {
            let line = PendingImports.BankLine(row: row, accountId: accountId)
            byId[line.id] = line
        }
        let oldest = today.adding(days: -Self.keptDays).description
        lines = byId.values.filter { $0.row.dayKey >= oldest }.sorted { ($0.row.dayKey, $0.id) < ($1.row.dayKey, $1.id) }
    }

    /// The available balance the bank showed today.
    public mutating func note(bankAccount: String, accountId: String, minor: MinorAmount, today: CivilDate) {
        balances[bankAccount] = Balance(accountId: accountId, minor: minor, checked: today.description)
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
