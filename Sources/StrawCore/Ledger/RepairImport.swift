import Foundation

/// What a repair import put back.
public struct RepairReport: Equatable {
    /// Records that were missing, by sync kind ("tx", "account", ...).
    public var added: [String: Int] = [:]
    /// Existing records that had empty fields filled in.
    public var filled = 0
    /// Accounts whose balance the repair would change (`before` is nil for a new account).
    public var balances: [Balance] = []
    /// Entries the repair would add, newest first.
    public var entries: [Transaction] = []
    public struct Balance: Equatable {
        public let name: String
        public let before: MinorAmount?
        public let after: MinorAmount
    }
    public var isEmpty: Bool { added.isEmpty && filled == 0 }
}

extension LedgerBook {
    /// Imports an SMB JSON backup into the ledgers already here, adding only what is missing.
    /// Nothing existing is overwritten or removed. A ledger is matched by name; a backup holding a
    /// single ledger otherwise repairs `into`.
    public mutating func repairSMBBackup(_ data: Data, into ledgerId: String,
                                         timeZone: TimeZone = .current) throws -> RepairReport {
        var source = LedgerBook()
        source.rates = rates
        _ = try source.importSMBBackup(data, timeZone: timeZone)
        var copy = self
        var report = RepairReport()
        for ledger in source.ledgers {
            guard let target = copy.ledgers.first(where: { $0.name == ledger.name })?.id
                    ?? (source.ledgers.count == 1 && copy.ledgers.contains { $0.id == ledgerId } ? ledgerId : nil)
            else { throw StrawCoreError("找不到同名的帳本，請用一般匯入新增") }
            copy.repair(target, from: source.syncItems(ledgerId: ledger.id), sourceLedger: ledger.id, report: &report)
        }
        report.compare(self, copy)
        self = copy
        return report
    }

    /// Adds only the CSV rows the ledger does not have yet (same day, amount and accounts).
    public mutating func repairCSV(_ text: String, ledgerId: String) throws -> RepairReport {
        var copy = self
        _ = try copy.importCSV(text, ledgerId: ledgerId)
        // A renamed account comes back as a new one; use the one here that holds its entries.
        let known = Set(accounts.map(\.id))
        var renamed: [String: String] = [:]
        for account in copy.accounts where !known.contains(account.id) {
            let free = accounts.filter { $0.ledgerId == ledgerId && !renamed.values.contains($0.id) }
            if let id = Self.sameEntries(as: account.id, in: copy.transactions, among: free.map(\.id), of: transactions) {
                renamed[account.id] = id
            }
        }
        for index in copy.transactions.indices {
            let tx = copy.transactions[index]
            if let id = renamed[tx.accountId] { copy.transactions[index].accountId = id }
            if let peer = tx.peerAccountId, let id = renamed[peer] { copy.transactions[index].peerAccountId = id }
        }
        copy.accounts.removeAll { renamed[$0.id] != nil }
        func key(_ tx: Transaction, in book: LedgerBook) -> String {
            let names = [tx.accountId, tx.peerAccountId ?? ""].map { id in book.accounts.first { $0.id == id }?.name ?? "" }
            return "\(tx.dayKey)|\(tx.amountMinor)|\(names.joined(separator: "|"))"
        }
        var have: [String: Int] = [:]
        for tx in transactions where tx.ledgerId == ledgerId { have[key(tx, in: self), default: 0] += 1 }
        let old = Set(transactions.map(\.id))
        var report = RepairReport()
        let imported = copy
        copy.transactions.removeAll { tx in
            guard !old.contains(tx.id) else { return false }
            let k = key(tx, in: imported)
            guard let count = have[k], count > 0 else { report.added["tx", default: 0] += 1; return false }
            have[k] = count - 1
            return true
        }
        // Accounts and categories the skipped rows alone would have created.
        let usedAccounts = Set(copy.transactions.flatMap { [$0.accountId, $0.peerAccountId ?? ""] })
        let usedCategories = Set(copy.transactions.map(\.categoryId))
        let oldAccounts = Set(accounts.map(\.id)), oldCategories = Set(categories.map(\.id))
        copy.accounts.removeAll { !oldAccounts.contains($0.id) && !usedAccounts.contains($0.id) }
        copy.categories.removeAll { !oldCategories.contains($0.id) && !usedCategories.contains($0.id) }
        let accountsAdded = copy.accounts.count - accounts.count
        let categoriesAdded = copy.categories.count - categories.count
        if accountsAdded > 0 { report.added["account"] = accountsAdded }
        if categoriesAdded > 0 { report.added["category"] = categoriesAdded }
        report.compare(self, copy)
        self = copy
        return report
    }

    private typealias Row = [String: Any]

