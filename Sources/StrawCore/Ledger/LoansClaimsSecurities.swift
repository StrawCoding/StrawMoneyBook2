import Foundation

// MARK: - Models

public struct LoanPayment: Codable, Equatable, Identifiable {
    public let id: String
    public var dayKey: String
    public var accountId: String
    public var principalMinor: MinorAmount
    public var interestMinor: MinorAmount
}

public struct Loan: Codable, Equatable, Identifiable {
    public let id: String
    public let ledgerId: String
    public var counterparty: String
    /// true = money lent out, false = money borrowed.
    public var isLend: Bool
    public var principalMinor: MinorAmount
    public var dayKey: String
    public var accountId: String
    public var note: String
    public var payments: [LoanPayment]

    public var paidPrincipalMinor: MinorAmount { payments.reduce(0) { saturatingAdd($0, $1.principalMinor) } }
    public var outstandingMinor: MinorAmount { max(0, principalMinor - paidPrincipalMinor) }
    var direction: LoanDirection { isLend ? .lend : .borrow }
}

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

public struct SecurityTrade: Codable, Equatable, Identifiable {
    public let id: String
    public var dayKey: String
    public var isBuy: Bool
    public var quantity: Double
    public var priceMajor: Double
    public var feeMinor: MinorAmount
    public var accountId: String
}

public struct Holding: Codable, Equatable, Identifiable {
    public let id: String
    public let ledgerId: String
    public var symbol: String
    public var name: String
    /// Entered by hand: SMB2 does not fetch quotes.
    public var priceMajor: Double?
    public var priceDay: String?
    public var trades: [SecurityTrade]

    public var quantity: Double { trades.reduce(0) { $0 + ($1.isBuy ? $1.quantity : -$1.quantity) } }

    /// Average cost of the shares still held, including buy fees.
    public var costMinor: MinorAmount {
        var held = 0.0, cost = 0.0
        for trade in trades.sorted(by: { $0.dayKey < $1.dayKey }) {
            if trade.isBuy {
                held += trade.quantity
                cost += trade.quantity * trade.priceMajor * 100 + Double(trade.feeMinor)
            } else if held > 0 {
                cost -= cost * min(1, trade.quantity / held)
                held -= trade.quantity
            }
        }
        return (try? Minor.normalize(max(0, cost))) ?? 0
    }

    public var marketValueMinor: MinorAmount {
        guard let price = priceMajor else { return costMinor }
        return (try? Minor.normalize(max(0, quantity) * price * 100)) ?? 0
    }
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

    private func checkAmount(_ amount: MinorAmount) throws {
        guard amount > 0 else { throw StrawCoreError("金額必須大於 0") }
        guard amount <= Self.maxAmountMinor else { throw LedgerBookError.amountTooLarge }
    }

    // MARK: Loans

    public mutating func addLoan(id: String = UUID().uuidString, ledgerId: String, counterparty: String,
                                 isLend: Bool, principalMinor: MinorAmount, dayKey: String, accountId: String,
                                 note: String = "") throws {
        let name = try Self.cleanName(counterparty)
        try checkAmount(principalMinor)
        let loan = Loan(id: id, ledgerId: ledgerId, counterparty: name, isLend: isLend, principalMinor: principalMinor,
                        dayKey: dayKey, accountId: accountId, note: note, payments: [])
        let signed = try LoanPolicy.openPrincipal(direction: loan.direction, principalMinor: Double(principalMinor))
        try upsertAdjust(id: "loan-\(id)", ledgerId: ledgerId, accountId: accountId, signedMinor: signed,
                         dayKey: dayKey, note: "\(isLend ? "借出" : "借入") \(name)")
        loans = (loans ?? []) + [loan]
    }

