import Foundation

extension LedgerBook {
    /// SMB `copyExpenseToTargetLedgers`: the same expense in another ledger, once per source entry.
    /// Returns false when it was already copied there.
    @discardableResult
    public mutating func copyExpense(transactionId: String, toLedger target: String, amountMinor: MinorAmount? = nil,
                                     day: String? = nil) throws -> Bool {
        guard let source = transactions.first(where: { $0.id == transactionId }), source.kind == .expense else {
            throw LedgerBookError.notFound("交易")
        }
        let id = "copy-\(transactionId)-\(target)"
        if transactions.contains(where: { $0.id == id }) { return false }
        let usable = accounts.filter { $0.ledgerId == target && !$0.isArchived }
        let name = accounts.first { $0.id == source.accountId }?.name
        guard let account = usable.first(where: { $0.name == name }) ?? usable.first else {
            throw StrawCoreError("目標帳本沒有可用帳戶")
        }
        let category = categories.first { $0.id == source.categoryId }
        let categoryId = ensureCategory(ledgerId: target, name: category?.name ?? "其他", kind: .expense,
                                        icon: category?.icon ?? "")
        let date = day ?? source.dayKey
        let note = AddonNote.strip(source.note)
        let amount = amountMinor.flatMap { $0 > 0 ? $0 : nil } ?? abs(source.amountMinor)
        _ = try saveTransaction(id: id, ledgerId: target, kind: .expense, accountId: account.id, categoryId: categoryId,
                                amountMajor: Double(amount) / 100, dayKey: date,
                                extras: TransactionExtras(note: note.isEmpty ? date
                                    : note.hasPrefix(date) ? note : "\(date) \(note)"))
        return true
    }

    /// SMB `shouldForbidClosedCreditMutation`: a card entry on a closed statement is history.
    public func isInClosedStatement(transactionId: String, today: CivilDate) -> Bool {
        guard let tx = transactions.first(where: { $0.id == transactionId }), tx.kind == .expense,
              let account = accounts.first(where: { $0.id == tx.accountId }), account.accountKind == .credit,
              let closeDay = account.closeDay, let day = CivilDate(dayKey: tx.dayKey) else { return false }
        return day < CreditPeriod.period(containing: today, closeDay: closeDay).start
    }
}
