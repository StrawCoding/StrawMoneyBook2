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
    /// draft, submitted, in_review, approved or rejected; "paid" follows from `paidDay`.
    public var status: String? = nil
    public var payments: [ClaimPayment]? = nil
}

public struct ClaimPayment: Codable, Equatable, Identifiable {
    public let id: String
    public var dayKey: String
    public var accountId: String
    public var amountMinor: MinorAmount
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
        return (claims ?? []).filter { $0.ledgerId == ledgerId && $0.paidDay == nil && $0.status != "rejected" }
            .reduce(unclaimed) { saturatingAdd($0, claimRemaining($1)) }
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

    public func claimPaid(_ sheet: ClaimSheet) -> MinorAmount {
        sheet.paidDay != nil && sheet.payments == nil ? claimTotal(sheet)
            : (sheet.payments ?? []).reduce(0) { saturatingAdd($0, $1.amountMinor) }
    }

    public func claimRemaining(_ sheet: ClaimSheet) -> MinorAmount { max(0, claimTotal(sheet) - claimPaid(sheet)) }

    /// draft → submitted → in_review → approved, or rejected.
    public mutating func setClaimStatus(id: String, to status: String) throws {
        let allowed: [String: [String]] = [
            "draft": ["submitted"], "submitted": ["in_review", "draft"],
            "in_review": ["approved", "rejected"], "approved": ["rejected"], "rejected": ["draft"],
        ]
        var list = claims ?? []
        guard let i = list.firstIndex(where: { $0.id == id }), claimPaid(list[i]) == 0 else {
            throw StrawCoreError("已有入帳紀錄，無法變更狀態")
        }
        let current = list[i].status ?? "draft"
        guard allowed[current]?.contains(status) == true else { throw StrawCoreError("狀態不可由 \(current) 轉為 \(status)") }
        list[i].status = status
        claims = list
    }

    /// Receives all or part of what is left. Recording money moves an unreviewed sheet forward.
    public mutating func payClaim(id: String, accountId: String, day: String, amountMinor: MinorAmount? = nil,
                                  paymentId: String = UUID().uuidString) throws {
        var list = claims ?? []
        guard let i = list.firstIndex(where: { $0.id == id && $0.paidDay == nil }) else {
            throw LedgerBookError.notFound("未收款的請款單")
        }
        guard list[i].status != "rejected" else { throw StrawCoreError("已退回的請款單不能入帳") }
        let remaining = claimRemaining(list[i])
        let value = amountMinor ?? remaining
        guard value > 0 else { throw StrawCoreError("入帳金額必須大於 0") }
        guard value <= remaining else { throw StrawCoreError("入帳金額不可超過剩餘未收") }
        try upsertAdjust(id: "claim-\(id)-\(paymentId)", ledgerId: list[i].ledgerId, accountId: accountId,
                         signedMinor: value, dayKey: day, note: "請款收款 \(list[i].title)")
        list[i].payments = (list[i].payments ?? []) + [ClaimPayment(id: paymentId, dayKey: day, accountId: accountId,
                                                                    amountMinor: value)]
        list[i].status = "approved"
        if value == remaining {
            list[i].paidDay = day
            list[i].paidAccountId = accountId
        }
        claims = list
    }

    public mutating func deleteClaim(id: String) {
        removeTransaction(id: "claim-\(id)")
        for payment in (claims ?? []).first(where: { $0.id == id })?.payments ?? [] {
            removeTransaction(id: "claim-\(id)-\(payment.id)")
        }
        claims = (claims ?? []).filter { $0.id != id }
    }
}
