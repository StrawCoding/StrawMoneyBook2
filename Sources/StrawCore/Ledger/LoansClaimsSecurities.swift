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
    /// Amounts claimed that have no expense entry of their own (SMB manual items).
    public var lines: [ClaimLine]? = nil
    /// SMB `counterparty` / `note` / `updated_at`.
    public var counterparty: String? = nil
    public var note: String? = nil
    public var updatedDay: String? = nil
    /// 本次請款金額 where it differs from the expense's own claimable amount (transaction id → amount).
    public var amounts: [String: MinorAmount]? = nil
    /// Item ids in the order receipts fill them, when an import differs from expenses-then-lines.
    public var order: [String]? = nil
}

public struct ClaimLine: Codable, Equatable, Identifiable {
    public let id: String
    public var title: String
    public var amountMinor: MinorAmount
    /// A lent loan being collected through this sheet.
    public var loanId: String? = nil
    /// Money that becomes an advance when it is received.
    public var isAdvance: Bool? = nil
    /// SMB `entry_type` == "income".
    public var isIncome: Bool? = nil
    public var categoryId: String? = nil
    public var dayKey: String? = nil

    public init(id: String = UUID().uuidString, title: String, amountMinor: MinorAmount, loanId: String? = nil,
                isAdvance: Bool? = nil, isIncome: Bool? = nil, categoryId: String? = nil, dayKey: String? = nil) {
        self.id = id
        self.title = title
        self.amountMinor = amountMinor
        self.loanId = loanId
        self.isAdvance = isAdvance
        self.isIncome = isIncome
        self.categoryId = categoryId
        self.dayKey = dayKey
    }
}

/// 代收: money received ahead of a claim, used up when the claim is settled.
public struct Advance: Codable, Equatable, Identifiable {
    public let id: String
    public let ledgerId: String
    public var accountId: String
    public var amountMinor: MinorAmount
    public var usedMinor: MinorAmount
    public var dayKey: String
    public var note: String
    /// SMB `return_amount_minor`: the part to be paid back, which cannot offset anything.
    public var returnMinor: MinorAmount? = nil
    public var availableMinor: MinorAmount { max(0, amountMinor - usedMinor - (returnMinor ?? 0)) }
}

public struct ClaimPayment: Codable, Equatable, Identifiable {
    public let id: String
    public var dayKey: String
    public var accountId: String
    public var amountMinor: MinorAmount
    /// The part of `amountMinor` paid from advances (advance id → amount).
    public var advances: [String: MinorAmount]? = nil
    /// Loan repayments (payment id → loan id) and advances this receipt created.
    public var loanPayments: [String: String]? = nil
    public var createdAdvances: [String]? = nil
}

extension LedgerBook {

    // MARK: Advances

    public mutating func addAdvance(id: String = UUID().uuidString, ledgerId: String, accountId: String,
                                    amountMinor: MinorAmount, day: String, note: String = "",
                                    returnMinor: MinorAmount? = nil) throws {
        try checkAmount(amountMinor)
        try upsertAdjust(id: "adv-\(id)", ledgerId: ledgerId, accountId: accountId, signedMinor: amountMinor,
                         dayKey: day, note: note.isEmpty ? "代收" : "代收 \(note)")
        advances = (advances ?? []) + [Advance(id: id, ledgerId: ledgerId, accountId: accountId,
                                               amountMinor: amountMinor, usedMinor: 0, dayKey: day, note: note,
                                               returnMinor: returnMinor.flatMap { $0 > 0 ? $0 : nil })]
    }

    public mutating func deleteAdvance(id: String) throws {
        guard let advance = (advances ?? []).first(where: { $0.id == id }) else { return }
        guard advance.usedMinor == 0 else { throw StrawCoreError("已沖銷過的代收款不能刪除，請先刪除使用它的請款單") }
        removeTransaction(id: "adv-\(id)")
        advances = (advances ?? []).filter { $0.id != id }
    }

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

    /// Pending reimbursable expenses that are not on any claim sheet yet.
    public func unclaimedExpenses(ledgerId: String) -> [Transaction] {
        let claimed = Set((claims ?? []).flatMap(\.transactionIds))
        return pendingReimbursements(ledgerId: ledgerId).filter { !claimed.contains($0.id) }
    }

