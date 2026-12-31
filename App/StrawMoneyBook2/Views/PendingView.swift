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

    /// False while the file cannot be read: it is left as it is.
    private var loaded = false
    /// What is in memory has not reached the file.
    private var unsaved = false

    private init() {
        items = PendingImports()
        load()
    }

    private func load() {
        let result = PendingImports.load(from: Self.url)
        if let aside = result.setAside { AppLog.shared.write("暫存清單無法解讀，原檔保留為 \(aside.lastPathComponent)") }
        guard let found = result.items else { return AppLog.shared.write("暫存清單無法讀取，先不寫入") }
        loaded = true
        // What arrived while the file could not be read joins it.
        var merged = found
        merged.merge(items)
        unsaved = merged != found
        items = merged
    }

    /// False while the file cannot be read; nothing is booked without the user then, as the list of
    /// thrown away lines is in it.
    var ready: Bool {
        if !loaded { load() }
        return loaded
    }

    /// True when the list is on disk afterwards.
    @discardableResult
    func change(_ body: (inout PendingImports) -> Void) -> Bool {
        if !loaded { load() }
        var next = items
        body(&next)
        if next != items { (items, unsaved) = (next, true) }
        if loaded && unsaved { save() }
        return loaded && !unsaved
    }

    private func save() {
        do {
            try JSONEncoder().encode(items).write(to: Self.url, options: [.atomic, .completeFileProtection])
            unsaved = false
        } catch {
            AppLog.shared.write("暫存清單無法儲存：\(error.localizedDescription)")
        }
    }

    /// Asked for by the user, so it is written even over a file that could not be read.
    func clear() {
        (items, loaded, unsaved) = (PendingImports(), true, true)
        save()
        // The lists set aside as unreadable hold the same kind of lines.
        let folder = Self.url.deletingLastPathComponent()
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where file.lastPathComponent.hasPrefix(Self.url.lastPathComponent + ".broken-") {
            try? FileManager.default.removeItem(at: file)
        }
    }
}

/// 待匯入清單：勾選、改分類後寫入帳本。
struct PendingView: View {
    @EnvironmentObject private var store: BookStore
    @ObservedObject private var inbox = PendingInbox.shared
    @State private var picked: Set<String> = []
    @State private var maybe: Set<String> = []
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

    private var idsHere: [String] {
        showInvoices ? inbox.items.invoices.map(\.number) : inbox.items.bank.map(\.id)
    }

    /// Picked lines that can share one category: same book, same direction.
    private struct BatchGroup: Identifiable {
        let ledgerId: String
        let income: Bool
        var ids: [String]
        var id: String { ledgerId + (income ? "-in" : "-out") }
    }

    private var batchGroups: [BatchGroup] {
        let lines: [(id: String, ledgerId: String, income: Bool)] = showInvoices
            ? inbox.items.invoices.map { ($0.number, store.activeLedgerId, false) }
            : inbox.items.bank.map { ($0.id, ledger(of: $0.accountId), $0.row.amountMinor >= 0) }
        var groups: [BatchGroup] = []
        for line in lines where picked.contains(line.id) {
            if let index = groups.firstIndex(where: { $0.ledgerId == line.ledgerId && $0.income == line.income }) {
                groups[index].ids.append(line.id)
            } else {
                groups.append(BatchGroup(ledgerId: line.ledgerId, income: line.income, ids: [line.id]))
            }
        }
        return groups
    }

    private var accounts: [String] { Set(inbox.items.bank.map(\.accountId)).sorted() }

    private func ledger(of accountId: String) -> String {
        store.book.accounts.first { $0.id == accountId }?.ledgerId ?? store.activeLedgerId
    }

