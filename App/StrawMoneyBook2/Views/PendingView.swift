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
        merged.stampRecorded(today: Taipei.day(Date()).description)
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
        next.stampRecorded(today: Taipei.day(Date()).description)
        if next != items { (items, unsaved) = (next, true) }
        if loaded && unsaved { save() }
        return loaded && !unsaved
    }

    /// Puts archived lines back in the list. Returns what to tell the user when that did not work.
    func putBack(bank: [PendingImports.BankLine], invoices: [EInvoice], book: LedgerBook) -> String? {
        var refused = 0
        guard change({ refused = $0.takeBack(bank: bank, invoices: invoices, book: book) }) else {
            return T("待匯入清單無法儲存，下次同步會再試")
        }
        return refused == 0 ? nil : T("\(refused) 筆帳本已有，或已由另一筆代表，所以沒有放回。")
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
    /// The lines thrown away last, for 復原.
    @State private var undoBank: [PendingImports.BankLine] = []
    @State private var undoInvoices: [EInvoice] = []
    /// Counts the deletions, so that each one starts its own three seconds.
    @State private var undoRound = 0
    @State private var showRecorded = false
    @State private var editing: StrawCore.Transaction?
    /// Bank and invoices are looked at and saved one at a time.
    @State private var showInvoices = UserDefaults.standard.string(forKey: "shot") == "pending-invoice"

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
                        discard(bank: [line.id])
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
                        discard(invoices: [invoice.number])
                    }
                }
            }
            recordedSections
            Section {
                NavigationLink { ArchiveView() } label: { FALabel(T("已封存的明細"), "fa-box-archive") }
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
        .onChange(of: store.book) { _ in refresh() }
        .sheet(item: $editing) { EntryView(editing: $0).environmentObject(store) }
        .safeAreaInset(edge: .bottom) { undoBar }
        .onChange(of: showInvoices) { _ in message = nil }
    }

    @ViewBuilder private var batchActions: some View {
        Section {
            let allPicked = pickedHere.count == idsHere.count
            Button(allPicked ? T("取消全選") : T("全選")) {
                if allPicked { picked.subtract(idsHere) } else { picked.formUnion(idsHere) }
            }
            if !pickedHere.isEmpty {
                Button(T("封存已選（\(pickedHere.count)）"), action: discardPicked)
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
        if showInvoices { discard(invoices: pickedHere) } else { discard(bank: pickedHere) }
    }

    private func discard(bank ids: Set<String> = [], invoices numbers: Set<String> = []) {
        let items = inbox.items
        undoBank = (items.bank + (items.recordedBank ?? []).map(\.line)).filter { ids.contains($0.id) }
        undoInvoices = (items.invoices + (items.recordedInvoices ?? []).map(\.invoice)).filter { numbers.contains($0.number) }
        undoRound += 1
        inbox.change { $0.discard(bank: ids, invoices: numbers) }
    }

    @ViewBuilder private var undoBar: some View {
        let count = undoBank.count + undoInvoices.count
        if count > 0 {
            HStack {
                Text(T("已封存 \(count) 筆"))
                Spacer()
                Button(T("復原")) {
                    inbox.change { $0.restore(bank: undoBank, invoices: undoInvoices, book: store.book) }
                    (undoBank, undoInvoices) = ([], [])
                }
            }
            .padding()
            .background(.regularMaterial)
            .task(id: undoRound) {
                // Cancelled by the next deletion, which starts over.
                do { try await Task.sleep(nanoseconds: 3_000_000_000) } catch { return }
                (undoBank, undoInvoices) = ([], [])
            }
        }
    }

    /// Lines the book already has, kept out of the way but open to the user.
    @ViewBuilder private var recordedSections: some View {
        let recent = inbox.items.recentRecorded(today: Taipei.day(Date()).description)
        let bank = showInvoices ? [] : recent.bank
        let papers = showInvoices ? recent.invoices : []
        let count = bank.count + papers.count
        if count > 0 {
            Section {
                Button(showRecorded ? T("隱藏已排除的明細（\(count)）") : T("顯示已排除的明細（\(count)）")) {
                    showRecorded.toggle()
                }
                Button(T("看過了，封存")) {
                    inbox.change { $0.dismissRecorded(invoices: showInvoices) }
                    showRecorded = false
                }
            } footer: {
                Text(T("帳本裡已有相同的紀錄，這些明細不會寫入。判斷錯的可以改回來。7 天後自動封存。"))
            }
        }
        if showRecorded {
            ForEach(bank) { item in
                recordedItem(item.line.row.summary, item.line.row.dayKey,
                             MoneyFormat.text(item.line.row.amountMinor, signed: true), match: item.match,
                             merge: item.match.hasPrefix("einvoice-") ? { merge(item.line, into: item.match) } : nil,
                             force: { inbox.change { $0.force(bank: [item.line.id], invoices: [], book: store.book) } },
                             discard: { discard(bank: [item.line.id]) })
            }
            ForEach(papers) { item in
                let invoice = item.invoice
                recordedItem(invoice.merchant.isEmpty ? invoice.number : invoice.merchant, invoice.dayKey,
                             "\(invoice.amount)", match: item.match,
                             merge: item.match.hasPrefix("bank-") ? { merge(invoice, into: item.match) } : nil,
                             force: { inbox.change { $0.force(bank: [], invoices: [invoice.number], book: store.book) } },
                             discard: { discard(invoices: [invoice.number]) })
            }
        }
    }

    private func recordedItem(_ title: String, _ day: String, _ amount: String, match: String, merge: (() -> Void)?,
                              force: @escaping () -> Void, discard: @escaping () -> Void) -> some View {
        let entry = store.book.transactions.first { $0.id == match }
        return Section {
            EntryRow(title: title, detail: day,
                     notes: entry.map { [T("已記為：\($0.dayKey) \(recordedName($0))")] } ?? [],
                     amount: amount, tone: \.muted)
                .swipeActions(edge: .trailing) { Button(T("封存"), action: discard).tint(.orange) }
            if let entry { Button(T("查看或修改原紀錄")) { editing = entry } }
            if let merge { Button(T("併成一筆（記在銀行帳戶）"), action: merge) }
            Button(T("仍要匯入"), action: force)
        }
    }

    private func recordedName(_ entry: StrawCore.Transaction) -> String {
        if !entry.note.isEmpty { return entry.note }
        return store.book.categories.first { $0.id == entry.categoryId }?.name ?? T("未分類")
    }

    private func merge(_ line: PendingImports.BankLine, into: String) {
        var result = AutoImportResult()
        let ok = store.run {
            result = try $0.autoImportBankRows([line.row], ledgerId: ledger(of: line.accountId), accountId: line.accountId,
                                               learn: Automation.learn, into: into)
        }
        merged(ok, result)
    }

    private func merge(_ invoice: EInvoice, into: String) {
        var result = AutoImportResult()
        let ok = store.run {
            result = try $0.autoImportInvoices([invoice], ledgerId: store.activeLedgerId, accountId: nil,
                                               learn: Automation.learn, into: into)
        }
        merged(ok, result)
    }

    private func merged(_ ok: Bool, _ result: AutoImportResult) {
        message = !ok ? store.takeError() : result.merged == 0 ? T("無法併成一筆（原紀錄可能改過），請直接修改原紀錄。") : nil
        inbox.change {
            $0.queueReview(result.review, resolved: result.resolved)
            $0.prune(book: store.book)
        }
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
            .swipeActions(edge: .trailing) { Button(T("封存"), action: discard).tint(.orange) }
            if picked.contains(id) {
                let kind: CategoryKind = income ? .income : .expense
                ChoiceRows(categories: store.book.categories.filter {
                    $0.ledgerId == ledgerId && $0.kind == kind && $0.archived != true
                }, income: income, choice: Binding(
                    get: { choice(of: id) },
                    set: { edited[id] = $0 }))
            }
        }
    }

    /// New lines start picked; the guesses are redone against the book as it is now.
    private func refresh() {
        inbox.change {
            $0.invoiceLedgerId = store.activeLedgerId
            $0.prune(book: store.book)
        }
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
                let forced = Set(lines.filter { items.forced?.contains($0.id) == true }.map(\.row.id))
                try book.importBankRows(lines.map(\.row), ledgerId: ledger(of: accountId), accountId: accountId,
                                        learn: Automation.learn, choices: choices,
                                        skip: Set(lines.filter { !picked.contains($0.id) }.map(\.row.id)),
                                        force: forced)
                // The categories were on screen when the user pressed 寫入.
                book.markConfirmed(ids: Set(lines.filter { picked.contains($0.id) }.map(\.id)))
                book.markSeparate(ids: Set(lines.filter { picked.contains($0.id) && forced.contains($0.row.id) }.map(\.id)))
            }
            if !invoices.isEmpty {
                _ = try book.importInvoices(invoices, ledgerId: store.activeLedgerId, accountId: invoiceAccount,
                                            categoryId: "", learn: Automation.learn, choices: chosen)
                book.markConfirmed(ids: Set(invoices.map { "einvoice-" + $0.number }))
                book.markSeparate(ids: Set(invoices.map { "einvoice-" + $0.number }.filter { items.forced?.contains($0) == true }))
            }
        }
        guard ok else {
            message = store.takeError()
            return
        }
        (undoBank, undoInvoices) = ([], [])
        if !invoices.isEmpty { UserDefaults.standard.set(invoiceAccount, forKey: "einvoice.account") }
        inbox.change { $0.prune(book: store.book) }
    }
}