    /// Records a repayment: principal moves cash, interest counts as income (lend) or expense (borrow).
    public mutating func repayLoan(loanId: String, principalMinor: MinorAmount, interestMinor: MinorAmount,
                                   dayKey: String, accountId: String, id: String = UUID().uuidString) throws {
        var list = loans ?? []
        guard let i = list.firstIndex(where: { $0.id == loanId }) else { throw LedgerBookError.notFound("借貸") }
        let loan = list[i]
        guard principalMinor >= 0, interestMinor >= 0, principalMinor > 0 || interestMinor > 0 else {
            throw StrawCoreError("金額必須大於 0")
        }
        guard principalMinor <= loan.outstandingMinor else { throw StrawCoreError(LoanPolicy.overpaymentMessage) }
        guard interestMinor <= Self.maxAmountMinor else { throw LedgerBookError.amountTooLarge }
        let signed = try LoanPolicy.repaymentPrincipal(direction: loan.direction, componentMinor: Double(principalMinor))
        try upsertAdjust(id: "pay-\(id)", ledgerId: loan.ledgerId, accountId: accountId, signedMinor: signed,
                         dayKey: dayKey, note: "\(loan.isLend ? "收回" : "償還") \(loan.counterparty)")
        if interestMinor > 0 {
            append(Transaction(id: "int-\(id)", ledgerId: loan.ledgerId, accountId: accountId, categoryId: "",
                               kind: loan.isLend ? .income : .expense,
                               amountMinor: loan.isLend ? interestMinor : -interestMinor,
                               dayKey: dayKey, note: "利息 \(loan.counterparty)", includeInBudget: false))
        }
        list[i].payments.append(LoanPayment(id: id, dayKey: dayKey, accountId: accountId,
                                            principalMinor: principalMinor, interestMinor: interestMinor))
        loans = list
    }

    /// Removes the loan together with every cash movement it created.
    public mutating func deleteLoan(id: String) {
        guard let loan = (loans ?? []).first(where: { $0.id == id }) else { return }
        removeTransaction(id: "loan-\(id)")
        for payment in loan.payments {
            removeTransaction(id: "pay-\(payment.id)")
            removeTransaction(id: "int-\(payment.id)")
        }
        loans = (loans ?? []).filter { $0.id != id }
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

    // MARK: Securities

    public mutating func addHolding(id: String = UUID().uuidString, ledgerId: String, symbol: String, name: String) throws {
        guard ledgers.contains(where: { $0.id == ledgerId }) else { throw LedgerBookError.notFound("帳本") }
        holdings = (holdings ?? []) + [Holding(id: id, ledgerId: ledgerId, symbol: try Self.cleanName(symbol).uppercased(),
                                               name: name.trimmingCharacters(in: .whitespacesAndNewlines), trades: [])]
    }

    public mutating func trade(holdingId: String, isBuy: Bool, quantity: Double, priceMajor: Double,
                               feeMinor: MinorAmount, dayKey: String, accountId: String,
                               id: String = UUID().uuidString) throws {
        var list = holdings ?? []
        guard let i = list.firstIndex(where: { $0.id == holdingId }) else { throw LedgerBookError.notFound("持股") }
        guard quantity.isFinite, quantity > 0, priceMajor.isFinite, priceMajor > 0, feeMinor >= 0,
              feeMinor <= Self.maxAmountMinor else { throw StrawCoreError("數量與價格必須大於 0") }
        guard isBuy || quantity <= list[i].quantity + 1e-9 else { throw StrawCoreError("賣出數量超過持有數量") }
        let gross = try Minor.normalize(quantity * priceMajor * 100)
        guard gross <= Self.maxAmountMinor else { throw LedgerBookError.amountTooLarge }
        try upsertAdjust(id: "trade-\(id)", ledgerId: list[i].ledgerId, accountId: accountId,
                         signedMinor: isBuy ? -(gross + feeMinor) : gross - feeMinor, dayKey: dayKey,
                         note: "\(isBuy ? "買入" : "賣出") \(list[i].symbol)")
        list[i].trades.append(SecurityTrade(id: id, dayKey: dayKey, isBuy: isBuy, quantity: quantity,
                                            priceMajor: priceMajor, feeMinor: feeMinor, accountId: accountId))
        if list[i].priceMajor == nil { list[i].priceMajor = priceMajor; list[i].priceDay = dayKey }
        holdings = list
    }

    public mutating func setPrice(holdingId: String, priceMajor: Double, day: String) throws {
        var list = holdings ?? []
        guard let i = list.firstIndex(where: { $0.id == holdingId }) else { throw LedgerBookError.notFound("持股") }
        guard priceMajor.isFinite, priceMajor >= 0, priceMajor < 1e11 else { throw StrawCoreError("價格格式錯誤") }
        list[i].priceMajor = priceMajor
        list[i].priceDay = day
        holdings = list
    }

    public mutating func deleteHolding(id: String) {
        for trade in (holdings ?? []).first(where: { $0.id == id })?.trades ?? [] {
            removeTransaction(id: "trade-\(trade.id)")
        }
        holdings = (holdings ?? []).filter { $0.id != id }
    }
}
