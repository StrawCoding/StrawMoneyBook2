import Foundation

/// One billing period of a credit card (SMB `credit_statements`), worked out from the card's entries.
public struct CardStatement: Equatable, Identifiable {
    public let start: CivilDate
    public let closeDay: CivilDate
    public let dueDay: CivilDate?
    /// What the period added to the debt.
    public let chargedMinor: MinorAmount
    /// Still unpaid after repayments, which settle the oldest period first.
    public let remainingMinor: MinorAmount
    public let isOpen: Bool
    public let transactionIds: [String]
    public var id: String { closeDay.description }
    public func isOverdue(today: CivilDate) -> Bool {
        !isOpen && remainingMinor > 0 && dueDay.map { today > $0 } == true
    }
}

extension LedgerBook {
    /// SMB `createCreditRepayment` with a chosen statement.
    public mutating func repayCard(accountId: String, from source: String, amountMinor: MinorAmount, dayKey: String,
                                   statementClose: String) throws {
        guard let card = accounts.first(where: { $0.id == accountId && $0.accountKind == .credit }) else {
            throw LedgerBookError.notFound("信用卡")
        }
        let id = UUID().uuidString
        _ = try saveTransaction(id: id, ledgerId: card.ledgerId, kind: .transfer, accountId: source,
                                peerAccountId: accountId, amountMajor: Double(amountMinor) / 100, dayKey: dayKey)
        if let i = transactions.firstIndex(where: { $0.id == id }) { transactions[i].statementClose = statementClose }
    }

    /// Newest first. Empty when the card has no close day.
    public func cardStatements(accountId: String, today: CivilDate) -> [CardStatement] {
        guard let account = accounts.first(where: { $0.id == accountId }), account.accountKind == .credit,
              let closeDay = account.closeDay else { return [] }

        var charged: [String: MinorAmount] = [:]
        var ids: [String: [String]] = [:]
        var starts: [String: CivilDate] = [:]
        var closes: [String: CivilDate] = [:]
        var paid = max(0, account.openingMinor)
        var first: CivilDate?
        var refunded: [String: MinorAmount] = [:]
        var aimed: [String: MinorAmount] = [:]
        for row in history(accountId: accountId) {
            guard let day = CivilDate(dayKey: row.transaction.dayKey), day <= today else { continue }
            let period = CreditPeriod.period(containing: day, closeDay: closeDay)
            let key = period.closeDay.description
            closes[key] = period.closeDay
            starts[key] = period.start
            ids[key, default: []].append(row.transaction.id)
            if row.changeMinor < 0 {
                charged[key] = saturatingAdd(charged[key] ?? 0, -max(row.changeMinor, -MinorAmount.max))
            } else if row.transaction.refundSourceId != nil {
                refunded[key] = saturatingAdd(refunded[key] ?? 0, row.changeMinor)
            } else if let target = row.transaction.statementClose {
                aimed[target] = saturatingAdd(aimed[target] ?? 0, row.changeMinor)
            } else {
                paid = saturatingAdd(paid, row.changeMinor)
            }
            first = first.map { min($0, period.closeDay) } ?? period.closeDay
        }
        // Debt the card started with belongs to the oldest period.
        let opening = max(0, -max(account.openingMinor, -MinorAmount.max))
        if opening > 0 {
            let period = CreditPeriod.period(containing: today, closeDay: closeDay)
            let close = first ?? period.closeDay
            let key = close.description
            closes[key] = close
            starts[key] = starts[key] ?? period.start
            charged[key] = saturatingAdd(charged[key] ?? 0, opening)
        }

        // A refund bigger than its period's charges is credit towards the others.
        for (key, back) in refunded {
            let used = min(back, charged[key] ?? 0)
            charged[key] = (charged[key] ?? 0) - used
            paid = saturatingAdd(paid, back - used)
        }

        // Money aimed at a statement beyond what it owes joins the general pot.
        for (key, value) in aimed {
            let used = min(value, charged[key] ?? 0)
            aimed[key] = used
            paid = saturatingAdd(paid, value - used)
        }

        let openClose = CreditPeriod.period(containing: today, closeDay: closeDay).closeDay
        return starts.keys.sorted().map { key in
            let close = closes[key]!
            let amount = charged[key] ?? 0
            let direct = aimed[key] ?? 0
            let general = min(amount - direct, paid)
            paid -= general
            let settled = direct + general
            return CardStatement(
                start: starts[key]!, closeDay: close,
                dueDay: account.dueDay.map { CreditPeriod.dueDate(closeDate: close, paymentDueDay: $0) },
                chargedMinor: amount, remainingMinor: amount - settled, isOpen: close == openClose,
                transactionIds: ids[key] ?? [])
        }.reversed()
    }
}
