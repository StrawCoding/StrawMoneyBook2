import Foundation

// SMB `loan.service.js`.

public struct LoanPayment: Codable, Equatable, Identifiable {
    public let id: String
    public var dayKey: String
    public var accountId: String
    public var principalMinor: MinorAmount
    public var interestMinor: MinorAmount
    public var amountMinor: MinorAmount { saturatingAdd(principalMinor, interestMinor) }
}

public enum LoanStatus: String { case active, partial, settled }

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
    public var presetInterestMinor: MinorAmount? = nil
    public var dueDay: String? = nil
    /// Marked complete by hand even though something is still unpaid.
    public var closed: Bool? = nil
    /// SMB `status = void`: kept for the record, no longer owed. The cash entries stay.
    public var voided: Bool? = nil

    public var presetInterest: MinorAmount { presetInterestMinor ?? 0 }
    public var paidPrincipalMinor: MinorAmount { payments.reduce(0) { saturatingAdd($0, $1.principalMinor) } }
    public var paidInterestMinor: MinorAmount { payments.reduce(0) { saturatingAdd($0, $1.interestMinor) } }
    public var principalRemainingMinor: MinorAmount { max(0, principalMinor - paidPrincipalMinor) }
    public var remainingMinor: MinorAmount {
        closed == true || voided == true ? 0 : saturatingAdd(principalRemainingMinor, max(0, presetInterest - paidInterestMinor))
    }
    public var status: LoanStatus { remainingMinor == 0 ? .settled : payments.isEmpty ? .active : .partial }
    var direction: LoanDirection { isLend ? .lend : .borrow }
}

extension LedgerBook {
    public func loanTotals(ledgerId: String) -> (receivable: MinorAmount, payable: MinorAmount) {
        (loans ?? []).filter { $0.ledgerId == ledgerId }.reduce((0, 0)) { sum, loan in
            loan.isLend ? (saturatingAdd(sum.0, loan.remainingMinor), sum.1)
                        : (sum.0, saturatingAdd(sum.1, loan.remainingMinor))
        }
    }

    private func requireLoanAccount(_ accountId: String) throws {
        if (jars ?? []).contains(where: { $0.id == accountId }) { throw StrawCoreError("存錢罐不可直接作為借貸帳戶") }
    }

    private mutating func postOpening(_ loan: Loan) throws {
        let signed = try LoanPolicy.openPrincipal(direction: loan.direction, principalMinor: Double(loan.principalMinor))
        try upsertAdjust(id: "loan-\(loan.id)", ledgerId: loan.ledgerId, accountId: loan.accountId, signedMinor: signed,
                         dayKey: loan.dayKey, note: "\(loan.isLend ? "借出" : "借入") \(loan.counterparty)")
    }

    public mutating func addLoan(id: String = UUID().uuidString, ledgerId: String, counterparty: String,
                                 isLend: Bool, principalMinor: MinorAmount, presetInterestMinor: MinorAmount = 0,
                                 dayKey: String, dueDay: String? = nil, accountId: String, note: String = "") throws {
        let name = try Self.cleanName(counterparty)
        try checkAmount(principalMinor)
        guard presetInterestMinor >= 0, presetInterestMinor <= Self.maxAmountMinor else { throw LedgerBookError.amountTooLarge }
        try requireLoanAccount(accountId)
        let loan = Loan(id: id, ledgerId: ledgerId, counterparty: name, isLend: isLend, principalMinor: principalMinor,
                        dayKey: dayKey, accountId: accountId, note: note, payments: [],
                        presetInterestMinor: presetInterestMinor > 0 ? presetInterestMinor : nil, dueDay: dueDay)
        try postOpening(loan)
        loans = (loans ?? []) + [loan]
    }

    private func loanIndex(_ id: String) throws -> Int {
        guard let i = (loans ?? []).firstIndex(where: { $0.id == id }) else { throw LedgerBookError.notFound("借貸") }
        return i
    }

    /// Principal is paid first; anything above it counts as interest.
    public mutating func repayLoan(loanId: String, amountMinor: MinorAmount, dayKey: String, accountId: String,
                                   id: String = UUID().uuidString) throws {
        let i = try loanIndex(loanId)
        let loan = loans![i]
        try checkAmount(amountMinor)
        guard loan.status != .settled else { throw StrawCoreError("此借貸已結清") }
        if loan.presetInterest > 0 && amountMinor > loan.remainingMinor {
            throw StrawCoreError(LoanPolicy.overpaymentMessage)
        }
        try requireLoanAccount(accountId)
        let principal = min(amountMinor, loan.principalRemainingMinor)
        let interest = amountMinor - principal
        let signed = try LoanPolicy.repaymentPrincipal(direction: loan.direction, componentMinor: Double(principal))
        try upsertAdjust(id: "pay-\(id)", ledgerId: loan.ledgerId, accountId: accountId, signedMinor: signed,
                         dayKey: dayKey, note: "\(loan.isLend ? "收回" : "歸還") \(loan.counterparty)")
        if interest > 0 {
            let category = ensureCategory(ledgerId: loan.ledgerId, name: "借貸利息",
                                          kind: loan.isLend ? .income : .expense, icon: "fa-percent")
            append(Transaction(id: "int-\(id)", ledgerId: loan.ledgerId, accountId: accountId, categoryId: category,
                               kind: loan.isLend ? .income : .expense, amountMinor: loan.isLend ? interest : -interest,
                               dayKey: dayKey, note: "借貸利息：\(loan.counterparty)",
                               includeInBudget: false, includeInAnalysis: false))
        }
        loans![i].payments.append(LoanPayment(id: id, dayKey: dayKey, accountId: accountId,
                                              principalMinor: principal, interestMinor: interest))
    }

