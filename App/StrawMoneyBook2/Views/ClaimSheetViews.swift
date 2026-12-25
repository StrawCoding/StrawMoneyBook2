import SwiftUI
import StrawCore

/// 請款單，依 SMB `ClaimSheetListPage.vue`、`ClaimSheetDetailPage.vue`、`ClaimSheetEditPage.vue`。

func claimStatusLabel(_ sheet: ClaimSheet, _ book: LedgerBook) -> String {
    if sheet.paidDay != nil { return T("已完成") }
    if book.claimPaid(sheet) > 0 { return T("收款中") }
    switch sheet.status ?? "draft" {
    case "submitted": return T("已送出")
    case "in_review": return T("審核中")
    case "approved": return T("待入帳")
    case "rejected": return T("已作廢")
    default: return T("草稿")
    }
}

extension ClaimItem {
    var typeLabel: String { source == .advance ? T("代收") : isIncome ? T("收入") : T("支出") }
    var sourceLabel: String {
        switch source {
        case .manual: return T("手動項目")
        case .reimbursement: return T("導入報銷")
        case .loan: return T("導入借出")
        case .advance: return T("代收項目")
        }
    }
    var displayTitle: String { title.isEmpty ? T("未命名項目") : title }
}

extension BookStore {
    func claimCategoryName(_ item: ClaimItem) -> String {
        switch item.source {
        case .advance: return T("代收")
        case .loan: return T("導入借出")
        default: return item.categoryId.map { name(ofCategory: $0) } ?? T("未分類")
        }
    }

    func claimIcon(_ item: ClaimItem) -> String {
        switch item.source {
        case .advance: return "fa-hand-holding-dollar"
        case .loan: return "fa-handshake"
        default: return item.categoryId.map { icon(ofCategory: $0) } ?? "fa-tag"
        }
    }
}

private struct Metric: View {
    let title: String
    let amount: MinorAmount

    var body: some View {
        HStack {
            Text(title).foregroundColor(.secondary)
            Spacer()
            Text(MoneyFormat.text(amount)).monospacedDigit()
        }
    }
}

private struct Badge: View {
    let text: String

    var body: some View {
        Text(text).font(.caption2).foregroundColor(.secondary)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Color.secondary.opacity(0.14))
            .clipShape(Capsule())
    }
}

struct ClaimsView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var completed = false
    @State private var adding = false
    @State private var paying: ClaimSheet?

    var body: some View {
        let sheets = store.claims.filter { ($0.paidDay != nil) == completed }
        let open = store.claims.filter { $0.paidDay == nil && $0.status != "rejected" }
        NavigationView {
            List {
                Section {
                    Metric(title: T("待完成請款"),
                           amount: open.reduce(0) { $0 + store.book.claimRemaining($1) })
                    Button { adding = true } label: { Label(T("新增請款單"), systemImage: "plus") }
                        .accessibilityIdentifier("claim-create")
                }
                Picker(T("狀態"), selection: $completed) {
                    Text(T("進行中")).tag(false)
                    Text(T("已完成")).tag(true)
                }
                .pickerStyle(.segmented)
                if sheets.isEmpty {
                    Text(completed ? T("目前沒有已完成請款單") : T("目前沒有請款單")).foregroundColor(.secondary)
                }
                ForEach(sheets) { sheet in row(sheet) }
            }
            .navigationTitle(T("請款單"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(T("關閉")) { dismiss() } } }
            .sheet(isPresented: $adding) { ClaimForm(sheet: nil, preselected: []) }
            .sheet(item: $paying) { PayClaimForm(sheet: $0) }
        }
        .navigationViewStyle(.stack)
    }

    private func row(_ sheet: ClaimSheet) -> some View {
        let paid = store.book.claimPaid(sheet)
        let remaining = store.book.claimRemaining(sheet)
        return VStack(alignment: .leading, spacing: 6) {
            NavigationLink { ClaimDetailView(claimId: sheet.id) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(sheet.title.isEmpty ? T("未命名請款單") : sheet.title).font(.headline)
                        Spacer()
                        Text(MoneyFormat.text(store.book.claimTotal(sheet))).monospacedDigit()
                    }
                    HStack(spacing: 6) {
                        Badge(text: claimStatusLabel(sheet, store.book))
                        Text(T("\(store.book.claimItems(sheet).count) 項"))
                        if let name = sheet.counterparty { Text(name).lineLimit(1) }
                        Spacer()
                        Text(sheet.updatedDay ?? sheet.createdDay)
                    }
                    .font(.caption).foregroundColor(.secondary)
                    if paid > 0 && remaining > 0 {
                        Metric(title: T("剩餘未收"), amount: remaining).font(.caption)
                    }
                }
            }
            if sheet.paidDay == nil && sheet.status != "rejected" && remaining > 0 {
                Button(T("入帳")) { paying = sheet }.buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 2)
    }
}

