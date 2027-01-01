import Foundation

/// One ledger flattened into independently syncable items ("kind:id" → JSON).
public typealias SyncItems = [String: String]

public enum LedgerSync {
    /// Three-way merge. A side that did not change since `base` yields to the other;
    /// when both changed, the remote edit wins, and an edit wins over a deletion.
    public static func merge(base: SyncItems, local: SyncItems, remote: SyncItems) -> SyncItems {
        var result = SyncItems()
        for key in Set(base.keys).union(local.keys).union(remote.keys) {
            let (old, mine, theirs) = (base[key], local[key], remote[key])
            let value: String?
            if mine == old { value = theirs }
            else if theirs == old { value = mine }
            else if mine == theirs { value = theirs }
            else if let mine, let theirs, key.hasPrefix("loan:") || key.hasPrefix("claim:") {
                value = union(old, mine, theirs, list: "payments") ?? theirs
            } else if let mine, let theirs, key.hasPrefix("holding:") {
                value = union(old, mine, theirs, list: "trades") ?? theirs
            } else if let mine, let theirs, key.hasPrefix("import:einvoice-") {
                value = keepingMerge(mine, theirs) ?? theirs
            } else if let mine, let theirs, key.hasPrefix("advance:") {
                value = bothUsed(old, mine, theirs) ?? theirs
            } else { value = theirs ?? mine }
            result[key] = value
        }
        return result
    }

    /// One device merged an invoice into a bank entry while the other only confirmed it: the merge
    /// stays, or the invoice would be counted twice.
    private static func keepingMerge(_ mine: String, _ theirs: String) -> String? {
        guard let local = object(mine), let remote = object(theirs) else { return nil }
        let (here, there) = (local["pairedWith"] != nil, remote["pairedWith"] != nil)
        guard here != there else { return nil }
        var kept = here ? local : remote
        if (here ? remote : local)["confirmed"] as? Bool == true { kept["confirmed"] = true }
        return text(kept)
    }

    /// Both devices spent from one advance: what each used adds up, never past its amount.
    private static func bothUsed(_ base: String?, _ mine: String, _ theirs: String) -> String? {
        guard let local = object(mine), var remote = object(theirs) else { return nil }
        func used(_ value: [String: Any]?) -> Int64 { (value?["usedMinor"] as? NSNumber)?.int64Value ?? 0 }
        let amount = (remote["amountMinor"] as? NSNumber)?.int64Value ?? 0
        remote["usedMinor"] = max(0, min(amount, used(remote) + used(local) - used(object(base))))
        return text(remote)
    }

    /// `local` as it should take part in a merge: what a newer app wrote and this one cannot read is
    /// left as it was in `base`, so that it is neither deleted nor stripped from the other devices.
    public static func keepingUnknown(_ local: SyncItems, base: SyncItems) -> SyncItems {
        var result = local
        for (key, stored) in base {
            guard let readable = rewritten(key, stored) else {
                if result[key] == nil { result[key] = stored }
                continue
            }
            guard readable != stored, let mine = result[key] else { continue }
            if mine == readable { result[key] = stored; continue }
            guard let full = object(stored), let known = object(readable), var changed = object(mine) else { continue }
            for (name, value) in full where known[name] == nil { changed[name] = value }
            result[key] = text(changed) ?? mine
        }
        return result
    }

    /// The item as this version would write it back; nil when it cannot read it.
    private static func rewritten(_ key: String, _ value: String) -> String? {
        func again<T: Codable>(_ type: T.Type) -> String? {
            guard let item = try? JSONDecoder().decode(T.self, from: Data(value.utf8)) else { return nil }
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            return (try? encoder.encode(item)).map { String(decoding: $0, as: UTF8.self) }
        }
        switch key.prefix { $0 != ":" } {
        case "ledger": return again(Ledger.self)
        case "account": return again(Account.self)
        case "category": return again(LedgerCategory.self)
        case "tx": return again(Transaction.self)
        case "budget": return again(BudgetItem.self)
        case "sub": return again(Subscription.self)
        case "jar": return again(SavingsJar.self)
        case "loan": return again(Loan.self)
        case "claim": return again(ClaimSheet.self)
        case "advance": return again(Advance.self)
        case "reimbursement": return again(Reimbursement.self)
        case "holding": return again(Holding.self)
        case "saverule": return again(BudgetSaveRule.self)
        case "pool": return again(BudgetPool.self)
        case "addon": return again(AddonTemplate.self)
        case "rule": return again(AutoRule.self)
        case "importrule": return again(ImportRule.self)
        case "import": return again(ImportRecord.self)
        case "rate": return Double(value).map { String($0) }
        default: return nil
        }
    }

    private static func object(_ text: String?) -> [String: Any]? {
        text.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    }

    private static func text(_ object: [String: Any]) -> String? {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]))
            .map { String(decoding: $0, as: UTF8.self) }
    }

    /// Both devices changed a loan, claim or holding: keep the remote fields and every record either side
    /// added (SMB syncs repayments and trades as rows of their own).
    private static func union(_ base: String?, _ mine: String, _ theirs: String, list: String) -> String? {
        func rows(_ value: [String: Any]?) -> [[String: Any]] { value?[list] as? [[String: Any]] ?? [] }
        func ids(_ value: [String: Any]?) -> Set<String> { Set(rows(value).compactMap { $0["id"] as? String }) }
        guard let local = object(mine), var remote = object(theirs) else { return nil }
        let old = object(base)
        let before = ids(old), here = ids(local), there = ids(remote)
        var merged = rows(remote).filter { row in
            guard let id = row["id"] as? String else { return true }
            return !before.contains(id) || here.contains(id)
        }
        merged += rows(local).filter { row in
            guard let id = row["id"] as? String else { return false }
            return !there.contains(id) && !before.contains(id)
        }
        remote[list] = merged
        return text(remote)
    }
}

