import Foundation

// SMB analysis by account, search-page batch edit, account group rename and draft claim editing.

public enum NoteEdit: Equatable {
    case replace(String), append(String), clear
}

extension LedgerBook {
    /// Expense or income per account, largest first. `categoryId` of each share holds the account id.
    public func accountBreakdown(ledgerId: String, kind: CategoryKind, range: DayRange)
        -> (total: MinorAmount, shares: [CategoryShare]) {
        let wanted: TransactionKind = kind == .income ? .income : .expense
        var sums: [String: (MinorAmount, Int)] = [:]
        var total: MinorAmount = 0
        for tx in transactions where tx.ledgerId == ledgerId && tx.kind == wanted
            && tx.includeInAnalysis != false && range.contains(tx.dayKey) {
            let magnitude = tx.baseMinor == .min ? .max : abs(tx.baseMinor)
            let old = sums[tx.accountId] ?? (0, 0)
            sums[tx.accountId] = (saturatingAdd(old.0, magnitude), old.1 + 1)
            total = saturatingAdd(total, magnitude)
        }
        let shares = sums.map {
            CategoryShare(categoryId: $0.key, amountMinor: $0.value.0, count: $0.value.1,
                          ratio: total > 0 ? Double($0.value.0) / Double(total) : 0)
        }
        .sorted { ($0.amountMinor, $1.categoryId) > ($1.amountMinor, $0.categoryId) }
        return (total, shares)
    }

    /// Changes flags and notes of several entries. Entries managed elsewhere are skipped and counted.
    public mutating func batchEdit(ids: Set<String>, reimbursable: Bool? = nil, inBudget: Bool? = nil,
                                   inAnalysis: Bool? = nil, note: NoteEdit? = nil) -> Int {
        var changed = 0
        for i in transactions.indices where ids.contains(transactions[i].id) {
            var tx = transactions[i]
            guard !isManaged(tx.id), !tx.id.hasPrefix("refund-") else { continue }
            if let reimbursable, tx.kind == .expense { tx.isReimbursable = reimbursable }
            if let inBudget { tx.includeInBudget = inBudget }
            if let inAnalysis { tx.includeInAnalysis = inAnalysis }
            switch note {
            case .replace(let text): tx.note = text
            case .append(let text): tx.note = tx.note.isEmpty ? text : tx.note + " " + text
            case .clear: tx.note = ""
            case nil: break
            }
            transactions[i] = tx
            changed += 1
        }
        return ids.count - changed
    }

    public mutating func renameAccountGroup(ledgerId: String, from old: String, to new: String) throws {
        let name = try Self.cleanName(new)
        for i in accounts.indices where accounts[i].ledgerId == ledgerId && accounts[i].group == old {
            accounts[i].group = name
        }
    }

    /// Only sheets that are still drafts (or were sent back) and have no money recorded can change.
    public mutating func updateClaim(id: String, title: String, transactionIds: [String], lines: [ClaimLine]) throws {
        var list = claims ?? []
        guard let i = list.firstIndex(where: { $0.id == id }) else { throw LedgerBookError.notFound("請款單") }
        guard ["draft", "rejected"].contains(list[i].status ?? "draft"), list[i].paidDay == nil,
              claimPaid(list[i]) == 0 else { throw StrawCoreError("只有草稿或已退回的請款單可以修改") }
        let name = try Self.cleanName(title)
        let available = Set(unclaimedExpenses(ledgerId: list[i].ledgerId).map(\.id) + list[i].transactionIds)
        guard !transactionIds.isEmpty || !lines.isEmpty, transactionIds.allSatisfy(available.contains) else {
            throw StrawCoreError("請選擇尚未請款的支出或新增明細")
        }
        for line in lines { try checkAmount(line.amountMinor) }
        list[i].title = name
        list[i].transactionIds = transactionIds
        list[i].lines = lines.isEmpty ? nil : lines
        claims = list
    }
}
