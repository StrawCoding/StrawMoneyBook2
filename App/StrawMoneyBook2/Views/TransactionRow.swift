import SwiftUI
import StrawCore

/// One transaction: icon beside the title, amount on the right. Used by every list of transactions.
struct TransactionRow: View {
    let tx: StrawCore.Transaction
    /// Off where the list is already grouped by day.
    var showsDay = true
    /// In one account's history: the change to that account and the balance after it.
    var history: AccountHistoryRow?
    var historyAccountId: String?
    @EnvironmentObject private var store: BookStore

    var body: some View {
        let transfer = tx.kind == .transfer
        let amount = history?.changeMinor ?? tx.amountMinor
        let signed = history != nil || !transfer
        EntryRow(icon: transfer ? "arrow.left.arrow.right" : store.icon(ofCategory: tx.categoryId),
                 title: store.title(of: tx),
                 detail: [showsDay ? tx.dayKey : nil, tx.time, tx.note.isEmpty ? nil : tx.note]
                    .compactMap { $0 }.joined(separator: "  "),
                 amount: store.money(amount, accountId: history == nil ? tx.accountId : accountId, signed: signed),
                 tone: !signed ? \.muted : (amount < 0 ? \.danger : \.ok),
                 caption: history.map { T("餘額 \(store.money($0.balanceAfterMinor, accountId: accountId))") }
                    ?? store.accountLabel(of: tx))
    }

    private var accountId: String { historyAccountId ?? tx.accountId }
}