    var body: some View {
        ThemedList {
            Section {
                Picker(T("來源"), selection: $showInvoices) {
                    Text(T("銀行（\(inbox.items.bank.count)）")).tag(false)
                    Text(T("電子發票（\(inbox.items.invoices.count)）")).tag(true)
                }
                .pickerStyle(.segmented)
            }
            if showInvoices ? inbox.items.invoices.isEmpty : inbox.items.bank.isEmpty {
                Text(T("沒有待匯入的明細")).themeColor(\.muted)
            }
            if !idsHere.isEmpty { batchActions }
            ForEach(showInvoices ? [] : accounts, id: \.self) { accountId in
                Section {
                    Text(store.name(ofAccount: accountId)).font(.headline)
                }
                ForEach(inbox.items.bank.filter { $0.accountId == accountId }) { line in
                    let income = line.row.amountMinor >= 0
                    item(line.id, line.row.summary, line.row.dayKey, MoneyFormat.text(line.row.amountMinor, signed: true),
                         ledgerId: ledger(of: accountId), income: income,
                         doubt: line.row.maybeRepeat == true ? T("可能重複") : T("可能已記過")) {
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
            if let message { Text(message).themeColor(\.danger) }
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

    @ViewBuilder private var batchActions: some View {
        Section {
            let allPicked = pickedHere.count == idsHere.count
            Button(allPicked ? T("取消全選") : T("全選")) {
                if allPicked { picked.subtract(idsHere) } else { picked.formUnion(idsHere) }
            }
            if !pickedHere.isEmpty {
                ConfirmButton(T("捨棄已選（\(pickedHere.count)）"), action: discardPicked)
            }
        }
        let groups = batchGroups
        ForEach(groups) { group in
            Section {
                batchRows(group)
            } header: {
                let kind = group.income ? T("收入") : T("支出")
                let book = Set(groups.map(\.ledgerId)).count > 1
                    ? (store.book.ledgers.first { $0.id == group.ledgerId }?.name ?? "") + " · " : ""
                Text(book + T("批量修改\(kind)（\(group.ids.count) 筆）"))
            }
        }
    }

    @ViewBuilder private func batchRows(_ group: BatchGroup) -> some View {
        let now = group.ids.map(choice(of:))
        let shared = Set(now.map(\.categoryId))
        let kind: CategoryKind = group.income ? .income : .expense
        // An id no category has, so that "uncategorised" can still be chosen when the lines differ.
        let mixed = "mixed"
        GroupedPicker(title: T("分類"), selection: Binding(
            get: { shared.count == 1 ? shared.first! : mixed },
            set: { id in change(group.ids) { $0.categoryId = id } }),
                      groups: categoryGroups(store.book.categories.filter {
                          $0.ledgerId == group.ledgerId && $0.kind == kind && $0.archived != true
                      }),
                      emptyLabel: T("未分類"), placeholder: shared.count == 1 ? nil : T("多種分類"))
        if !group.income {
            Toggle(T("可報銷"), isOn: Binding(
                get: { now.allSatisfy(\.reimbursable) },
                set: { on in change(group.ids) { $0.reimbursable = on } }))
        }
    }

    private func choice(of id: String) -> ImportChoice {
        edited[id] ?? suggested[id] ?? ImportChoice(categoryId: "", reimbursable: false)
    }

    private func change(_ ids: [String], _ body: (inout ImportChoice) -> Void) {
        for id in ids {
            var next = choice(of: id)
            body(&next)
            edited[id] = next
        }
    }

    private func discardPicked() {
        let ids = pickedHere
        let invoices = showInvoices
        inbox.change { $0.discard(bank: invoices ? [] : ids, invoices: invoices ? ids : []) }
    }

    private func item(_ id: String, _ title: String, _ day: String, _ amount: String, ledgerId: String, income: Bool,
                      doubt: String = T("可能已記過"), discard: @escaping () -> Void) -> some View {
        Section {
            Button {
                if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
            } label: {
                HStack {
                    SelectMark(on: picked.contains(id))
                    EntryRow(icon: store.icon(ofCategory: (edited[id] ?? suggested[id])?.categoryId ?? ""),
                             title: title, detail: day,
                             notes: maybe.contains(id) ? [doubt] : [], noteTone: \.danger,
                             amount: amount, tone: income ? \.ok : \.danger)
                }
            }
            if picked.contains(id) {
                let kind: CategoryKind = income ? .income : .expense
                ChoiceRows(categories: store.book.categories.filter {
                    $0.ledgerId == ledgerId && $0.kind == kind && $0.archived != true
                }, income: income, choice: Binding(
                    get: { choice(of: id) },
                    set: { edited[id] = $0 }))
            }
            ConfirmButton(T("捨棄"), action: discard)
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
        // What the other source seems to have booked starts unpicked.
        var doubtful = Set(items.bank.filter {
            $0.row.amountMinor < 0 && store.book.mayBeBooked(amountMinor: $0.row.amountMinor, dayKey: $0.row.dayKey,
                                                              prefix: "einvoice-")
        }.map(\.id) + items.invoices.filter {
            store.book.mayBeBooked(amountMinor: MinorAmount($0.amount) * 100, dayKey: $0.dayKey, prefix: "bank-")
                || store.book.mayBeBooked(amountMinor: MinorAmount($0.amount) * 100, dayKey: $0.dayKey, prefix: "card-")
        }.map(\.number))
        // The same purchase waiting from both sources: the invoice starts unpicked.
        let twins = Set(items.invoices.filter { invoice in
            guard let day = CivilDate(dayKey: invoice.dayKey)?.dayNumber else { return false }
            return items.bank.contains {
                $0.row.amountMinor == -MinorAmount(invoice.amount) * 100
                    && CivilDate(dayKey: $0.row.dayKey).map { abs($0.dayNumber - day) <= 3 } == true
            }
        }.map(\.number))
        doubtful.formUnion(twins)
        for accountId in Set(items.bank.map(\.accountId)) {
            let unsure = store.book.doubtfulTopUps(items.rows(accountId: accountId), accountId: accountId)
            doubtful.formUnion(items.bank.filter { $0.accountId == accountId && unsure.contains($0.row.id) }.map(\.id))
        }
        doubtful.formUnion(items.bank.filter { $0.row.maybeRepeat == true }.map(\.id))
        maybe = doubtful
        picked = picked.intersection(ids).union(ids.subtracting(seen).subtracting(doubtful))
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