struct ClaimDetailView: View {
    let claimId: String

    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var paying: ClaimSheet?
    @State private var editing: ClaimSheet?
    @State private var deleting = false
    @State private var restoring = false
    @State private var report: DataView.SharedFile?
    @State private var correcting: ClaimPayment?

    var body: some View {
        if let sheet = store.claims.first(where: { $0.id == claimId }) {
            content(sheet)
        } else {
            Color.clear
        }
    }

    private func content(_ sheet: ClaimSheet) -> some View {
        let items = store.book.claimItems(sheet)
        let total = store.book.claimTotal(sheet)
        let paid = store.book.claimPaid(sheet)
        let rejected = sheet.status == "rejected"
        return List {
            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(sheet.title).font(.title3.bold())
                        Badge(text: claimStatusLabel(sheet, store.book))
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(MoneyFormat.text(total)).font(.title3.bold()).monospacedDigit()
                        Text(T("淨額")).font(.caption).foregroundColor(.secondary)
                    }
                }
                Metric(title: T("已入帳"), amount: paid)
                Metric(title: T("剩餘未收"), amount: store.book.claimRemaining(sheet))
                HStack { Text(T("項目數")).foregroundColor(.secondary); Spacer(); Text("\(items.count)") }
                if let name = sheet.counterparty {
                    HStack { Text(T("請款對象")).foregroundColor(.secondary); Spacer(); Text(name) }
                }
                HStack {
                    Text(T("更新時間")).foregroundColor(.secondary)
                    Spacer()
                    Text(sheet.updatedDay ?? sheet.createdDay)
                }
                if let note = sheet.note { Text(note).font(.callout) }
            }
            Section {
                if sheet.paidDay == nil && !rejected {
                    Button(T("入帳")) { paying = sheet }
                    Button(T("編輯")) { editing = sheet }
                }
                if rejected { Button(T("改回草稿")) { store.run { try $0.setClaimStatus(id: claimId, to: "draft") } } }
                if paid > 0 { Button(T("還原請款")) { restoring = true } }
                Button(T("匯出")) { export(sheet) }.accessibilityIdentifier("claim-export")
                Button(T("刪除"), role: .destructive) { deleting = true }
            }
            Section(T("\(items.count) 項")) {
                if items.isEmpty { Text(T("尚未加入項目")).foregroundColor(.secondary) }
                ForEach(items) { item in itemRow(item) }
            }
            Section(T("入帳紀錄")) {
                if (sheet.payments ?? []).isEmpty { Text(T("尚未入帳")).foregroundColor(.secondary) }
                ForEach(sheet.payments ?? []) { payment in
                    Button { correcting = payment } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(payment.dayKey).foregroundColor(.primary)
                                let account = store.name(ofAccount: payment.accountId)
                                if !account.isEmpty { Badge(text: account) }
                            }
                            Spacer()
                            Text(MoneyFormat.text(payment.amountMinor)).foregroundColor(.primary).monospacedDigit()
                        }
                    }
                }
                if !(sheet.payments ?? []).isEmpty {
                    Text(T("點一筆紀錄可修改或刪除")).font(.footnote).foregroundColor(.secondary)
                }
            }
        }
        .navigationTitle(T("請款單明細"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $paying) { PayClaimForm(sheet: $0) }
        .sheet(item: $editing) { ClaimForm(sheet: $0, preselected: []) }
        .sheet(item: $report) { ClaimPreview(url: $0.url) }
        .sheet(item: $correcting) { payment in
            ClaimPaymentEditor(claimId: claimId, payment: payment,
                               note: store.book.claimPaymentNote(claimId: claimId, paymentId: payment.id))
        }
        .confirmationDialog(T("確定要刪除請款單「\(sheet.title)」？"), isPresented: $deleting, titleVisibility: .visible) {
            Button(T("刪除"), role: .destructive) {
                if store.run({ try $0.deleteClaim(id: claimId) }) { dismiss() }
            }
        }
        .confirmationDialog(T("確定要將請款單「\(sheet.title)」還原成未完成？"), isPresented: $restoring,
                            titleVisibility: .visible) {
            Button(T("還原請款"), role: .destructive) { store.run { try $0.setClaimStatus(id: claimId, to: "draft") } }
        }
    }

    private func itemRow(_ item: ClaimItem) -> some View {
        HStack(alignment: .top) {
            CategoryIcon(icon: store.claimIcon(item)).frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.displayTitle)
                HStack(spacing: 4) {
                    Badge(text: store.claimCategoryName(item))
                    if item.typeLabel != store.claimCategoryName(item) { Badge(text: item.typeLabel) }
                    Badge(text: item.sourceLabel)
                }
                if let day = item.dayKey { Text(day).font(.caption).foregroundColor(.secondary) }
                if item.settledMinor > 0 {
                    Text(T("已回寫 \(MoneyFormat.text(item.settledMinor))")).font(.caption).foregroundColor(.secondary)
                }
                if !item.note.isEmpty { Text(item.note).font(.caption).foregroundColor(.secondary) }
            }
            Spacer()
            Text(MoneyFormat.text(item.amountMinor)).monospacedDigit()
        }
    }

    private func export(_ sheet: ClaimSheet) {
        report = ClaimPDF.write(sheet, store: store).map { DataView.SharedFile(url: $0) }
    }
}

