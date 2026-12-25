import Foundation

/// One row of a claim sheet as SMB's detail page and PDF show it.
public struct ClaimItem: Equatable, Identifiable {
    public enum Source: Equatable { case manual, reimbursement, loan, advance }
    public let id: String
    public var title: String
    public var source: Source
    public var isIncome: Bool
    public var categoryId: String?
    public var dayKey: String?
    public var amountMinor: MinorAmount
    /// 已回寫: how much of the money received has reached this item.
    public var settledMinor: MinorAmount
    /// The imported expense's note (報銷備註).
    public var note: String
    public var remainingMinor: MinorAmount { max(0, amountMinor - settledMinor) }
}

extension LedgerBook {
    /// Items in the order money is applied to them: imported expenses first, then the other lines.
    public func claimItems(_ sheet: ClaimSheet) -> [ClaimItem] {
        let ids = Set(sheet.transactionIds)
        var byId: [String: Transaction] = [:]
        for tx in transactions where ids.contains(tx.id) { byId[tx.id] = tx }
        var items: [ClaimItem] = sheet.transactionIds.compactMap { id in
            guard let tx = byId[id] else { return nil }
            let category = categories.first { $0.id == tx.categoryId }
            return ClaimItem(id: id, title: category?.name ?? "", source: .reimbursement, isIncome: false,
                             categoryId: tx.categoryId, dayKey: tx.dayKey, amountMinor: claimAmount(sheet, tx),
                             settledMinor: 0, note: tx.note)
        }
        for line in sheet.lines ?? [] {
            var source = ClaimItem.Source.manual
            if line.loanId != nil { source = .loan } else if line.isAdvance == true { source = .advance }
            let income: Bool = source == .loan || line.isIncome == true
            items.append(ClaimItem(id: line.id, title: line.title, source: source, isIncome: income,
                                   categoryId: line.categoryId, dayKey: line.dayKey ?? sheet.createdDay,
                                   amountMinor: line.amountMinor, settledMinor: 0, note: ""))
        }
        if let order = sheet.order {
            let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
            items = items.enumerated()
                .sorted { (rank[$0.element.id] ?? order.count, $0.offset) < (rank[$1.element.id] ?? order.count, $1.offset) }
                .map(\.element)
        }
        var paid = claimPaid(sheet)
        for i in items.indices {
            items[i].settledMinor = max(0, min(paid, items[i].amountMinor))
            paid -= items[i].settledMinor
        }
        return items
    }

    /// Money still to come on open claim sheets that nothing else in the total already counts:
    /// manual items, and imported expenses a partial receipt has taken out of 待報銷.
    /// Lent loans are receivables already; advances are held for others.
    public func openClaimExtraMinor(ledgerId: String) -> MinorAmount {
        let pending = Set(pendingReimbursements(ledgerId: ledgerId).map(\.id))
        var total: MinorAmount = 0
        for sheet in claims ?? [] where sheet.ledgerId == ledgerId && sheet.paidDay == nil && sheet.status != "rejected" {
            for item in claimItems(sheet)
            where item.source == .manual || (item.source == .reimbursement && !pending.contains(item.id)) {
                total = saturatingAdd(total, item.remainingMinor)
            }
        }
        return total
    }

    /// How much of a receipt of `amountMinor` could be covered by advances: the imported expenses it reaches.
    public func claimOffsettable(_ sheet: ClaimSheet, receiving amountMinor: MinorAmount) -> MinorAmount {
        var left = amountMinor
        var result: MinorAmount = 0
        for item in claimItems(sheet) {
            let part = max(0, min(left, item.remainingMinor))
            left -= part
            if item.source == .reimbursement { result += part }
        }
        return result
    }
}