extension LedgerBook {
    public func syncItems(ledgerId: String) -> SyncItems {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var items = SyncItems()
        func put<T: Encodable>(_ kind: String, _ values: [T], _ id: (T) -> String) {
            for value in values {
                guard let data = try? encoder.encode(value) else { continue }
                items["\(kind):\(id(value))"] = String(decoding: data, as: UTF8.self)
            }
        }
        put("ledger", ledgers.filter { $0.id == ledgerId }, \.id)
        put("account", accounts.filter { $0.ledgerId == ledgerId }, \.id)
        put("category", categories.filter { $0.ledgerId == ledgerId }, \.id)
        put("tx", transactions.filter { $0.ledgerId == ledgerId }, \.id)
        put("budget", (budgetItems ?? []).filter { $0.ledgerId == ledgerId }, \.id)
        put("sub", (subscriptions ?? []).filter { $0.ledgerId == ledgerId }, \.id)
        put("jar", (jars ?? []).filter { $0.ledgerId == ledgerId }, \.id)
        put("loan", (loans ?? []).filter { $0.ledgerId == ledgerId }, \.id)
        put("claim", (claims ?? []).filter { $0.ledgerId == ledgerId }, \.id)
        put("advance", (advances ?? []).filter { $0.ledgerId == ledgerId }, \.id)
        put("reimbursement", (reimbursements ?? []).filter { $0.ledgerId == ledgerId }, \.id)
        put("holding", (holdings ?? []).filter { $0.ledgerId == ledgerId }, \.id)
        put("saverule", (budgetSaveRules ?? []).filter { $0.ledgerId == ledgerId }, \.id)
        put("pool", (budgetPools ?? []).filter { $0.ledgerId == ledgerId }, \.id)
        put("addon", (addons ?? []).filter { $0.ledgerId == ledgerId }, \.id)
        put("rule", (autoRules ?? []).filter { $0.ledgerId == ledgerId }, \.id)
        put("importrule", (importRules ?? []).filter { $0.ledgerId == ledgerId }, \.id)
        put("import", (importLog ?? []).filter { $0.ledgerId == ledgerId }, \.id)
        // Rates the ledger's foreign accounts need on another device.
        for code in Set(accounts.filter { $0.ledgerId == ledgerId }.map(\.currencyCode)) where code != Self.baseCurrency {
            if let rate = rates?[code] { items["rate:\(code)"] = String(rate) }
        }
        return items
    }

    /// Replaces the ledger's contents with `items`, keeping the existing order of rows that survive.
    /// `joinSides`: off for a ledger several people write, where equal amounts may be two purchases.
    public mutating func applySync(_ items: SyncItems, ledgerId: String, joinSides: Bool = true, learn: Bool = true) {
        let decoder = JSONDecoder()
        var byKind: [String: [String: String]] = [:]
        for (key, value) in items {
            let parts = key.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            byKind[String(parts[0]), default: [:]][String(parts[1])] = value
        }
        func merged<T: Decodable>(_ kind: String, _ current: [T], _ id: (T) -> String, _ owner: (T) -> String) -> [T] {
            var incoming = (byKind[kind] ?? [:]).compactMapValues {
                try? decoder.decode(T.self, from: Data($0.utf8))
            }
            var out: [T] = []
            for value in current {
                if owner(value) != ledgerId { out.append(value) }
                else if let next = incoming.removeValue(forKey: id(value)) { out.append(next) }
            }
            return out + incoming.sorted { $0.key < $1.key }.map(\.value)
        }
        let known = Set(transactions.filter { $0.ledgerId == ledgerId }.map(\.id))
        ledgers = merged("ledger", ledgers, \.id, \.id)
        accounts = merged("account", accounts, \.id, \.ledgerId)
        categories = merged("category", categories, \.id, \.ledgerId)
        transactions = merged("tx", transactions, \.id, \.ledgerId)
        func optional<T: Decodable>(_ kind: String, _ current: [T]?, _ id: (T) -> String, _ owner: (T) -> String) -> [T]? {
            let next = merged(kind, current ?? [], id, owner)
            return current == nil && next.isEmpty ? nil : next
        }
        budgetItems = optional("budget", budgetItems, \.id, \.ledgerId)
        subscriptions = optional("sub", subscriptions, \.id, \.ledgerId)
        jars = optional("jar", jars, \.id, \.ledgerId)
        loans = optional("loan", loans, \.id, \.ledgerId)
        claims = optional("claim", claims, \.id, \.ledgerId)
        advances = optional("advance", advances, \.id, \.ledgerId)
        reimbursements = optional("reimbursement", reimbursements, \.id, \.ledgerId)
        holdings = optional("holding", holdings, \.id, \.ledgerId)
        budgetSaveRules = optional("saverule", budgetSaveRules, \.id, \.ledgerId)
        budgetPools = optional("pool", budgetPools, \.id, \.ledgerId)
        addons = optional("addon", addons, \.id, \.ledgerId)
        autoRules = optional("rule", autoRules, \.id, \.ledgerId)
        importRules = optional("importrule", importRules, \.id, \.ledgerId)
        importLog = optional("import", importLog, \.id, \.ledgerId)
        for (code, text) in byKind["rate"] ?? [:] {
            guard let rate = Double(text) else { continue }
            var all = rates ?? [:]
            all[code] = rate
            rates = all
        }
        for index in (loans ?? []).indices where loans![index].ledgerId == ledgerId {
            try? resplitLoan(at: index)
        }
        dropMergedInvoices()
        if joinSides { mergeAcrossDevices(ledgerId: ledgerId, known: known, learn: learn) }
    }
}