    static func sameName(_ a: String, _ b: String) -> Bool {
        func key(_ name: String) -> String { name.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        return key(a) == key(b)
    }

    /// One amount spread over a counterparty's open loans, earliest first.
    public mutating func repayLoans(ledgerId: String, counterparty: String, isLend: Bool, amountMinor: MinorAmount,
                                    dayKey: String, accountId: String) throws {
        let open = (loans ?? []).filter {
            $0.ledgerId == ledgerId && Self.sameName($0.counterparty, counterparty) && $0.isLend == isLend && $0.status != .settled
        }.sorted { $0.dayKey < $1.dayKey }
        try checkAmount(amountMinor)
        guard !open.isEmpty else { throw StrawCoreError("找不到可批量處理的借貸") }
        guard amountMinor <= open.reduce(0, { saturatingAdd($0, $1.remainingMinor) }) else {
            throw StrawCoreError("批量金額不可大於對象剩餘總額")
        }
        var copy = self
        var left = amountMinor
        for loan in open where left > 0 {
            let part = min(left, loan.remainingMinor)
            try copy.repayLoan(loanId: loan.id, amountMinor: part, dayKey: dayKey, accountId: accountId)
            left -= part
        }
        self = copy
    }

    public mutating func setLoanVoided(id: String, voided: Bool) throws {
        let i = try loanIndex(id)
        loans![i].voided = voided ? true : nil
    }

    public mutating func updateLoanPayment(loanId: String, paymentId: String, amountMinor: MinorAmount,
                                           dayKey: String, accountId: String) throws {
        let loan = loans![try loanIndex(loanId)]
        guard loan.voided != true else { throw StrawCoreError("已作廢借貸不可修改還款") }
        guard loan.payments.contains(where: { $0.id == paymentId }) else { throw LedgerBookError.notFound("還款紀錄") }
        var copy = self
        try copy.deleteLoanPayment(loanId: loanId, paymentId: paymentId)
        let i = try copy.loanIndex(loanId)
        copy.loans![i].closed = nil
        try copy.repayLoan(loanId: loanId, amountMinor: amountMinor, dayKey: dayKey, accountId: accountId, id: paymentId)
        try copy.resplitLoan(at: i)
        copy.loans![i].closed = loan.closed
        self = copy
    }

    public mutating func deleteLoanPayment(loanId: String, paymentId: String) throws {
        let i = try loanIndex(loanId)
        removeTransaction(id: "pay-\(paymentId)")
        removeTransaction(id: "int-\(paymentId)")
        loans![i].payments.removeAll { $0.id == paymentId }
        try resplitLoan(at: i)
    }

    /// SMB derives the remaining debt from the total repaid, so principal is refilled first after
    /// a repayment disappears or two devices each added one.
    mutating func resplitLoan(at i: Int) throws {
        let loan = loans![i]
        var principalLeft = loan.principalMinor
        let ordered = loan.payments.enumerated().sorted { ($0.element.dayKey, $0.offset) < ($1.element.dayKey, $1.offset) }
        for (index, payment) in ordered {
            let principal = min(payment.amountMinor, principalLeft)
            principalLeft -= principal
            let interest = payment.amountMinor - principal
            guard principal != payment.principalMinor else { continue }
            loans![i].payments[index].principalMinor = principal
            loans![i].payments[index].interestMinor = interest
            let signed = try LoanPolicy.repaymentPrincipal(direction: loan.direction, componentMinor: Double(principal))
            try upsertAdjust(id: "pay-\(payment.id)", ledgerId: loan.ledgerId, accountId: payment.accountId,
                             signedMinor: signed, dayKey: payment.dayKey,
                             note: "\(loan.isLend ? "收回" : "歸還") \(loan.counterparty)")
            removeTransaction(id: "int-\(payment.id)")
            if interest > 0 {
                let category = ensureCategory(ledgerId: loan.ledgerId, name: "借貸利息",
                                              kind: loan.isLend ? .income : .expense, icon: "fa-percent")
                append(Transaction(id: "int-\(payment.id)", ledgerId: loan.ledgerId, accountId: payment.accountId,
                                   categoryId: category, kind: loan.isLend ? .income : .expense,
                                   amountMinor: loan.isLend ? interest : -interest, dayKey: payment.dayKey,
                                   note: "借貸利息：\(loan.counterparty)",
                                   includeInBudget: false, includeInAnalysis: false))
            }
        }
    }

    /// Changes the principal and/or the account the loan was booked into.
    public mutating func updateLoan(id: String, principalMinor: MinorAmount, accountId: String, dueDay: String?) throws {
        let i = try loanIndex(id)
        var loan = loans![i]
        try checkAmount(principalMinor)
        guard principalMinor >= loan.paidPrincipalMinor else { throw StrawCoreError("本金不可小於已還本金") }
        try requireLoanAccount(accountId)
        loan.principalMinor = principalMinor
        loan.accountId = accountId
        loan.dueDay = dueDay
        try postOpening(loan)
        loans![i] = loan
        // Earlier repayments may now count as principal rather than interest.
        try resplitLoan(at: i)
    }

    public mutating func setLoanClosed(id: String, closed: Bool) throws {
        let i = try loanIndex(id)
        loans![i].closed = closed ? true : nil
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
}
