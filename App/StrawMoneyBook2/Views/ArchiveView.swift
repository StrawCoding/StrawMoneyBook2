import SwiftUI
import StrawCore

/// 待匯入清單封存的明細：不再匯入，但都留著。樣式同匯入紀錄；往左滑或批次選取放回。
struct ArchiveView: View {
    @EnvironmentObject private var store: BookStore
    @ObservedObject private var inbox = PendingInbox.shared
    @State private var showInvoices = false
    @State private var picking = false
    @State private var picked: Set<String> = []
    @State private var message: String?
    @State private var bank: [Item] = []
    @State private var invoices: [Item] = []

    private struct Item: Identifiable {
        let id: String
        let title: String
        let dayKey: String
        let amountMinor: MinorAmount
        let categoryId: String
        /// Left out because the book seems to hold it already.
        let recorded: Bool
        var line: PendingImports.BankLine?
        var invoice: EInvoice?
    }

    private var items: [Item] { showInvoices ? invoices : bank }

    private var groups: [(day: String, items: [Item])] {
        Dictionary(grouping: items, by: \.dayKey).sorted { $0.key > $1.key }
            .map { ($0.key, $0.value.sorted { $0.id > $1.id }) }
    }

    var body: some View {
        ThemedList {
            Picker(T("來源"), selection: $showInvoices) {
                Text(T("銀行（\(bank.count)）")).tag(false)
                Text(T("電子發票（\(invoices.count)）")).tag(true)
            }
            .pickerStyle(.segmented)
            if let message { Text(message).themeColor(\.danger) }
            if items.isEmpty { Text(T("沒有封存的明細")).themeColor(\.muted) }
            ForEach(groups, id: \.day) { group in
                Section(group.day) { ForEach(group.items) { row($0) } }
            }
        }
        .navigationTitle(T("已封存的明細"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button(picking ? T("取消") : T("選取")) { picking.toggle(); picked = [] }
        }
        .safeAreaInset(edge: .bottom) {
            if picking {
                let all = !items.isEmpty && picked.count == items.count
                HStack {
                    Button(all ? T("取消全選") : T("全選")) { picked = all ? [] : Set(items.map(\.id)) }
                    Spacer()
                    Button(T("放回所選（\(picked.count)）")) { putBack(picked); picking = false }
                        .disabled(picked.isEmpty)
                }
                .padding()
                .background(.regularMaterial)
            }
        }
        .onAppear { refresh() }
        .onChange(of: inbox.items) { _ in refresh() }
        .onChange(of: showInvoices) { _ in (picked, message) = ([], nil) }
    }

    private func row(_ item: Item) -> some View {
        let category = store.book.categories.first { $0.id == item.categoryId }?.name ?? T("未分類")
        return HStack {
            if picking { SelectMark(on: picked.contains(item.id)) }
            EntryRow(icon: store.icon(ofCategory: item.categoryId), title: item.title.isEmpty ? category : item.title,
                     detail: "\(item.dayKey) \(category)" + (item.recorded ? " · " + T("帳本已有") : ""),
                     amount: MoneyFormat.text(item.amountMinor, signed: true),
                     tone: item.amountMinor < 0 ? \.danger : \.ok)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard picking else { return }
            if picked.contains(item.id) { picked.remove(item.id) } else { picked.insert(item.id) }
        }
        .swipeActions { Button(T("放回")) { putBack([item.id]) }.tint(.blue) }
    }

    private func putBack(_ ids: Set<String>) {
        let chosen = items.filter { ids.contains($0.id) }
        message = inbox.putBack(bank: chosen.compactMap(\.line), invoices: chosen.compactMap(\.invoice), book: store.book)
        picked = []
    }

    /// The lines with the category each would be given, as the waiting list shows them.
    private func refresh() {
        let kept = inbox.items.archivedBank ?? []
        let hidden = inbox.items.hiddenRecorded(today: Taipei.day(Date()).description)
        // Lines thrown away in earlier versions left only their ids in the list; the bank's own records
        // still hold what they said.
        let held = Set(kept.map(\.id)), gone = Set(inbox.items.discarded ?? [])
        let older = BankStore.shared.records.lines.filter { gone.contains($0.id) && !held.contains($0.id) }
        let recorded = Set(hidden.bank.map(\.id))
        var lines: [Item] = []
        for (accountId, group) in Dictionary(grouping: kept + older + hidden.bank.map(\.line), by: \.accountId) {
            let ledgerId = store.book.accounts.first { $0.id == accountId }?.ledgerId ?? store.activeLedgerId
            let guesses = store.book.bankChoices(group.map(\.row), ledgerId: ledgerId, accountId: accountId,
                                                 learn: Automation.learn)
            lines += group.map {
                Item(id: $0.id, title: $0.row.summary, dayKey: $0.row.dayKey, amountMinor: $0.row.amountMinor,
                     categoryId: guesses[$0.row.id]?.categoryId ?? "", recorded: recorded.contains($0.id), line: $0)
            }
        }
        bank = lines
        let papers = inbox.items.archivedInvoices ?? []
        let all = papers + hidden.invoices.map(\.invoice)
        let guesses = store.book.invoiceChoices(all, ledgerId: store.activeLedgerId,
                                                accountId: UserDefaults.standard.string(forKey: "einvoice.account") ?? "",
                                                fallback: "", learn: Automation.learn)
        let known = Set(hidden.invoices.map(\.id))
        invoices = all.map {
            Item(id: $0.number, title: $0.merchant.isEmpty ? $0.number : $0.merchant, dayKey: $0.dayKey,
                 amountMinor: -MinorAmount($0.amount) * 100, categoryId: guesses[$0.number]?.categoryId ?? "",
                 recorded: known.contains($0.number), invoice: $0)
        }
        // What left the archive meanwhile is no longer picked.
        picked.formIntersection(items.map(\.id))
    }
}