    public func claimTotal(_ sheet: ClaimSheet) -> MinorAmount {
        let ids = Set(sheet.transactionIds)
        let manual = (sheet.lines ?? []).reduce(MinorAmount(0)) { saturatingAdd($0, $1.amountMinor) }
        return transactions.filter { ids.contains($0.id) }.reduce(manual) { saturatingAdd($0, claimAmount(sheet, $1)) }
    }

    /// What this sheet asks for one of its expenses.
    public func claimAmount(_ sheet: ClaimSheet, _ tx: Transaction) -> MinorAmount {
        sheet.amounts?[tx.id] ?? claimableMinor(tx)
    }

    /// Keeps only overrides that are on the sheet, positive and below the claimable amount.
    func cleanAmounts(_ amounts: [String: MinorAmount], transactionIds: [String]) -> [String: MinorAmount]? {
        let ids = Set(transactionIds)
        var result: [String: MinorAmount] = [:]
        for tx in transactions where ids.contains(tx.id) {
            if let value = amounts[tx.id], value > 0, value < claimableMinor(tx) { result[tx.id] = value }
        }
        return result.isEmpty ? nil : result
    }

    static func cleanText(_ raw: String?) -> String? {
        let text = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// SMB counts every expense still waiting to be reimbursed, on a sheet or not.
    public func unreimbursedMinor(ledgerId: String) -> MinorAmount {
        pendingReimbursements(ledgerId: ledgerId).reduce(0) { saturatingAdd($0, claimableMinor($1)) }
    }

    private func checkLines(_ lines: [ClaimLine], ledgerId: String) throws {
        for line in lines {
            try checkAmount(line.amountMinor)
            guard let loanId = line.loanId else { continue }
            guard let loan = (loans ?? []).first(where: { $0.id == loanId && $0.ledgerId == ledgerId && $0.isLend }),
                  line.amountMinor <= loan.remainingMinor else {
                throw StrawCoreError("借出明細金額不可超過剩餘未收")
            }
        }
    }

    public mutating func createClaim(id: String = UUID().uuidString, ledgerId: String, title: String,
                                     transactionIds: [String], lines: [ClaimLine] = [], day: String,
                                     counterparty: String? = nil, note: String? = nil,
                                     amounts: [String: MinorAmount] = [:]) throws {
        let name = try Self.cleanName(title)
        let available = Set(unclaimedExpenses(ledgerId: ledgerId).map(\.id))
        guard !transactionIds.isEmpty || !lines.isEmpty, transactionIds.allSatisfy(available.contains) else {
            throw StrawCoreError("請選擇尚未請款的支出或新增明細")
        }
        try checkLines(lines, ledgerId: ledgerId)
        claims = (claims ?? []) + [ClaimSheet(id: id, ledgerId: ledgerId, title: name, createdDay: day,
                                              transactionIds: transactionIds, lines: lines.isEmpty ? nil : lines,
                                              counterparty: Self.cleanText(counterparty), note: Self.cleanText(note),
                                              updatedDay: day,
                                              amounts: cleanAmounts(amounts, transactionIds: transactionIds))]
    }

    public func claimPaid(_ sheet: ClaimSheet) -> MinorAmount {
        sheet.paidDay != nil && sheet.payments == nil ? claimTotal(sheet)
            : (sheet.payments ?? []).reduce(0) { saturatingAdd($0, $1.amountMinor) }
    }

    public func claimRemaining(_ sheet: ClaimSheet) -> MinorAmount { max(0, claimTotal(sheet) - claimPaid(sheet)) }

    /// SMB `ALLOWED_TRANSITIONS`; going back to draft takes back any money recorded.
    public mutating func setClaimStatus(id: String, to status: String) throws {
        let allowed: [String: [String]] = [
            "draft": ["submitted"], "submitted": ["in_review", "approved", "rejected"],
            "in_review": ["approved", "rejected"], "approved": ["rejected"], "rejected": ["draft"],
        ]
        guard let i = (claims ?? []).firstIndex(where: { $0.id == id }) else { throw LedgerBookError.notFound("請款單") }
        if status == "draft" && claimPaid(claims![i]) > 0 {
            let receipts = receiptIds(claims![i])
            try revertClaimPayments(at: i)
            releasePairs(transferIds: receipts)
        } else {
            guard claimPaid(claims![i]) == 0 else { throw StrawCoreError("已有入帳紀錄，無法變更狀態") }
            let current = claims![i].status ?? "draft"
            guard allowed[current]?.contains(status) == true else { throw StrawCoreError("狀態不可由 \(current) 轉為 \(status)") }
        }
        claims![i].status = status
    }

    /// Receives all or part of what is left, filling items in order: expenses first, then lines.
    public mutating func payClaim(id: String, accountId: String, day: String, amountMinor: MinorAmount? = nil,
                                  advanceIds: [String] = [], paymentId: String = UUID().uuidString,
                                  note: String? = nil) throws {
        var copy = self
        guard let i = (copy.claims ?? []).firstIndex(where: { $0.id == id && $0.paidDay == nil }) else {
            throw LedgerBookError.notFound("未收款的請款單")
        }
        let sheet = copy.claims![i]
        guard sheet.status != "rejected" else { throw StrawCoreError("已退回的請款單不能入帳") }
        let remaining = claimRemaining(sheet)
        let value = amountMinor ?? remaining
        guard value > 0 else { throw StrawCoreError("入帳金額必須大於 0") }
        guard value <= remaining else { throw StrawCoreError("入帳金額不可超過剩餘未收") }

        // The window [paid, paid + value) laid over the items.
        let paid = claimPaid(sheet)
        var start: MinorAmount = 0
        func share(_ size: MinorAmount) -> MinorAmount {
            defer { start = saturatingAdd(start, size) }
            return max(0, min(start + size, paid + value) - max(start, paid))
        }
        // SMB offsets advances against imported expenses only; manual lines are always cash.
        var expense: MinorAmount = 0
        var manual: MinorAmount = 0
        let lines = Dictionary((sheet.lines ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var loanPayments: [String: String] = [:]
        var created: [String] = []
        for item in claimItems(sheet) {
            let part = share(item.amountMinor)
            guard part > 0 else { continue }
            if item.source == .reimbursement {
                expense += part
            } else if let line = lines[item.id], let loanId = line.loanId {
                let payment = "claim-\(paymentId)-\(line.id)"
                try copy.repayLoan(loanId: loanId, amountMinor: part, dayKey: day, accountId: accountId, id: payment)
                loanPayments[payment] = loanId
            } else if item.source == .advance {
                let advance = "\(paymentId)-\(item.id)"
                try copy.addAdvance(id: advance, ledgerId: sheet.ledgerId, accountId: accountId, amountMinor: part,
                                    day: day, note: item.title)
                created.append(advance)
            } else {
                manual += part
            }
        }
        let (used, cash) = copy.spendAdvances(advanceIds.filter { !created.contains($0) }, ledgerId: sheet.ledgerId,
                                              upTo: expense)
        // Fully covered by advances: no money moves, so no account is needed.
        if cash + manual != 0 {
            try copy.upsertAdjust(id: "claim-\(id)-\(paymentId)", ledgerId: sheet.ledgerId, accountId: accountId,
                                  signedMinor: cash + manual, dayKey: day,
                                  note: Self.cleanText(note) ?? "請款入帳：\(sheet.title)")
        }
        copy.claims![i].payments = (sheet.payments ?? []) + [ClaimPayment(
            id: paymentId, dayKey: day, accountId: accountId, amountMinor: value,
            advances: used.isEmpty ? nil : used, loanPayments: loanPayments.isEmpty ? nil : loanPayments,
            createdAdvances: created.isEmpty ? nil : created)]
        copy.claims![i].status = "approved"
        copy.claims![i].updatedDay = day
        if value == remaining {
            copy.claims![i].paidDay = day
            copy.claims![i].paidAccountId = accountId
        }
        self = copy
    }

    private mutating func revertClaimPayments(at i: Int) throws {
        let sheet = claims![i]
        let payments = sheet.payments ?? []
        let created = Set(payments.flatMap { $0.createdAdvances ?? [] })
        // Give offsets back first, so an advance used only by this sheet counts as unused.
        for payment in payments { restoreAdvances(payment.advances) }
        guard !(advances ?? []).contains(where: { created.contains($0.id) && $0.usedMinor > 0 }) else {
            throw StrawCoreError("這張請款單產生的代收款已被使用，請先取消使用它的報銷")
        }
        removeTransaction(id: "claim-\(sheet.id)")
        for payment in payments {
            removeTransaction(id: "claim-\(sheet.id)-\(payment.id)")
            for (repayment, loanId) in payment.loanPayments ?? [:] where (loans ?? []).contains(where: { $0.id == loanId }) {
                try deleteLoanPayment(loanId: loanId, paymentId: repayment)
            }
            for advance in payment.createdAdvances ?? [] { try deleteAdvance(id: advance) }
        }
        claims![i].payments = nil
        claims![i].paidDay = nil
        claims![i].paidAccountId = nil
    }

    /// Corrects one receipt: every receipt is taken back and applied again in the same order,
    /// so items, advances and loan repayments stay consistent. Fails as a whole.
    public mutating func updateClaimPayment(claimId: String, paymentId: String, accountId: String, day: String,
                                            amountMinor: MinorAmount, note: String? = nil) throws {
        try checkAmount(amountMinor)
        try replayClaimPayments(claimId: claimId, paymentId: paymentId, note: note) {
            $0.accountId = accountId
            $0.dayKey = day
            $0.amountMinor = amountMinor
            return true
        }
    }

    public mutating func deleteClaimPayment(claimId: String, paymentId: String) throws {
        try replayClaimPayments(claimId: claimId, paymentId: paymentId, note: nil) { _ in false }
        // A bank deposit taken as this receipt is income of its own again.
        releasePairs(transferIds: ["claim-\(claimId)-\(paymentId)"])
    }

    private func receiptIds(_ sheet: ClaimSheet) -> Set<String> {
        Set((sheet.payments ?? []).map { "claim-\(sheet.id)-\($0.id)" })
    }

    /// The note on the cash entry of a receipt.
    public func claimPaymentNote(claimId: String, paymentId: String) -> String {
        transactions.first { $0.id == "claim-\(claimId)-\(paymentId)" }?.note ?? ""
    }

    private mutating func replayClaimPayments(claimId: String, paymentId: String, note: String?,
                                              change: (inout ClaimPayment) -> Bool) throws {
        var copy = self
        guard let i = (copy.claims ?? []).firstIndex(where: { $0.id == claimId }),
              (copy.claims![i].payments ?? []).contains(where: { $0.id == paymentId }) else {
            throw LedgerBookError.notFound("入帳紀錄")
        }
        var notes: [String: String] = [:]
        var payments: [ClaimPayment] = []
        for var payment in copy.claims![i].payments ?? [] {
            notes[payment.id] = copy.claimPaymentNote(claimId: claimId, paymentId: payment.id)
            if payment.id == paymentId {
                guard change(&payment) else { continue }
                if let note { notes[payment.id] = note }
            }
            payments.append(payment)
        }
        let received = payments.reduce(MinorAmount(0)) { saturatingAdd($0, $1.amountMinor) }
        guard received <= copy.claimTotal(copy.claims![i]) else { throw StrawCoreError("入帳金額不可超過剩餘未收") }
        try copy.revertClaimPayments(at: i)
        for payment in payments {
            try copy.payClaim(id: claimId, accountId: payment.accountId, day: payment.dayKey,
                              amountMinor: payment.amountMinor, advanceIds: (payment.advances ?? [:]).keys.sorted(),
                              paymentId: payment.id, note: notes[payment.id])
        }
        self = copy
    }

    public mutating func deleteClaim(id: String) throws {
        var copy = self
        guard let i = (copy.claims ?? []).firstIndex(where: { $0.id == id }) else { return }
        let receipts = copy.receiptIds(copy.claims![i])
        try copy.revertClaimPayments(at: i)
        copy.releasePairs(transferIds: receipts)
        copy.claims!.remove(at: i)
        self = copy
    }
}
