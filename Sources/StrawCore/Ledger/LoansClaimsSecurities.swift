import Foundation

// Claim sheets and the shared cash-movement helpers.

/// 請款單: reimbursable expenses grouped, later marked as paid.
public struct ClaimSheet: Codable, Equatable, Identifiable {
    public let id: String
    public let ledgerId: String
    public var title: String
    public var createdDay: String
    public var transactionIds: [String]
    public var paidDay: String?
    public var paidAccountId: String?
}

extension LedgerBook {

    // MARK: Internal money movements

    /// A signed cash movement that is neither income nor expense.
    mutating func upsertAdjust(id: String, ledgerId: String, accountId: String, signedMinor: MinorAmount,
                               dayKey: String, note: String) throws {
        guard accounts.contains(where: { $0.id == accountId && $0.ledgerId == ledgerId }) else {
            throw LedgerBookError.notFound("帳戶")
        }
        guard accounts.first(where: { $0.id == accountId })?.currencyCode == Self.baseCurrency else {
            throw StrawCoreError("借貸、請款與證券目前僅支援新台幣帳戶")
        }
        guard CivilDate(dayKey: dayKey) != nil else { throw LedgerBookError.invalidDay(dayKey) }
        removeTransaction(id: id)
        guard signedMinor != 0 else { return }
        append(Transaction(id: id, ledgerId: ledgerId, accountId: accountId, categoryId: "", kind: .adjust,
                           amountMinor: signedMinor, dayKey: dayKey, note: note))
    }

    func checkAmount(_ amount: MinorAmount) throws {
        guard amount > 0 else { throw StrawCoreError("金額必須大於 0") }
        guard amount <= Self.maxAmountMinor else { throw LedgerBookError.amountTooLarge }
    }

    // MARK: Claim sheets

    /// Reimbursable expenses that are not on any claim sheet yet.
    public func unclaimedExpenses(ledgerId: String) -> [Transaction] {
        let claimed = Set((claims ?? []).flatMap(\.transactionIds))
        return transactions
            .filter { $0.ledgerId == ledgerId && $0.kind == .expense && $0.isReimbursable == true && !claimed.contains($0.id) }
            .sorted { $0.dayKey > $1.dayKey }
    }

    public func claimTotal(_ sheet: ClaimSheet) -> MinorAmount {
        let ids = Set(sheet.transactionIds)
        return transactions.filter { ids.contains($0.id) }
            .reduce(0) { saturatingAdd($0, $1.baseMinor == .min ? .max : abs($1.baseMinor)) }
    }

    /// Money still owed to the user: unpaid reimbursable expenses, claimed or not.
    public func unreimbursedMinor(ledgerId: String) -> MinorAmount {
        let unclaimed = unclaimedExpenses(ledgerId: ledgerId)
            .reduce(MinorAmount(0)) { saturatingAdd($0, abs($1.baseMinor)) }
        return (claims ?? []).filter { $0.ledgerId == ledgerId && $0.paidDay == nil }
            .reduce(unclaimed) { saturatingAdd($0, claimTotal($1)) }
    }

    public mutating func createClaim(id: String = UUID().uuidString, ledgerId: String, title: String,
                                     transactionIds: [String], day: String) throws {
        let name = try Self.cleanName(title)
        let available = Set(unclaimedExpenses(ledgerId: ledgerId).map(\.id))
        guard !transactionIds.isEmpty, transactionIds.allSatisfy(available.contains) else {
            throw StrawCoreError("請選擇尚未請款的支出")
        }
        claims = (claims ?? []) + [ClaimSheet(id: id, ledgerId: ledgerId, title: name, createdDay: day,
                                              transactionIds: transactionIds)]
    }

    public mutating func payClaim(id: String, accountId: String, day: String) throws {
        var list = claims ?? []
        guard let i = list.firstIndex(where: { $0.id == id && $0.paidDay == nil }) else {
            throw LedgerBookError.notFound("未收款的請款單")
        }
        try upsertAdjust(id: "claim-\(id)", ledgerId: list[i].ledgerId, accountId: accountId,
                         signedMinor: claimTotal(list[i]), dayKey: day, note: "請款收款 \(list[i].title)")
        list[i].paidDay = day
        list[i].paidAccountId = accountId
        claims = list
    }

    public mutating func deleteClaim(id: String) {
        removeTransaction(id: "claim-\(id)")
        claims = (claims ?? []).filter { $0.id != id }
    }
}