/// Creating is SMB's three steps (基本資料 → 項目 → 確認); editing shows everything on one page.
struct ClaimForm: View {
    let sheet: ClaimSheet?

    private enum Source: Hashable { case manual, reimburse, borrow }
    private struct Editing: Identifiable {
        let id = UUID()
        var line: ClaimLine?
    }

    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var step: Int
    @State private var source: Source
    @State private var title: String
    @State private var counterparty: String
    @State private var note: String
    @State private var picked: Set<String>
    /// 本次請款金額 as typed; no entry means the whole claimable amount.
    @State private var amounts: [String: String]
    @State private var lines: [ClaimLine]
    @State private var editing: Editing?
    @State private var formError: String?

    init(sheet: ClaimSheet?, preselected: [String]) {
        self.sheet = sheet
        _step = State(initialValue: sheet == nil ? 1 : 0)
        _source = State(initialValue: preselected.isEmpty ? .manual : .reimburse)
        _title = State(initialValue: sheet?.title ?? "")
        _counterparty = State(initialValue: sheet?.counterparty ?? "")
        _note = State(initialValue: sheet?.note ?? "")
        _picked = State(initialValue: Set(sheet?.transactionIds ?? preselected))
        _amounts = State(initialValue: (sheet?.amounts ?? [:]).mapValues(editableAmount))
        _lines = State(initialValue: sheet?.lines ?? [])
    }

    private var ledgerId: String { sheet?.ledgerId ?? store.activeLedgerId }

    private var choices: [StrawCore.Transaction] {
        let mine = Set(sheet?.transactionIds ?? [])
        // Newest first, as SMB lists them; receipts fill expenses in this order.
        return (store.book.transactions.filter { mine.contains($0.id) }
            + store.book.unclaimedExpenses(ledgerId: ledgerId)).sorted { $0.dayKey > $1.dayKey }
    }

    /// This claim's amount for one expense, or nil when the typed text is not usable.
    private func amount(_ tx: StrawCore.Transaction) -> MinorAmount? {
        let full = store.book.claimableMinor(tx)
        guard let text = amounts[tx.id], !text.isEmpty else { return full }
        return positiveMinor(text).flatMap { $0 <= full ? $0 : nil }
    }

    private var total: MinorAmount {
        choices.filter { picked.contains($0.id) }.reduce(0) { $0 + (amount($1) ?? 0) }
            + lines.reduce(0) { $0 + $1.amountMinor }
    }

