// What counts as income and expense, as in SMB's home, analysis and budget queries.

extension Transaction {
    /// The entry this one refunds; refunds made by older builds only say so in their id.
    var refundSourceId: String? {
        refundOf ?? (id.hasPrefix("refund-") ? String(id.dropFirst("refund-".count)) : nil)
    }

    /// SMB leaves loan entries (`origin_type` loan_payment) out of the income and expense totals.
    var isLoanEntry: Bool { id.hasPrefix("loan-") || id.hasPrefix("pay-") || id.hasPrefix("int-") }
}

extension LedgerBook {
    /// Entries with refunds taken off the amount they refund.
    public var netTransactions: [Transaction] {
        var refunded: [String: MinorAmount] = [:]
        for tx in transactions {
            guard let source = tx.refundSourceId else { continue }
            refunded[source] = saturatingAdd(refunded[source] ?? 0, tx.amountMinor == .min ? .max : abs(tx.amountMinor))
        }
        guard !refunded.isEmpty else { return transactions }
        return transactions.map { tx in
            guard let back = refunded[tx.id], tx.amountMinor != .min else { return tx }
            var net = tx
            let left = max(0, abs(tx.amountMinor) - back)
            net.amountMinor = tx.amountMinor < 0 ? -left : left
            return net
        }
    }

    /// Income and expense totals of the given entries, as the home page shows them.
    public func homeTotals(_ rows: [Transaction]) -> PeriodSummary {
        let ids = Set(rows.map(\.id))
        return Self.totals(netTransactions.filter { ids.contains($0.id) })
    }

    /// `rows` must already have refunds taken off (`netTransactions`). `countingAll` also adds entries
    /// left out of the statistics (the calendar, as SMB's `CalendarPage.vue` does).
    static func totals(_ rows: [Transaction], countingAll: Bool = false) -> PeriodSummary {
        var income: MinorAmount = 0
        var expense: MinorAmount = 0
        for tx in rows where tx.kind.isFlow && (countingAll || tx.includeInAnalysis != false && !tx.isLoanEntry) {
            let amount = tx.baseMinor
            if amount >= 0 {
                income = saturatingAdd(income, amount)
            } else {
                expense = saturatingAdd(expense, amount == .min ? .max : -amount)
            }
        }
        return PeriodSummary(incomeMinor: income, expenseMinor: expense)
    }
}
