import SwiftUI
import StrawCore

/// 報銷（SMB `ReimbursementListPage.vue`）：可報銷支出直接入帳，或加入請款單。
struct ReimbursementView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var done = false
    @State private var picked: Set<String> = []
    @State private var acting: StrawCore.Transaction?
    @State private var settling: SettleTarget?
    @State private var adjusting: StrawCore.Transaction?
    @State private var claiming: ClaimDraft?
    @State private var addingAdvance = false

    struct SettleTarget: Identifiable {
        let ids: [String]
        var id: String { ids.joined(separator: ",") }
    }

    struct ClaimDraft: Identifiable {
        let ids: [String]
        var id: String { ids.joined(separator: ",") }
    }

    var body: some View {
        let ledgerId = store.activeLedgerId
        let items = done ? store.book.reimbursedExpenses(ledgerId: ledgerId)
                         : store.book.pendingReimbursements(ledgerId: ledgerId)
        let total = items.reduce(MinorAmount(0)) { $0 + store.book.claimableMinor($1) }
        let advances = (store.book.advances ?? []).filter { $0.ledgerId == ledgerId }
        NavigationView {
            List {
                Picker(T("狀態"), selection: $done) {
                    Text(T("待報銷")).tag(false)
                    Text(T("已報銷")).tag(true)
                }
                .pickerStyle(.segmented)
                .onChange(of: done) { _ in picked = [] }
                Section(T("合計 \(MoneyFormat.text(total))")) {
                    if items.isEmpty {
                        Text(done ? T("沒有已報銷的支出") : T("記帳時在附加資訊開啟「可報銷」，就會出現在這裡"))
                            .font(.footnote).foregroundColor(.secondary)
                    }
                    ForEach(items) { tx in row(tx) }
                }
                if !done && !items.isEmpty {
                    Section {
                        Button(picked.count == items.count ? T("取消全選") : T("全選")) {
                            picked = picked.count == items.count ? [] : Set(items.map(\.id))
                        }
                        Button(T("批次報銷（\(picked.count)）")) { settling = SettleTarget(ids: Array(picked)) }
                            .disabled(picked.isEmpty)
                        Button(T("加入請款單（\(picked.count)）")) { claiming = ClaimDraft(ids: Array(picked)) }
                            .disabled(picked.isEmpty)
                    }
                }
                Section(T("代收款（收款時可沖銷）")) {
                    ForEach(advances) { advance in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(advance.note.isEmpty ? T("代收") : advance.note)
                                Text("\(advance.dayKey) · \(store.name(ofAccount: advance.accountId))")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            Text(T("剩 \(MoneyFormat.text(advance.availableMinor))"))
                        }
                        .swipeActions {
                            Button(T("刪除"), role: .destructive) { store.run { try $0.deleteAdvance(id: advance.id) } }
                        }
                    }
                    Button(T("新增代收款")) { addingAdvance = true }
                        .sheet(isPresented: $addingAdvance) { AdvanceForm() }
                }
            }
            .navigationTitle(T("報銷"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(T("關閉")) { dismiss() } } }
            .sheet(item: $settling) { SettleForm(ids: $0.ids) }
            .sheet(item: $adjusting) { TargetForm(tx: $0, amount: store.book.claimableMinor($0)) }
            .sheet(item: $claiming) { ClaimForm(sheet: nil, preselected: $0.ids) }
            .confirmationDialog(acting.map { store.title(of: $0) } ?? "",
                                isPresented: Binding(get: { acting != nil }, set: { if !$0 { acting = nil } }),
                                titleVisibility: .visible) {
                if let tx = acting {
                    if !done {
                        Button(T("標記已報銷")) { settling = SettleTarget(ids: [tx.id]) }
                        Button(T("設定報銷金額")) { adjusting = tx }
                    } else if store.book.reimbursement(tx.id)?.settled == true {
                        Button(T("取消報銷"), role: .destructive) {
                            store.run { $0.cancelSettlement(transactionId: tx.id) }
                        }
                    }
                }
            } message: {
                if done, let tx = acting, store.book.reimbursement(tx.id)?.settled != true {
                    Text(T("這筆是由請款單收款，請到請款單取消。"))
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func row(_ tx: StrawCore.Transaction) -> some View {
        let claimable = store.book.claimableMinor(tx)
        let original = abs(tx.baseMinor)
        let record = store.book.reimbursement(tx.id)
        return HStack {
            if !done {
                Button {
                    if picked.contains(tx.id) { picked.remove(tx.id) } else { picked.insert(tx.id) }
                } label: {
                    Image(systemName: picked.contains(tx.id) ? "checkmark.circle.fill" : "circle")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(T("選取"))
            }
            Button { acting = tx } label: {
                HStack {
                    CategoryIcon(icon: store.icon(ofCategory: tx.categoryId)).frame(width: 24)
                    VStack(alignment: .leading) {
                        Text(store.title(of: tx)).foregroundColor(.primary)
                        Text(tx.note.isEmpty ? tx.dayKey : "\(tx.dayKey) · \(tx.note)")
                            .font(.caption).foregroundColor(.secondary).lineLimit(1)
                        if claimable != original {
                            Text(T("原支出 \(MoneyFormat.text(original))")).font(.caption).foregroundColor(.secondary)
                        }
                        if let used = record?.advances?.values.reduce(0, +), used > 0 {
                            Text(T("代收沖銷 \(MoneyFormat.text(used))")).font(.caption).foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                    Text(MoneyFormat.text(claimable)).foregroundColor(.primary).monospacedDigit()
                }
            }
            .buttonStyle(.borderless)
        }
    }
}

/// Marks expenses reimbursed. One expense may take a partial amount; several use each pending amount.
struct SettleForm: View {
    let ids: [String]

    @EnvironmentObject private var store: BookStore
    @State private var accountId = ""
    @State private var date = Date()
    @State private var amount = ""
    @State private var advanceIds: Set<String> = []

    var body: some View {
        let chosen = store.book.transactions.filter { ids.contains($0.id) }
        let total = chosen.reduce(MinorAmount(0)) { $0 + store.book.claimableMinor($1) }
        let available = (store.book.advances ?? [])
            .filter { $0.ledgerId == store.activeLedgerId && $0.availableMinor > 0 }
        SheetForm(title: T("標記已報銷"), save: { save(chosen) }) {
            Text(T("\(chosen.count) 筆，待報銷 \(MoneyFormat.text(total))"))
            if ids.count == 1 {
                TextField(T("金額（空白＝全部）"), text: $amount).keyboardType(.decimalPad)
            }
            AccountPicker(title: T("收款帳戶"), selection: $accountId)
            DatePicker(T("日期"), selection: $date, displayedComponents: .date)
            if !available.isEmpty {
                Section(T("用代收款沖銷")) {
                    ForEach(available) { advance in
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
                }
            }
        }
    }

    private func save(_ chosen: [StrawCore.Transaction]) -> String? {
        var partial: MinorAmount?
        if ids.count == 1 && !amount.isEmpty {
            guard let value = positiveMinor(amount) else { return T("金額格式錯誤") }
            partial = value
        }
        let day = DayKeys.key(for: date)
        return store.formResult(store.run { book in
            // All or nothing: `run` only keeps the copy when every settlement succeeds.
            for tx in chosen {
                try book.settleExpense(transactionId: tx.id, amountMinor: partial ?? book.claimableMinor(tx),
                                       accountId: accountId, day: day, advanceIds: Array(advanceIds))
            }
        })
    }
}

/// 報銷金額（SMB `reimburse_target_minor`）。
struct TargetForm: View {
    let tx: StrawCore.Transaction

    @EnvironmentObject private var store: BookStore
    @State private var text: String

    init(tx: StrawCore.Transaction, amount: MinorAmount) {
        self.tx = tx
        _text = State(initialValue: editableAmount(amount))
    }

    var body: some View {
        SheetForm(title: T("設定報銷金額"), save: {
            var target: MinorAmount?
            if !text.isEmpty {
                guard let value = Double(text), value >= 0, let minor = try? MoneyScale.minor(fromMajor: value)
                else { return T("金額格式錯誤") }
                target = minor
            }
            return store.formResult(store.run {
                try $0.setReimbursementTarget(transactionId: tx.id, targetMinor: target)
            })
        }) {
            Text(T("原支出 \(MoneyFormat.text(abs(tx.baseMinor)))"))
            TextField(T("報銷金額（空白＝原支出）"), text: $text).keyboardType(.decimalPad)
        }
    }
}

/// 請款單（SMB `ClaimSheetListPage.vue`）。
struct ClaimsView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var completed = false
    @State private var adding = false

    var body: some View {
        let sheets = store.claims.filter { ($0.paidDay != nil) == completed }
        NavigationView {
            List {
                Picker(T("狀態"), selection: $completed) {
                    Text(T("進行中")).tag(false)
                    Text(T("已完成")).tag(true)
                }
                .pickerStyle(.segmented)
                if sheets.isEmpty { Text(T("還沒有請款單")).foregroundColor(.secondary) }
                ForEach(sheets) { sheet in
                    NavigationLink { ClaimDetailView(claimId: sheet.id) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(sheet.title)
                                Spacer()
                                Text(MoneyFormat.text(store.book.claimTotal(sheet))).monospacedDigit()
                            }
                            Text(claimStatusText(sheet, store.book)).font(.caption).foregroundColor(.secondary)
                        }
                    }
                }
            }
            .navigationTitle(T("請款單"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("關閉")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel(T("新增請款單"))
                }
            }
            .sheet(isPresented: $adding) { ClaimForm(sheet: nil, preselected: []) }
        }
        .navigationViewStyle(.stack)
    }
}

private func claimStatusText(_ sheet: ClaimSheet, _ book: LedgerBook) -> String {
    if let day = sheet.paidDay { return T("已收款 \(day)") }
    if book.claimPaid(sheet) > 0 { return T("部分收款 · 剩餘 \(MoneyFormat.text(book.claimRemaining(sheet)))") }
    switch sheet.status ?? "draft" {
    case "submitted": return T("已送出")
    case "in_review": return T("審核中")
    case "approved": return T("已核准")
    case "rejected": return T("已退回")
    default: return T("草稿")
    }
}

struct ClaimDetailView: View {
    let claimId: String

    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var paying: ClaimSheet?
    @State private var editing: ClaimSheet?
    @State private var deleting = false
    @State private var report: DataView.SharedFile?

    var body: some View {
        if let sheet = store.claims.first(where: { $0.id == claimId }) {
            content(sheet)
        } else {
            Color.clear
        }
    }

    private func expenses(_ sheet: ClaimSheet) -> [StrawCore.Transaction] {
        sheet.transactionIds.compactMap { id in store.book.transactions.first { $0.id == id } }
    }

    private func content(_ sheet: ClaimSheet) -> some View {
        let paid = store.book.claimPaid(sheet)
        let status = sheet.status ?? "draft"
        return List {
            Section {
                line(T("請款金額"), store.book.claimTotal(sheet))
                line(T("已收款金額"), paid)
                line(T("剩餘"), store.book.claimRemaining(sheet))
                Text(claimStatusText(sheet, store.book)).foregroundColor(.secondary)
            }
            Section(T("明細")) {
                ForEach(expenses(sheet)) { tx in
                    line("\(tx.dayKey) \(store.title(of: tx))", store.book.claimableMinor(tx))
                }
                ForEach(sheet.lines ?? []) { item in
                    line(item.loanId != nil ? T("借出 · \(item.title)")
                         : item.isAdvance == true ? T("代收 · \(item.title)") : item.title, item.amountMinor)
                }
            }
            if let payments = sheet.payments, !payments.isEmpty {
                Section(T("收款紀錄")) {
                    ForEach(payments) { payment in
                        line("\(payment.dayKey) · \(store.name(ofAccount: payment.accountId))", payment.amountMinor)
                    }
                }
            }
            Section {
                if sheet.paidDay == nil && status != "rejected" {
                    Button(T("收款")) { paying = sheet }
                    Button(T("編輯")) { editing = sheet }
                }
                if paid == 0 {
                    ForEach(nextSteps(status), id: \.0) { step in
                        Button(step.1) { store.run { try $0.setClaimStatus(id: sheet.id, to: step.0) } }
                    }
                } else {
                    Button(T("撤銷收款並改回草稿")) { store.run { try $0.setClaimStatus(id: sheet.id, to: "draft") } }
                }
                Button("PDF") { export(sheet) }
                Button(T("刪除"), role: .destructive) { deleting = true }
            }
        }
        .navigationTitle(sheet.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $paying) { PayClaimForm(sheet: $0) }
        .sheet(item: $editing) { ClaimForm(sheet: $0, preselected: []) }
        .sheet(item: $report) { ShareSheet(url: $0.url) }
        .confirmationDialog(T("刪除請款單？支出會回到待請款，收款紀錄一併刪除。"), isPresented: $deleting,
                            titleVisibility: .visible) {
            Button(T("刪除"), role: .destructive) {
                if store.run({ try $0.deleteClaim(id: claimId) }) { dismiss() }
            }
        }
    }

    private func line(_ title: String, _ amount: MinorAmount) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(MoneyFormat.text(amount)).monospacedDigit()
        }
    }

    private func nextSteps(_ status: String) -> [(String, String)] {
        switch status {
        case "submitted": return [("in_review", T("開始審核")), ("approved", T("核准")), ("rejected", T("退回"))]
        case "in_review": return [("approved", T("核准")), ("rejected", T("退回"))]
        case "approved": return [("rejected", T("退回"))]
        case "rejected": return [("draft", T("改回草稿"))]
        default: return [("submitted", T("送出"))]
        }
    }

    private func export(_ sheet: ClaimSheet) {
        let lines = expenses(sheet).map {
            ("\($0.dayKey) \(store.title(of: $0)) \($0.note)", MoneyFormat.text(store.book.claimableMinor($0)))
        }
            + (sheet.lines ?? []).map { ($0.title, MoneyFormat.text($0.amountMinor)) }
            + [(T("合計"), MoneyFormat.text(store.book.claimTotal(sheet)))]
        report = ReportPDF.write(title: sheet.title, lines: lines).map { DataView.SharedFile(url: $0) }
    }
}

/// Creates or edits a claim sheet from pending expenses, lent loans and manual lines.
struct ClaimForm: View {
    let sheet: ClaimSheet?

    @EnvironmentObject private var store: BookStore
    @State private var title: String
    @State private var picked: Set<String>
    @State private var lines: [ClaimLine]
    @State private var lineTitle = ""
    @State private var lineAmount = ""
    @State private var lineIsAdvance = false

    init(sheet: ClaimSheet?, preselected: [String]) {
        self.sheet = sheet
        _title = State(initialValue: sheet?.title ?? "")
        _picked = State(initialValue: Set(sheet?.transactionIds ?? preselected))
        _lines = State(initialValue: sheet?.lines ?? [])
    }

    var body: some View {
        let ledgerId = sheet?.ledgerId ?? store.activeLedgerId
        let mine = Set(sheet?.transactionIds ?? [])
        let choices = store.book.transactions.filter { mine.contains($0.id) }
            + store.book.unclaimedExpenses(ledgerId: ledgerId)
        let loans = (store.book.loans ?? []).filter { $0.ledgerId == ledgerId && $0.isLend && $0.remainingMinor > 0 }
        SheetForm(title: sheet == nil ? T("新增請款單") : T("編輯請款單"), save: save) {
            TextField(T("請款單名稱"), text: $title)
            Section(T("待請款支出")) {
                if choices.isEmpty { Text(T("沒有待請款支出")).foregroundColor(.secondary) }
                ForEach(choices) { tx in
                    check(picked.contains(tx.id), "\(tx.dayKey) \(store.title(of: tx))", store.book.claimableMinor(tx)) {
                        if picked.contains(tx.id) { picked.remove(tx.id) } else { picked.insert(tx.id) }
                    }
                }
            }
            if !loans.isEmpty {
                Section(T("借出款項")) {
                    ForEach(loans) { loan in
                        let included = lines.contains { $0.loanId == loan.id }
                        check(included, "\(loan.dayKey) \(loan.counterparty)", loan.remainingMinor) {
                            if included { lines.removeAll { $0.loanId == loan.id } }
                            else {
                                lines.append(ClaimLine(title: loan.counterparty, amountMinor: loan.remainingMinor,
                                                       loanId: loan.id))
                            }
                        }
                    }
                }
            }
            Section(T("手動明細")) {
                ForEach(lines.filter { $0.loanId == nil }) { item in
                    HStack {
                        Text(item.isAdvance == true ? T("代收 · \(item.title)") : item.title)
                        Spacer()
                        Text(MoneyFormat.text(item.amountMinor))
                        Button { lines.removeAll { $0.id == item.id } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(T("移除明細"))
                    }
                }
                HStack {
                    TextField(T("項目"), text: $lineTitle)
                    TextField(T("金額"), text: $lineAmount).keyboardType(.decimalPad).frame(width: 90)
                    Button(T("加入")) {
                        guard let value = positiveMinor(lineAmount) else { return }
                        lines.append(ClaimLine(title: lineTitle, amountMinor: value,
                                               isAdvance: lineIsAdvance ? true : nil))
                        lineTitle = ""
                        lineAmount = ""
                    }
                    .buttonStyle(.borderless)
                    .disabled(lineTitle.isEmpty || positiveMinor(lineAmount) == nil)
                }
                Toggle(T("這筆是代收款"), isOn: $lineIsAdvance)
            }
        }
    }

    private func check(_ on: Bool, _ title: String, _ amount: MinorAmount, _ toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            HStack {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                Text(title).foregroundColor(.primary)
                Spacer()
                Text(MoneyFormat.text(amount)).foregroundColor(.primary)
            }
        }
    }

    private func save() -> String? {
        let ids = store.book.transactions.map(\.id).filter(picked.contains)
        if let sheet {
            return store.formResult(store.run {
                try $0.updateClaim(id: sheet.id, title: title, transactionIds: ids, lines: lines)
            })
        }
        let ledgerId = store.activeLedgerId
        let day = store.today.description
        return store.formResult(store.run {
            try $0.createClaim(ledgerId: ledgerId, title: title, transactionIds: ids, lines: lines, day: day)
        })
    }
}

struct PayClaimForm: View {
    let sheet: ClaimSheet

    @EnvironmentObject private var store: BookStore
    @State private var accountId = ""
    @State private var date = Date()
    @State private var amount = ""
    @State private var useAdvances = false

    var body: some View {
        let available = (store.book.advances ?? []).filter { $0.ledgerId == sheet.ledgerId && $0.availableMinor > 0 }
        SheetForm(title: T("收款"), save: {
            guard !accountId.isEmpty else { return T("請選擇帳戶") }
            guard let value = amount.isEmpty ? store.book.claimRemaining(sheet) : positiveMinor(amount)
            else { return T("金額格式錯誤") }
            return store.formResult(store.run {
                try $0.payClaim(id: sheet.id, accountId: accountId, day: DayKeys.key(for: date), amountMinor: value,
                                advanceIds: useAdvances ? available.map(\.id) : [])
            })
        }) {
            Text(T("\(sheet.title)　剩餘 \(MoneyFormat.text(store.book.claimRemaining(sheet)))"))
            TextField(T("入帳金額（空白＝全部）"), text: $amount).keyboardType(.decimalPad)
            AccountPicker(title: T("收款帳戶"), selection: $accountId)
            if !available.isEmpty {
                Toggle(T("用代收款沖銷（可用 \(MoneyFormat.text(available.reduce(0) { $0 + $1.availableMinor }))）"),
                       isOn: $useAdvances)
            }
            DatePicker(T("日期"), selection: $date, displayedComponents: .date)
        }
    }
}

struct AdvanceForm: View {
    @EnvironmentObject private var store: BookStore
    @State private var accountId = ""
    @State private var date = Date()
    @State private var amount = ""
    @State private var note = ""

    var body: some View {
        SheetForm(title: T("新增代收款"), save: {
            guard !accountId.isEmpty else { return T("請選擇帳戶") }
            guard let value = positiveMinor(amount) else { return T("金額格式錯誤") }
            let ledgerId = store.activeLedgerId
            return store.formResult(store.run {
                try $0.addAdvance(ledgerId: ledgerId, accountId: accountId, amountMinor: value,
                                  day: DayKeys.key(for: date), note: note)
            })
        }) {
            TextField(T("金額"), text: $amount).keyboardType(.decimalPad)
            AccountPicker(title: T("入帳帳戶"), selection: $accountId)
            DatePicker(T("日期"), selection: $date, displayedComponents: .date)
            TextField(T("備註"), text: $note)
        }
    }
}
