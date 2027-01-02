import SwiftUI
import StrawCore

/// 待匯入清單封存的明細：不再匯入，但都留著，可以放回。
struct ArchiveView: View {
    @EnvironmentObject private var store: BookStore
    @ObservedObject private var inbox = PendingInbox.shared
    @State private var showInvoices = false
    @State private var message: String?

    /// Lines thrown away in earlier versions left only their ids in the list; the bank's own records
    /// still hold what they said.
    private var bank: [PendingImports.BankLine] {
        let kept = inbox.items.archivedBank ?? []
        let held = Set(kept.map(\.id)), gone = Set(inbox.items.discarded ?? [])
        let older = BankStore.shared.records.lines.filter { gone.contains($0.id) && !held.contains($0.id) }
        return (kept + older).sorted { ($0.row.dayKey, $0.id) > ($1.row.dayKey, $1.id) }
    }

    private var invoices: [EInvoice] {
        (inbox.items.archivedInvoices ?? []).sorted { ($0.dayKey, $0.number) > ($1.dayKey, $1.number) }
    }

    var body: some View {
        let bank = self.bank, invoices = self.invoices
        let hidden = inbox.items.hiddenRecorded(today: Taipei.day(Date()).description)
        ThemedList {
            Section {
                Picker(T("來源"), selection: $showInvoices) {
                    Text(T("銀行（\(bank.count + hidden.bank.count)）")).tag(false)
                    Text(T("電子發票（\(invoices.count + hidden.invoices.count)）")).tag(true)
                }
                .pickerStyle(.segmented)
                if let message { Text(message).themeColor(\.danger) }
            } footer: {
                Text(T("封存的明細不會再匯入。放回後會出現在待匯入清單，由您決定要不要寫入。"))
            }
            if showInvoices {
                ForEach(invoices) { invoice in
                    row(name(invoice), invoice.dayKey, "\(invoice.amount)") { $0.takeBack(invoice, book: store.book) }
                }
                ForEach(hidden.invoices) { item in
                    row(name(item.invoice), item.invoice.dayKey, "\(item.invoice.amount)", recorded: true) {
                        $0.force(bank: [], invoices: [item.id], book: store.book)
                        return $0.invoices.contains { $0.number == item.id }
                    }
                }
            } else {
                ForEach(bank) { line in
                    row(line.row.summary, detail(line), MoneyFormat.text(line.row.amountMinor, signed: true)) {
                        $0.takeBack(line, book: store.book)
                    }
                }
                ForEach(hidden.bank) { item in
                    row(item.line.row.summary, detail(item.line), MoneyFormat.text(item.line.row.amountMinor, signed: true),
                        recorded: true) {
                        $0.force(bank: [item.id], invoices: [], book: store.book)
                        return $0.bank.contains { $0.id == item.id }
                    }
                }
            }
            if showInvoices ? invoices.isEmpty && hidden.invoices.isEmpty : bank.isEmpty && hidden.bank.isEmpty {
                Text(T("沒有封存的明細")).themeColor(\.muted)
            }
        }
        .navigationTitle(T("已封存的明細"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func name(_ invoice: EInvoice) -> String { invoice.merchant.isEmpty ? invoice.number : invoice.merchant }

    private func detail(_ line: PendingImports.BankLine) -> String {
        line.row.dayKey + " " + store.name(ofAccount: line.accountId)
    }

    private func row(_ title: String, _ detail: String, _ amount: String, recorded: Bool = false,
                     back: @escaping (inout PendingImports) -> Bool) -> some View {
        Section {
            EntryRow(title: title, detail: detail, notes: recorded ? [T("帳本已有相同的紀錄，沒有匯入")] : [],
                     amount: amount, tone: \.muted)
            Button(T("放回待匯入")) {
                message = inbox.putBack(back)
            }
        }
    }
}