    private var itemCount: Int { choices.filter { picked.contains($0.id) }.count + lines.count }

    private var titleHint: String? {
        title.trimmingCharacters(in: .whitespaces).isEmpty ? T("請填寫請款標題") : nil
    }

    private var itemHint: String? {
        if itemCount == 0 { return T("請至少加入一項（手動或匯入）") }
        if lines.contains(where: { $0.loanId == nil && $0.isAdvance != true && $0.categoryId == nil }) {
            return T("手動項目請選擇分類")
        }
        if choices.contains(where: { picked.contains($0.id) && amount($0) == nil }) { return T("請確認各項目金額") }
        return nil
    }

    var body: some View {
        NavigationView {
            Form {
                if step > 0 {
                    ProgressView(value: Double(step), total: 3)
                }
                if step == 0 || step == 1 { basics }
                if step == 0 || step == 2 { itemSections }
                if step == 3 { review }
                if let hint = step == 1 ? titleHint : step == 0 ? titleHint ?? itemHint : itemHint {
                    Text(hint).font(.footnote).foregroundColor(.secondary)
                }
                if let formError { Text(formError).foregroundColor(.red) }
                if step > 0 {
                    if step < 3 {
                        Button(T("下一步")) { step += 1 }
                            .disabled((step == 1 ? titleHint : itemHint) != nil)
                            .accessibilityIdentifier("claim-next")
                    }
                    if step > 1 { Button(T("上一步")) { step -= 1 } }
                }
            }
            .navigationTitle(sheet == nil ? T("新增請款單") : T("編輯請款單"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if step == 0 || step == 3 {
                        Button(T("儲存"), action: save).disabled(titleHint != nil || itemHint != nil)
                    }
                }
            }
            .sheet(item: $editing) { target in
                ClaimLineEditor(line: target.line, ledgerId: ledgerId,
                                save: { line in
                                    if let i = lines.firstIndex(where: { $0.id == line.id }) { lines[i] = line }
                                    else { lines.append(line) }
                                },
                                remove: { id in lines.removeAll { $0.id == id } })
            }
        }
        .navigationViewStyle(.stack)
    }

    @ViewBuilder private var basics: some View {
        Section(T("標題")) {
            TextField(T("例如：三月請款單"), text: $title).accessibilityIdentifier("claim-title")
        }
        Section(T("請款對象")) { TextField(T("例如：公司"), text: $counterparty) }
        Section(T("備註")) { TextField(T("可選填"), text: $note) }
    }

    @ViewBuilder private var itemSections: some View {
        Section {
            HStack {
                Text(T("已選 \(itemCount) 項")).foregroundColor(.secondary)
                Spacer()
                Text(T("請款淨額")).foregroundColor(.secondary)
                Text(MoneyFormat.text(total)).monospacedDigit()
            }
            Picker(T("項目"), selection: $source) {
                Text(T("手動")).tag(Source.manual)
                Text(T("匯入報銷")).tag(Source.reimburse)
                Text(T("匯借")).tag(Source.borrow)
            }
            .pickerStyle(.segmented)
        }
        switch source {
        case .manual: manualSection
        case .reimburse: reimburseSection
        case .borrow: borrowSection
        }
    }