    private mutating func repair(_ ledgerId: String, from source: SyncItems, sourceLedger: String,
                                 report: inout RepairReport) {
        func object(_ text: String) -> Row { (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? Row ?? [:] }
        func string(_ row: Row) -> String {
            guard let data = try? JSONSerialization.data(withJSONObject: row, options: [.sortedKeys, .withoutEscapingSlashes])
            else { return "" }
            return String(decoding: data, as: UTF8.self)
        }
        func text(_ row: Row, _ fields: [String]) -> String {
            fields.map { row[$0].map { "\($0)" } ?? "" }.joined(separator: "\u{1}")
        }
        var items = syncItems(ledgerId: ledgerId)
        var incoming = source
        incoming["ledger:\(sourceLedger)"] = nil   // the ledger's own settings are the user's

        // Ids in the backup → ids already here.
        var ids: [String: String] = [sourceLedger: ledgerId]
        let uuid = try? NSRegularExpression(pattern: "[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}")
        func remap(_ value: String) -> String {
            var out = value
            for match in (uuid?.matches(in: value, range: NSRange(value.startIndex..., in: value)) ?? []).reversed() {
                guard let range = Range(match.range, in: out), let new = ids[String(out[range])] else { continue }
                out.replaceSubrange(range, with: new)
            }
            return out
        }
        func remapAll() {
            incoming = Dictionary(incoming.map { (remap($0.key), remap($0.value)) }, uniquingKeysWith: { a, _ in a })
        }
        func rows(_ kind: String, _ list: SyncItems) -> [Row] {
            list.filter { $0.key.hasPrefix(kind + ":") }.sorted { $0.key < $1.key }.map { object($0.value) }
        }
        /// Accounts are paired by what they hold, not by name alone: two may share a name.
        func pairAccounts() {
            func entries(_ list: SyncItems) -> [Transaction] {
                list.filter { $0.key.hasPrefix("tx:") }
                    .compactMap { try? JSONDecoder().decode(Transaction.self, from: Data($0.value.utf8)) }
            }
            func keys(_ list: [Transaction]) -> [String: [String: Int]] {
                list.reduce(into: [:]) { out, tx in
                    for account in [tx.accountId, tx.peerAccountId].compactMap({ $0 }) {
                        out[account, default: [:]]["\(tx.dayKey)|\(tx.amountMinor)", default: 0] += 1
                    }
                }
            }
            let mine = keys(entries(items)), theirs = keys(entries(incoming))
            var pairs: [(score: [Int], theirs: String, mine: String)] = []
            for row in rows("account", incoming) {
                guard let id = row["id"] as? String, items["account:\(id)"] == nil else { continue }
                let wanted = theirs[id] ?? [:]
                let total = wanted.values.reduce(0, +)
                for other in rows("account", items) {
                    guard let existing = other["id"] as? String, incoming["account:\(existing)"] == nil else { continue }
                    let have = mine[existing] ?? [:]
                    let shared = wanted.reduce(0) { $0 + min($1.value, have[$1.key] ?? 0) }
                    let name = text(row, ["name"]) == text(other, ["name"])
                    let exact = name && text(row, ["currency"]) == text(other, ["currency"])
                    let opening = text(row, ["openingMinor", "kind"]) == text(other, ["openingMinor", "kind"])
                    // Same name, mostly the same entries (renamed here), or an untouched empty account.
                    let renamed = shared > 0 && shared * 2 >= total
                    let empty = total == 0 && have.isEmpty && opening && text(row, ["openingMinor"]) != "0"
                    guard exact || (name && shared > 0) || renamed || empty else { continue }
                    // Alike in size as well: an empty account goes with the empty one.
                    let size = -abs(total - have.values.reduce(0, +))
                    pairs.append(([shared, exact ? 1 : 0, opening ? 1 : 0, size], id, existing))
                }
            }
            var used = Set<String>()
            for pair in pairs.sorted(by: { $1.score.lexicographicallyPrecedes($0.score) })
            where ids[pair.theirs] == nil && !used.contains(pair.mine) {
                ids[pair.theirs] = pair.mine
                used.insert(pair.mine)
            }
        }
        /// Pairs records of one kind by the fields that identify them.
        func match(_ kind: String, _ fields: [String]) {
            remapAll()
            var free = rows(kind, items)
            var taken = Set(free.compactMap { $0["id"] as? String })
                .intersection(rows(kind, incoming).compactMap { $0["id"] as? String })
            free.removeAll { taken.contains($0["id"] as? String ?? "") }
            for row in rows(kind, incoming) {
                guard let id = row["id"] as? String, !taken.contains(id) else { continue }
                let key = text(row, fields)
                // A live record before a deleted one of the same name.
                guard let index = free.indices.filter({ text(free[$0], fields) == key })
                        .min(by: { (free[$0]["deleted"] as? Bool == true ? 1 : 0) < (free[$1]["deleted"] as? Bool == true ? 1 : 0) }),
                      let existing = free[index]["id"] as? String else { continue }
                free.remove(at: index)
                taken.insert(existing)
                ids[id] = existing
            }
        }
        pairAccounts()
        match("category", ["kind", "name"])
        match("loan", ["counterparty", "isLend", "principalMinor", "dayKey"])
        match("holding", ["symbol", "name"])
        match("claim", ["title", "createdDay"])
        match("advance", ["accountId", "amountMinor", "dayKey"])

        // Repayments and trades are records of their own inside a loan or holding.
        for (kind, list, fields) in [("loan", "payments", ["dayKey", "principalMinor", "interestMinor"]),
                                     ("holding", "trades", ["dayKey", "isBuy", "quantity", "priceMajor"])] {
            remapAll()
            for (key, value) in incoming where key.hasPrefix(kind + ":") {
                guard let mine = items[key] else { continue }
                var free = object(mine)[list] as? [Row] ?? []
                for row in object(value)[list] as? [Row] ?? [] {
                    guard let id = row["id"] as? String,
                          let index = free.firstIndex(where: { text($0, fields) == text(row, fields) }),
                          let existing = free[index]["id"] as? String else { continue }
                    free.remove(at: index)
                    ids[id] = existing
                }
            }
        }

        // Entries: same day, amount and accounts; the closest note and time wins.
        remapAll()
        let identity = ["dayKey", "amountMinor", "accountId", "peerAccountId"]
        var free: [String: [Row]] = [:]
        for row in rows("tx", items) where incoming["tx:\(row["id"] as? String ?? "")"] == nil {
            free[text(row, identity), default: []].append(row)
        }
        func distance(_ row: Row, _ other: Row) -> Int {
            (text(other, ["note"]) == text(row, ["note"]) ? 0 : 2) + (text(other, ["time"]) == text(row, ["time"]) ? 0 : 1)
        }
        // Exact twins pair first, so a look-alike never takes another entry's partner.
        var paired = Set<String>()
        for (allowed, row) in (0...3).flatMap({ d in rows("tx", incoming).map { (d, $0) } }) {
            guard let id = row["id"] as? String, !paired.contains(id), items["tx:\(id)"] == nil else { continue }
            let key = text(row, identity)
            guard let list = free[key], let index = list.indices.first(where: { distance(row, list[$0]) <= allowed }),
                  let existing = list[index]["id"] as? String else { continue }
            free[key]?.remove(at: index)
            paired.insert(id)
            // An entry imported earlier without its link to a loan, trade or claim gets it now.
            if Self.isLinkedId(id) && !Self.isLinkedId(existing) {
                var row = list[index]
                row["id"] = id
                items["tx:\(existing)"] = nil
                items["tx:\(id)"] = string(row)
                items = items.mapValues { $0.replacingOccurrences(of: "\"\(existing)\"", with: "\"\(id)\"") }
                report.filled += 1
            } else {
                ids[id] = existing
            }
        }
        match("sub", ["name", "accountId"])
        match("budget", ["periodKey", "categoryId"])
        match("pool", ["periodKey", "name"])
        match("saverule", ["periodKey", "scope", "refId"])
        match("addon", ["name"])
        match("rule", ["keyword"])
        remapAll()

        // Records that other entries are built from, after unions.
        let status = Set(["archived", "deleted", "closed", "voided", "id", "ledgerId"])
        for (key, value) in incoming.sorted(by: { $0.key < $1.key }) {
            let kind = String(key.prefix { $0 != ":" })
            guard kind != "tx", let mine = items[key] else { continue }
            var row = object(mine)
            let theirs = object(value)
            var changed = false
            for (field, new) in theirs where !status.contains(field) && kind != "rate" {
                let old = row[field]
                if old == nil || (old as? String) == "" && (new as? String) != "" {
                    row[field] = new
                    changed = true
                }
            }
            if let list = ["loan": "payments", "holding": "trades"][kind] {
                var here = row[list] as? [Row] ?? []
                let known = Set(here.compactMap { $0["id"] as? String })
                var paid = here.reduce(Int64(0)) { $0 + (($1["principalMinor"] as? NSNumber)?.int64Value ?? 0) }
                for extra in theirs[list] as? [Row] ?? [] where !known.contains(extra["id"] as? String ?? "") {
                    if kind == "loan" {
                        // Never repay more than was lent, e.g. when a repayment was re-entered by hand.
                        let part = (extra["principalMinor"] as? NSNumber)?.int64Value ?? 0
                        guard paid + part <= (row["principalMinor"] as? NSNumber)?.int64Value ?? 0 else { continue }
                        paid += part
                    }
                    here.append(extra)
                    changed = true
                }
                row[list] = here
            }
            if changed {
                items[key] = string(row)
                report.filled += 1
            }
        }

        // Missing records.
        var budgeted: [String: Set<String>] = [:]
        for row in rows("budget", items) { budgeted[text(row, ["periodKey"]), default: []].insert(text(row, ["categoryId"])) }
        for row in rows("pool", items) {
            budgeted[text(row, ["periodKey"]), default: []].formUnion(row["categoryIds"] as? [String] ?? [])
        }
        for (key, value) in incoming where !key.hasPrefix("tx:") && items[key] == nil {
            let kind = String(key.prefix { $0 != ":" })
            let row = object(value)
            // One budget per category and period.
            if kind == "budget", budgeted[text(row, ["periodKey"])]?.contains(text(row, ["categoryId"])) == true { continue }
            if kind == "pool", !(budgeted[text(row, ["periodKey"])] ?? []).isDisjoint(with: row["categoryIds"] as? [String] ?? []) {
                continue
            }
            items[key] = value
            report.added[kind, default: 0] += 1
        }

        // Missing entries. One that belongs to a repayment or trade needs that record to exist.
        let records = items.filter { !$0.key.hasPrefix("tx:") }.map(\.value).joined()
        let keys = Set(items.keys.map { String($0.drop { $0 != ":" }.dropFirst()) })
        for (key, value) in incoming where key.hasPrefix("tx:") {
            var row = object(value)
            if let mine = items[key] {
                // Fill in what an earlier import left out.
                var old = object(mine)
                var changed = false
                if text(old, ["kind"]) == "adjust", text(old, ["categoryId"]) == "", text(row, ["categoryId"]) != "" {
                    old["kind"] = row["kind"]
                    old["categoryId"] = row["categoryId"]
                    changed = true
                }
                for (field, new) in row where !status.contains(field) {
                    if old[field] == nil || (old[field] as? String) == "" && (new as? String) != "" {
                        old[field] = new
                        changed = true
                    }
                }
                if changed {
                    items[key] = string(old)
                    report.filled += 1
                }
                continue
            }
            let id = String(key.dropFirst(3))
            if Self.isLinkedId(id) {
                let parts = uuid?.matches(in: id, range: NSRange(id.startIndex..., in: id))
                    .compactMap { Range($0.range, in: id).map { String(id[$0]) } } ?? []
                guard parts.allSatisfy({ keys.contains($0) || records.contains("\"id\":\"\($0)\"") }) else { continue }
            }
            row["ledgerId"] = ledgerId
            items[key] = string(row)
            report.added["tx", default: 0] += 1
        }
        applySync(items, ledgerId: ledgerId)
    }

    /// The account among `candidates` sharing the most entries (day and amount) with `account`.
    private static func sameEntries(as account: String, in theirs: [Transaction], among candidates: [String],
                                    of mine: [Transaction], atLeastHalf: Bool = true) -> String? {
        func keys(_ id: String, _ list: [Transaction]) -> [String: Int] {
            list.reduce(into: [:]) { out, tx in
                if tx.accountId == id || tx.peerAccountId == id { out["\(tx.dayKey)|\(tx.amountMinor)", default: 0] += 1 }
            }
        }
        let wanted = keys(account, theirs)
        let total = wanted.values.reduce(0, +)
        let scored = candidates.map { id -> (String, Int) in
            let have = keys(id, mine)
            return (id, wanted.reduce(0) { $0 + min($1.value, have[$1.key] ?? 0) })
        }
        guard let best = scored.max(by: { $0.1 < $1.1 }), best.1 > 0, !atLeastHalf || best.1 * 2 >= total else { return nil }
        return best.0
    }

    private static func isLinkedId(_ id: String) -> Bool {
        ["loan-", "pay-", "int-", "trade-", "pnl-", "adv-", "claim-"].contains { id.hasPrefix($0) }
    }
}

private extension RepairReport {
    mutating func compare(_ old: LedgerBook, _ new: LedgerBook) {
        for account in new.accounts {
            let before = old.balance(accountId: account.id)
            guard let after = new.balance(accountId: account.id), before != after else { continue }
            balances.append(Balance(name: account.name, before: before, after: after))
        }
        let known = Set(old.transactions.map(\.id))
        entries = new.transactions.filter { !known.contains($0.id) }.sorted { $0.dayKey > $1.dayKey }
        // A link put back on an old entry renames it; that is not a new entry.
        if entries.count > added["tx"] ?? 0 {
            let removed = old.transactions.filter { tx in !new.transactions.contains { $0.id == tx.id } }
            entries.removeAll { tx in removed.contains { $0.dayKey == tx.dayKey && $0.amountMinor == tx.amountMinor && $0.accountId == tx.accountId } }
        }
    }
}
