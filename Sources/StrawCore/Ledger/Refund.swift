import Foundation

// SMB `transaction.service.js` createRefundAdjustment.

extension LedgerBook {
    public func refund(of id: String) -> Transaction? { transactions.first { $0.refundSourceId == id } }

    /// Money returned for an income or expense. It is not income and stays out of budget and analysis.
    public mutating func addRefund(of sourceId: String, amountMinor: MinorAmount? = nil, accountId: String? = nil,
                                   dayKey: String) throws {
        guard let source = transactions.first(where: { $0.id == sourceId }) else { throw LedgerBookError.notFound("原始交易") }
        guard source.kind == .expense || source.kind == .income else { throw StrawCoreError("只有收入或支出可以建立退款") }
        guard !isManaged(sourceId) else { throw StrawCoreError("此交易不可建立退款") }
        guard refund(of: sourceId) == nil else { throw StrawCoreError("此交易已建立退款") }
        let full = abs(source.amountMinor)
        let value = amountMinor ?? full
        guard value > 0 else { throw StrawCoreError("退款扣除金額必須大於 0") }
        guard value <= full else { throw StrawCoreError("退款扣除金額不可超過原始交易金額") }
        let target = accountId ?? source.accountId
        func currency(_ id: String) -> String? { accounts.first { $0.id == id && $0.ledgerId == source.ledgerId }?.currencyCode }
        guard let from = currency(source.accountId), let to = currency(target) else {
            throw LedgerBookError.notFound("退款帳戶")
        }
        guard !(jars ?? []).contains(where: { $0.id == target }) else { throw StrawCoreError("退款帳戶不可為存錢罐") }
        guard from == to else { throw StrawCoreError("退款帳戶幣別必須與原交易帳戶一致") }
        guard CivilDate(dayKey: dayKey) != nil else { throw LedgerBookError.invalidDay(dayKey) }
        var tx = Transaction(id: "refund-\(sourceId)", ledgerId: source.ledgerId, accountId: target, categoryId: "",
                             kind: .adjust, amountMinor: source.amountMinor < 0 ? value : -value, dayKey: dayKey,
                             note: "退款" + (source.note.isEmpty ? "" : "：\(source.note)"),
                             includeInBudget: false, includeInAnalysis: false)
        tx.rate = source.rate
        tx.refundOf = sourceId
        append(tx)
    }
}
