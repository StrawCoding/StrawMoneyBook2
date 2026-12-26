import SwiftUI
import StrawCore

/// The fetched lines, kept on this device until the user books or discards them.
@MainActor
final class PendingInbox: ObservableObject {
    static let shared = PendingInbox()

    @Published private(set) var items: PendingImports

    private static var url: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("pending.json")
    }

    private init() {
        items = (try? JSONDecoder().decode(PendingImports.self, from: Data(contentsOf: Self.url))) ?? PendingImports()
    }

    func change(_ body: (inout PendingImports) -> Void) {
        var next = items
        body(&next)
        guard next != items else { return }
        items = next
        do {
            try JSONEncoder().encode(next).write(to: Self.url, options: [.atomic, .completeFileProtection])
        } catch {
            AppLog.shared.write("暫存清單無法儲存：\(error.localizedDescription)")
        }
    }

    func clear() { change { $0 = PendingImports() } }
}

/// 待匯入清單：勾選、改分類後寫入帳本。
struct PendingView: View {
    @EnvironmentObject private var store: BookStore
    @ObservedObject private var inbox = PendingInbox.shared
    @State private var picked: Set<String> = []
    @State private var seen: Set<String> = []
    @State private var edited: [String: ImportChoice] = [:]
    @State private var suggested: [String: ImportChoice] = [:]
    @State private var invoiceAccount = UserDefaults.standard.string(forKey: "einvoice.account") ?? ""
    @State private var message: String?
    /// Bank and invoices are looked at and saved one at a time.
    @State private var showInvoices = PendingInbox.shared.items.bank.isEmpty

    /// The picked lines of the page on screen.
    private var pickedHere: Set<String> {
        picked.intersection(showInvoices ? inbox.items.invoices.map(\.number) : inbox.items.bank.map(\.id))
    }

    private var accounts: [String] { Set(inbox.items.bank.map(\.accountId)).sorted() }

    private func ledger(of accountId: String) -> String {
        store.book.accounts.first { $0.id == accountId }?.ledgerId ?? store.activeLedgerId
    }

    var body: some View {
        List {
            Section {
                Picker(T("來源"), selection: $showInvoices) {
                    Text(T("銀行（\(inbox.items.bank.count)）")).tag(false)
                    Text(T("電子發票（\(inbox.items.invoices.count)）")).tag(true)
                }
                .pickerStyle(.segmented)
            }
            if showInvoices ? inbox.items.invoices.isEmpty : inbox.items.bank.isEmpty {
                Text(T("沒有待匯入的明細")).foregroundColor(.secondary)
            }
            ForEach(showInvoices ? [] : accounts, id: \.self) { accountId in
                Section {
                    Text(store.name(ofAccount: accountId)).font(.headline)
                }
                ForEach(inbox.items.bank.filter { $0.accountId == accountId }) { line in
                    let income = line.row.amountMinor >= 0
                    item(line.id, line.row.summary, line.row.dayKey, MoneyFormat.text(line.row.amountMinor, signed: true),
                         ledgerId: ledger(of: accountId), income: income) {
                        inbox.change { $0.discard(bank: [line.id], invoices: []) }
                    }
                }
            }
            if showInvoices && !inbox.items.invoices.isEmpty {
                Section {
                    AccountPicker(title: T("帳戶"), selection: $invoiceAccount)
                }
                ForEach(inbox.items.invoices) { invoice in
                    item(invoice.number, invoice.merchant.isEmpty ? invoice.number : invoice.merchant, invoice.dayKey,
                         "\(invoice.amount)", ledgerId: store.activeLedgerId, income: false) {
                        inbox.change { $0.discard(bank: [], invoices: [invoice.number]) }
                    }
                }
            }
            if let message { Text(message).foregroundColor(.red) }
        }
        .navigationTitle(T("待匯入清單"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(T("寫入 \(pickedHere.count) 筆"), action: write).disabled(pickedHere.isEmpty)
            }
        }
        .onAppear { refresh() }
        .onChange(of: inbox.items) { _ in refresh() }
        .onChange(of: invoiceAccount) { _ in refresh() }
        .onChange(of: showInvoices) { _ in message = nil }
    }

    private func item(_ id: String, _ title: String, _ day: String, _ amount: String, ledgerId: String, income: Bool,
                      discard: @escaping () -> Void) -> some View {
        Section {
            Button {
                if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
            } label: {
                HStack {
                    Image(systemName: picked.contains(id) ? "checkmark.circle.fill" : "circle")
                    VStack(alignment: .leading) {
                        Text(title).foregroundColor(.primary)
                        Text(day).foregroundColor(.secondary)
                    }
                    Spacer()
                    Text(amount).foregroundColor(.primary).monospacedDigit()
                }
            }
            if picked.contains(id) {
                let kind: CategoryKind = income ? .income : .expense
                ChoiceRows(categories: store.book.categories.filter {
                    $0.ledgerId == ledgerId && $0.kind == kind && $0.archived != true
                }, income: income, choice: Binding(
                    get: { edited[id] ?? suggested[id] ?? ImportChoice(categoryId: "", reimbursable: false) },
                    set: { edited[id] = $0 }))
            }
            Button(T("捨棄"), role: .destructive, action: discard)
        }
    }

    /// New lines start picked; the guesses are redone against the book as it is now.
    private func refresh() {
        inbox.change { $0.prune(book: store.book) }
        let items = inbox.items
        var guesses: [String: ImportChoice] = [:]
        for accountId in accounts {
            let found = store.book.bankChoices(items.rows(accountId: accountId), ledgerId: ledger(of: accountId),
                                               accountId: accountId, learn: Automation.learn)
            for (rowId, choice) in found { guesses[rowId + "-" + accountId] = choice }
        }
        for (number, choice) in store.book.invoiceChoices(items.invoices, ledgerId: store.activeLedgerId,
                                                          accountId: invoiceAccount, fallback: "",
                                                          learn: Automation.learn) {
            guesses[number] = choice
        }
        suggested = guesses
        let ids = Set(items.bank.map(\.id) + items.invoices.map(\.number))
        picked = picked.intersection(ids).union(ids.subtracting(seen))
        seen = ids
    }

    private func write() {
        message = nil
        let items = inbox.items
        let chosen = suggested.merging(edited) { $1 }
        let picked = pickedHere
        let invoices = items.invoices.filter { picked.contains($0.number) }
        if !invoices.isEmpty && invoiceAccount.isEmpty {
            message = T("請選擇帳戶")
            return
        }
        let ok = store.run { book in
            for accountId in accounts {
                let lines = items.bank.filter { $0.accountId == accountId }
                if !lines.contains(where: { picked.contains($0.id) }) { continue }
                var choices: [String: ImportChoice] = [:]
                for line in lines { choices[line.row.id] = chosen[line.id] }
                try book.importBankRows(lines.map(\.row), ledgerId: ledger(of: accountId), accountId: accountId,
                                        learn: Automation.learn, choices: choices,
                                        skip: Set(lines.filter { !picked.contains($0.id) }.map(\.row.id)))
            }
            if !invoices.isEmpty {
                _ = try book.importInvoices(invoices, ledgerId: store.activeLedgerId, accountId: invoiceAccount,
                                            categoryId: "", learn: Automation.learn, choices: chosen)
            }
        }
        guard ok else {
            message = store.takeError()
            return
        }
        if !invoices.isEmpty { UserDefaults.standard.set(invoiceAccount, forKey: "einvoice.account") }
        inbox.change { $0.prune(book: store.book) }
    }
}