    private var manualSection: some View {
        Section(T("手動項目")) {
            ForEach(lines.filter { $0.loanId == nil }) { line in
                Button { editing = Editing(line: line) } label: {
                    HStack {
                        CategoryIcon(icon: line.isAdvance == true ? "fa-hand-holding-dollar"
                                     : line.categoryId.map { store.icon(ofCategory: $0) } ?? "fa-tag")
                            .frame(width: 24)
                        VStack(alignment: .leading) {
                            Text(line.title).foregroundColor(.primary)
                            Text(line.isAdvance == true ? T("代收") : line.isIncome == true ? T("收入") : T("支出"))
                                .font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Text(MoneyFormat.text(line.amountMinor)).foregroundColor(.primary).monospacedDigit()
                    }
                }
            }
            Button { editing = Editing(line: nil) } label: { Label(T("新增項目"), systemImage: "plus") }
                .accessibilityIdentifier("claim-add-item")
        }
    }

    private var reimburseSection: some View {
        let all = choices
        return Section(T("導入報銷")) {
            if all.isEmpty { Text(T("目前沒有可導入的報銷項目")).foregroundColor(.secondary) }
            if !all.isEmpty {
                let allPicked = all.allSatisfy { picked.contains($0.id) }
                Button(allPicked ? T("取消全選") : T("全選")) {
                    picked = allPicked ? [] : Set(all.map(\.id))
                }
            }
            ForEach(all) { tx in
                VStack(alignment: .leading, spacing: 4) {
                    check(picked.contains(tx.id), store.title(of: tx),
                          [tx.dayKey, tx.note].filter { !$0.isEmpty }.joined(separator: " · "),
                          store.book.claimableMinor(tx)) {
                        if picked.contains(tx.id) { picked.remove(tx.id); amounts[tx.id] = nil }
                        else { picked.insert(tx.id) }
                    }
                    if picked.contains(tx.id) {
                        HStack {
                            Text(T("本次請款金額")).font(.caption).foregroundColor(.secondary)
                            TextField(editableAmount(store.book.claimableMinor(tx)),
                                      text: Binding(get: { amounts[tx.id] ?? "" }, set: { amounts[tx.id] = $0 }))
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                }
            }
        }
    }

    private var borrowSection: some View {
        let loans = (store.book.loans ?? []).filter { loan in
            loan.ledgerId == ledgerId && loan.isLend
                && (loan.remainingMinor > 0 || lines.contains { $0.loanId == loan.id })
        }
        return Section(T("導入借出")) {
            if loans.isEmpty { Text(T("目前沒有可導入的未完成借出")).foregroundColor(.secondary) }
            ForEach(loans) { loan in
                let included = lines.contains { $0.loanId == loan.id }
                check(included, loan.counterparty, loan.dayKey, loan.remainingMinor) {
                    if included { lines.removeAll { $0.loanId == loan.id } }
                    else {
                        lines.append(ClaimLine(title: loan.counterparty, amountMinor: loan.remainingMinor,
                                               loanId: loan.id, isIncome: true, dayKey: loan.dayKey))
                    }
                }
            }
        }
    }

    @ViewBuilder private var review: some View {
        Section {
            Text(title).font(.headline)
            if !counterparty.isEmpty { Text(counterparty) }
            if !note.isEmpty { Text(note).foregroundColor(.secondary) }
            Metric(title: T("請款淨額"), amount: total)
        }
        Section(T("\(itemCount) 項")) {
            ForEach(choices.filter { picked.contains($0.id) }) { tx in
                Metric(title: store.title(of: tx), amount: amount(tx) ?? 0)
            }
            ForEach(lines) { Metric(title: $0.title, amount: $0.amountMinor) }
        }
    }

    private func check(_ on: Bool, _ title: String, _ detail: String, _ amount: MinorAmount,
                       _ toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            HStack {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                VStack(alignment: .leading) {
                    Text(title).foregroundColor(.primary)
                    Text(detail).font(.caption).foregroundColor(.secondary).lineLimit(1)
                }
                Spacer()
                Text(MoneyFormat.text(amount)).foregroundColor(.primary).monospacedDigit()
            }
        }
        .buttonStyle(.borderless)
    }

    private func save() {
        let ids = store.book.transactions.map(\.id).filter(picked.contains)
        var overrides: [String: MinorAmount] = [:]
        for tx in choices where picked.contains(tx.id) { overrides[tx.id] = amount(tx) }
        let day = store.today.description
        let ledgerId = self.ledgerId
        let ok = store.run { book in
            if let sheet {
                try book.updateClaim(id: sheet.id, title: title, transactionIds: ids, lines: lines,
                                     counterparty: counterparty, note: note, amounts: overrides, day: day)
            } else {
                try book.createClaim(ledgerId: ledgerId, title: title, transactionIds: ids, lines: lines, day: day,
                                     counterparty: counterparty, note: note, amounts: overrides)
            }
        }
        if let message = store.formResult(ok) { formError = message } else { dismiss() }
    }
}

/// SMB `ClaimSheetManualItemSheet.vue`: 類型、分類、描述、金額。
struct ClaimLineEditor: View {
    let line: ClaimLine?
    let ledgerId: String
    let save: (ClaimLine) -> Void
    let remove: (String) -> Void

    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var type: String
    @State private var categoryId: String
    @State private var title: String
    @State private var amount: String

    init(line: ClaimLine?, ledgerId: String, save: @escaping (ClaimLine) -> Void,
         remove: @escaping (String) -> Void) {
        self.line = line
        self.ledgerId = ledgerId
        self.save = save
        self.remove = remove
        _type = State(initialValue: line?.isAdvance == true ? "advance" : line?.isIncome == true ? "income" : "expense")
        _categoryId = State(initialValue: line?.categoryId ?? "")
        _title = State(initialValue: line?.title ?? "")
        _amount = State(initialValue: line.map { editableAmount($0.amountMinor) } ?? "")
    }

    var body: some View {
        let kind: CategoryKind = type == "income" ? .income : .expense
        NavigationView {
            Form {
                Picker(T("類型"), selection: $type) {
                    Text(T("支出")).tag("expense")
                    Text(T("收入")).tag("income")
                    Text(T("代收")).tag("advance")
                }
                .pickerStyle(.segmented)
                .onChange(of: type) { _ in categoryId = "" }
                if type == "advance" {
                    Text(T("代收項目會在完成請款後建立代收紀錄")).font(.footnote).foregroundColor(.secondary)
                } else {
                    GroupedPicker(title: T("分類"), selection: $categoryId,
                                  groups: categoryGroups(store.categories(kind: kind)))
                }
                TextField(T("項目描述"), text: $title)
                TextField(T("金額"), text: $amount).keyboardType(.decimalPad)
                    .accessibilityIdentifier("claim-item-amount")
                if let line {
                    Button(T("刪除"), role: .destructive) { remove(line.id); dismiss() }
                }
            }
            .navigationTitle(T("編輯項目"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(T("完成"), action: done)
                        .disabled(positiveMinor(amount) == nil || (type != "advance" && categoryId.isEmpty))
                        .accessibilityIdentifier("claim-item-done")
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func done() {
        guard let value = positiveMinor(amount) else { return }
        let fallback = type == "advance" ? T("代收項目") : type == "income" ? T("收入項目") : T("支出項目")
        let name = title.trimmingCharacters(in: .whitespaces)
        var result = line ?? ClaimLine(title: "", amountMinor: value, dayKey: store.today.description)
        result.title = name.isEmpty ? fallback : name
        result.amountMinor = value
        result.isAdvance = type == "advance" ? true : nil
        result.isIncome = type == "income" ? true : nil
        result.categoryId = type == "advance" ? nil : categoryId
        save(result)
        dismiss()
    }
}

/// SMB `ClaimSheetRecordPaymentSheet.vue`.
struct PayClaimForm: View {
    let sheet: ClaimSheet

    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var accountId = ""
    @State private var date = Date()
    @State private var amount = ""
    @State private var note = ""
    @State private var advanceIds: Set<String> = []
    @State private var formError: String?

    var body: some View {
        let remaining = store.book.claimRemaining(sheet)
        let value: MinorAmount? = amount.isEmpty ? remaining : positiveMinor(amount)
        let offsettable = store.book.claimOffsettable(sheet, receiving: value ?? 0)
        let usable = (store.book.advances ?? []).filter { $0.ledgerId == sheet.ledgerId && $0.availableMinor > 0 }
        let capacity = usable.filter { advanceIds.contains($0.id) }.reduce(MinorAmount(0)) { $0 + $1.availableMinor }
        let cash = max(0, (value ?? 0) - min(capacity, offsettable))
        NavigationView {
            Form {
                Section {
                    HStack { Text(T("請款單")).foregroundColor(.secondary); Spacer(); Text(sheet.title) }
                    if let name = sheet.counterparty {
                        HStack { Text(T("請款對象")).foregroundColor(.secondary); Spacer(); Text(name) }
                    }
                    Metric(title: T("淨額"), amount: store.book.claimTotal(sheet))
                    Metric(title: T("已入帳"), amount: store.book.claimPaid(sheet))
                    Metric(title: T("剩餘未收"), amount: remaining)
                }
                Section(T("本次入帳金額")) {
                    TextField(editableAmount(remaining), text: $amount).keyboardType(.decimalPad)
                }
                if !usable.isEmpty {
                    Section(T("用代收款沖銷")) {
                        ForEach(usable) { advance in
                            Button {
                                if advanceIds.contains(advance.id) { advanceIds.remove(advance.id) }
                                else { advanceIds.insert(advance.id) }
                            } label: {
                                HStack {
                                    Image(systemName: advanceIds.contains(advance.id) ? "checkmark.circle.fill" : "circle")
                                    Text(advance.note.isEmpty ? T("代收") : advance.note).foregroundColor(.primary)
                                    Spacer()
                                    Text(MoneyFormat.text(advance.availableMinor)).foregroundColor(.primary)
                                }
                            }
                        }
                        if !advanceIds.isEmpty && offsettable <= 0 {
                            Text(T("這張請款單沒有可供代收抵扣的匯入報銷項目。"))
                                .font(.footnote).foregroundColor(.secondary)
                        }
                        if cash == 0 && value != nil {
                            Text(T("本次將全額以代收抵扣，不再建立新的入帳交易。"))
                                .font(.footnote).foregroundColor(.secondary)
                        }
                    }
                }
                Section {
                    AccountPicker(title: T("入帳帳戶"), selection: $accountId)
                    DatePicker(T("日期"), selection: $date, displayedComponents: .date)
                    TextField(T("例如：三月請款入帳"), text: $note)
                }
                if let formError { Text(formError).foregroundColor(.red) }
                Button(value == remaining ? T("確認完成") : T("確認入帳")) { confirm(value, cash: cash) }
            }
            .navigationTitle(T("入帳"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(T("取消")) { dismiss() } } }
        }
        .navigationViewStyle(.stack)
    }

    private func confirm(_ value: MinorAmount?, cash: MinorAmount) {
        guard let value else { formError = T("金額格式錯誤"); return }
        guard cash == 0 || !accountId.isEmpty else { formError = T("請選擇帳戶"); return }
        let ok = store.run {
            try $0.payClaim(id: sheet.id, accountId: accountId, day: DayKeys.key(for: date), amountMinor: value,
                            advanceIds: Array(advanceIds), note: note)
        }
        if let message = store.formResult(ok) { formError = message } else { dismiss() }
    }
}

/// 修改或刪除一筆入帳紀錄。
struct ClaimPaymentEditor: View {
    let claimId: String
    let payment: ClaimPayment

    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var accountId: String
    @State private var date: Date
    @State private var amount: String
    @State private var note: String
    @State private var deleting = false
    @State private var formError: String?

    init(claimId: String, payment: ClaimPayment, note: String) {
        self.claimId = claimId
        self.payment = payment
        _accountId = State(initialValue: payment.accountId)
        _date = State(initialValue: DayKeys.date(dayKey: payment.dayKey, time: nil) ?? Date())
        _amount = State(initialValue: editableAmount(payment.amountMinor))
        _note = State(initialValue: note)
    }

    var body: some View {
        NavigationView {
            Form {
                Section(T("入帳金額")) { TextField(T("金額"), text: $amount).keyboardType(.decimalPad) }
                Section {
                    AccountPicker(title: T("入帳帳戶"), selection: $accountId)
                    DatePicker(T("日期"), selection: $date, displayedComponents: .date)
                    TextField(T("入帳備註"), text: $note)
                }
                if let formError { Text(formError).foregroundColor(.red) }
                Button(T("刪除這筆入帳"), role: .destructive) { deleting = true }
            }
            .navigationTitle(T("修改入帳"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(T("儲存"), action: save) }
            }
            .confirmationDialog(T("刪除這筆入帳？現金、代收沖銷與借款還款會一併回沖。"), isPresented: $deleting,
                                titleVisibility: .visible) {
                Button(T("刪除"), role: .destructive) {
                    finish(store.run { try $0.deleteClaimPayment(claimId: claimId, paymentId: payment.id) })
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func save() {
        guard let value = positiveMinor(amount) else { formError = T("金額格式錯誤"); return }
        finish(store.run {
            try $0.updateClaimPayment(claimId: claimId, paymentId: payment.id, accountId: accountId,
                                      day: DayKeys.key(for: date), amountMinor: value, note: note)
        })
    }

    private func finish(_ ok: Bool) {
        if let message = store.formResult(ok) { formError = message } else { dismiss() }
    }
}
