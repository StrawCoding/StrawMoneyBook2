import Foundation

// SMB `reimbursement.service.js`: a reimbursable expense is settled on its own, or through a claim sheet.

/// What happened to one reimbursable expense; `id` is the expense's id.
public struct Reimbursement: Codable, Equatable, Identifiable {
    public let id: String
    public let ledgerId: String
    /// Amount to claim when it differs from the expense (SMB `reimburse_target_minor`).
    public var targetMinor: MinorAmount? = nil
    public var settledDay: String? = nil
    public var accountId: String? = nil
    /// Money received; the rest of the settled amount came from advances.
    public var cashMinor: MinorAmount? = nil
    public var advances: [String: MinorAmount]? = nil
    public var settled: Bool { settledDay != nil }
}

extension LedgerBook {

    public func reimbursement(_ transactionId: String) -> Reimbursement? {
        (reimbursements ?? []).first { $0.id == transactionId }
    }

    public func claimableMinor(_ tx: Transaction) -> MinorAmount {
        // Money already refunded by the shop is not owed to the user any more.
        let back = transactions.first { $0.refundSourceId == tx.id }.map { abs($0.baseMinor) } ?? 0
        if let target = reimbursement(tx.id)?.targetMinor {
            return back == 0 ? target : min(target, max(0, abs(tx.baseMinor) - back))
        }
        guard tx.baseMinor != .min else { return .max }
        // SMB `reimbursementOriginalMinor`: add-on fees in the note are not claimed back.
        let addon = Int64((Double(AddonNote.deltaMinor(tx.note)) * (tx.rate ?? 1)).rounded())
        return max(0, abs(tx.baseMinor) - addon - back)
    }

    /// Expenses that money received on a claim sheet has already reached, oldest item first.
    func claimPaidTransactionIds() -> Set<String> {
        var ids = Set<String>()
        for sheet in claims ?? [] {
            if sheet.paidDay != nil { ids.formUnion(sheet.transactionIds); continue }
            guard claimPaid(sheet) > 0 else { continue }
            ids.formUnion(claimItems(sheet).filter { $0.source == .reimbursement && $0.settledMinor > 0 }.map(\.id))
        }
        return ids
    }

    private func reimbursableExpenses(ledgerId: String) -> [Transaction] {
        transactions
            .filter { $0.ledgerId == ledgerId && $0.kind == .expense && $0.isReimbursable == true }
            .sorted { $0.dayKey > $1.dayKey }
    }

    /// 待報銷.
    public func pendingReimbursements(ledgerId: String) -> [Transaction] {
        let paid = claimPaidTransactionIds()
        return reimbursableExpenses(ledgerId: ledgerId).filter {
            reimbursement($0.id)?.settled != true && !paid.contains($0.id) && claimableMinor($0) > 0
        }
    }

    /// 已報銷.
    public func reimbursedExpenses(ledgerId: String) -> [Transaction] {
        let paid = claimPaidTransactionIds()
        return reimbursableExpenses(ledgerId: ledgerId).filter {
            reimbursement($0.id)?.settled == true || paid.contains($0.id)
        }
    }

    private func requirePending(_ transactionId: String) throws -> Transaction {
        guard let tx = transactions.first(where: { $0.id == transactionId }) else { throw LedgerBookError.notFound("交易") }
        guard tx.kind == .expense, tx.isReimbursable == true else { throw StrawCoreError("此交易不是可報銷項目") }
        guard reimbursement(tx.id)?.settled != true, !claimPaidTransactionIds().contains(tx.id) else {
            throw StrawCoreError("這筆支出已報銷")
        }
        return tx
    }

    private mutating func upsertReimbursement(_ record: Reimbursement) {
        var list = reimbursements ?? []
        if let i = list.firstIndex(where: { $0.id == record.id }) { list[i] = record } else { list.append(record) }
        reimbursements = list
    }

    /// Takes an expense off sheets that have no money recorded yet.
    private mutating func dropFromUnpaidClaims(_ transactionId: String) {
        var list = claims ?? []
        for i in list.indices where claimPaid(list[i]) == 0 { list[i].transactionIds.removeAll { $0 == transactionId } }
        if claims != nil { claims = list }
    }

    /// nil goes back to the full expense; 0 means there is nothing to claim.
    public mutating func setReimbursementTarget(transactionId: String, targetMinor: MinorAmount?) throws {
        let tx = try requirePending(transactionId)
        if let targetMinor, targetMinor < 0 || targetMinor > Self.maxAmountMinor {
            throw StrawCoreError("報銷金額必須為大於或等於 0 的數字")
        }
        var record = reimbursement(tx.id) ?? Reimbursement(id: tx.id, ledgerId: tx.ledgerId)
        record.targetMinor = targetMinor
        upsertReimbursement(record)
        if targetMinor == 0 { dropFromUnpaidClaims(tx.id) }
    }

    /// Spends advances first; only what is left is new money in `accountId`.
    public mutating func settleExpense(transactionId: String, amountMinor: MinorAmount, accountId: String, day: String,
                                       advanceIds: [String] = []) throws {
        let tx = try requirePending(transactionId)
        try checkAmount(amountMinor)
        guard !(claims ?? []).contains(where: { $0.transactionIds.contains(tx.id) && claimPaid($0) > 0 }) else {
            throw StrawCoreError("這筆支出在收款中的請款單上，請從請款單收款")
        }
        guard CivilDate(dayKey: day) != nil else { throw LedgerBookError.invalidDay(day) }
        var copy = self
        let (used, cash) = copy.spendAdvances(advanceIds, ledgerId: tx.ledgerId, upTo: amountMinor)
        if cash > 0 {
            try copy.upsertAdjust(id: "reim-\(tx.id)", ledgerId: tx.ledgerId, accountId: accountId, signedMinor: cash,
                                  dayKey: day, note: "報銷入帳")
        }
        var record = copy.reimbursement(tx.id) ?? Reimbursement(id: tx.id, ledgerId: tx.ledgerId)
        record.settledDay = day
        record.accountId = cash > 0 ? accountId : nil
        record.cashMinor = cash
        record.advances = used.isEmpty ? nil : used
        copy.upsertReimbursement(record)
        copy.dropFromUnpaidClaims(tx.id)
        self = copy
    }

    public mutating func cancelSettlement(transactionId: String) {
        guard var record = reimbursement(transactionId), record.settled else { return }
        removeTransaction(id: "reim-\(transactionId)")
        restoreAdvances(record.advances)
        record.settledDay = nil
        record.accountId = nil
        record.cashMinor = nil
        record.advances = nil
        upsertReimbursement(record)
    }

    mutating func spendAdvances(_ ids: [String], ledgerId: String, upTo amount: MinorAmount)
        -> (used: [String: MinorAmount], rest: MinorAmount) {
        var used: [String: MinorAmount] = [:]
        var rest = amount
        var pool = advances ?? []
        for id in ids where rest > 0 {
            guard let i = pool.firstIndex(where: { $0.id == id && $0.ledgerId == ledgerId }) else { continue }
            let part = min(pool[i].availableMinor, rest)
            guard part > 0 else { continue }
            pool[i].usedMinor += part
            used[id] = part
            rest -= part
        }
        if !used.isEmpty { advances = pool }
        return (used, rest)
    }

    mutating func restoreAdvances(_ used: [String: MinorAmount]?) {
        for (id, amount) in used ?? [:] {
            if let i = (advances ?? []).firstIndex(where: { $0.id == id }) {
                advances![i].usedMinor = max(0, advances![i].usedMinor - amount)
            }
        }
    }
}
