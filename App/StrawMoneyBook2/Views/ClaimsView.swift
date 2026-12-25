import SwiftUI
import StrawCore

/// 報銷與請款單，依 SMB：勾選可報銷支出組成請款單，收款後記入帳戶。
struct ClaimsView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<String> = []
    @State private var title = ""
    @State private var lines: [ClaimLine] = []
    @State private var lineTitle = ""
    @State private var lineAmount = ""
    @State private var addingAdvance = false
    @State private var paying: ClaimSheet?
    @State private var deleting: ClaimSheet?
    @State private var editing: ClaimSheet?
    @State private var report: DataView.SharedFile?

    var body: some View {
        let open = store.book.unclaimedExpenses(ledgerId: store.activeLedgerId)
        NavigationView {
            List {
                Section(T("待請款支出")) {
                    if open.isEmpty {
                        Text(T("記帳時在附加資訊開啟「可報銷」，就會出現在這裡")).font(.footnote).foregroundColor(.secondary)
                    }
                    ForEach(open) { tx in expenseRow(tx) }
                }
                Section(T("手動明細")) {
                    ForEach(lines) { line in
                        HStack {
                            Text(line.title)
                            Spacer()
                            Text(MoneyFormat.text(line.amountMinor))
                        }
                    }
                    .onDelete { lines.remove(atOffsets: $0) }
                    HStack {
                        TextField(T("項目"), text: $lineTitle)
                        TextField(T("金額"), text: $lineAmount).keyboardType(.decimalPad).frame(width: 90)
                        Button(T("加入")) {
                            guard let value = positiveMinor(lineAmount) else { return }
                            lines.append(ClaimLine(title: lineTitle, amountMinor: value))
                            lineTitle = ""
                            lineAmount = ""
                        }
                        .buttonStyle(.borderless)
                        .disabled(lineTitle.isEmpty || positiveMinor(lineAmount) == nil)
                    }
                    if !picked.isEmpty || !lines.isEmpty {
                        TextField(T("請款單名稱"), text: $title)
                        Button(T("建立請款單（\(picked.count + lines.count) 筆）")) {
                            if store.createClaim(title: title, transactionIds: Array(picked), lines: lines) {
                                picked = []
                                lines = []
                                title = ""
                            }
                        }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                Section(T("代收款（收款時可沖銷）")) {
                    ForEach((store.book.advances ?? []).filter { $0.ledgerId == store.activeLedgerId }) { advance in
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
                Section(T("請款單")) {
                    if store.claims.isEmpty { Text(T("還沒有請款單")).foregroundColor(.secondary) }
                    ForEach(store.claims) { sheet in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(sheet.title)
                                Spacer()
                                Text(MoneyFormat.text(store.book.claimTotal(sheet)))
                            }
                            Text(statusText(sheet)).font(.caption).foregroundColor(.secondary)
                            HStack {
                                if sheet.paidDay == nil && sheet.status != "rejected" { Button(T("收款")) { paying = sheet } }
                                if store.book.claimPaid(sheet) == 0 {
                                    ForEach(nextSteps(sheet.status ?? "draft"), id: \.0) { step in
                                        Button(step.1) { store.run { try $0.setClaimStatus(id: sheet.id, to: step.0) } }
                                    }
                                }
                                if ["draft", "rejected"].contains(sheet.status ?? "draft") && store.book.claimPaid(sheet) == 0 {
                                    Button(T("編輯")) { editing = sheet }
                                }
                                Button("PDF") { export(sheet) }
                                Spacer()
                                Button(T("刪除"), role: .destructive) { deleting = sheet }
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
            .navigationTitle(T("報銷與請款單"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(T("關閉")) { dismiss() } } }
            .sheet(item: $paying) { PayClaimForm(sheet: $0) }
            .sheet(item: $editing) { ClaimEditForm(sheet: $0) }
            .sheet(item: $report) { ShareSheet(url: $0.url) }
            .confirmationDialog(T("刪除請款單？支出會回到待請款，收款紀錄一併刪除。"),
                                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button(T("刪除"), role: .destructive) { if let id = deleting?.id { store.deleteClaim(id: id) } }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func export(_ sheet: ClaimSheet) {
        let ids = Set(sheet.transactionIds)
        let expenses = store.book.transactions.filter { ids.contains($0.id) }.sorted { $0.dayKey < $1.dayKey }
        let lines = expenses.map { ("\($0.dayKey) \(store.title(of: $0)) \($0.note)", MoneyFormat.text(abs($0.baseMinor))) }
            + (sheet.lines ?? []).map { ($0.title, MoneyFormat.text($0.amountMinor)) }
            + [(T("合計"), MoneyFormat.text(store.book.claimTotal(sheet)))]
        report = ReportPDF.write(title: sheet.title, lines: lines).map { DataView.SharedFile(url: $0) }
    }

    private func statusText(_ sheet: ClaimSheet) -> String {
        if let day = sheet.paidDay { return T("已收款 \(day)") }
        let paid = store.book.claimPaid(sheet)
        if paid > 0 { return T("部分收款 · 剩餘 \(MoneyFormat.text(store.book.claimRemaining(sheet)))") }
        let names = ["draft": T("草稿"), "submitted": T("已送出"), "in_review": T("審核中"), "approved": T("已核准"), "rejected": T("已退回")]
        return T("\(names[sheet.status ?? "draft"] ?? T("草稿")) · \(sheet.transactionIds.count + (sheet.lines?.count ?? 0)) 筆")
    }

    private func nextSteps(_ status: String) -> [(String, String)] {
        switch status {
        case "submitted": return [("in_review", T("開始審核")), ("draft", T("撤回"))]
        case "in_review": return [("approved", T("核准")), ("rejected", T("退回"))]
        case "approved": return [("rejected", T("退回"))]
        case "rejected": return [("draft", T("改回草稿"))]
        default: return [("submitted", T("送出"))]
        }
    }

    private func expenseRow(_ tx: StrawCore.Transaction) -> some View {
        let on = picked.contains(tx.id)
        let label: String = tx.dayKey + " " + store.title(of: tx)
        return Button {
            if on { picked.remove(tx.id) } else { picked.insert(tx.id) }
        } label: {
            HStack {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                CategoryIcon(icon: store.icon(ofCategory: tx.categoryId)).frame(width: 24)
                Text(label).foregroundColor(.primary)
                Spacer()
                Text(MoneyFormat.text(tx.amountMinor)).foregroundColor(.primary)
            }
        }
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
        return SheetForm(title: T("收款"), save: {
            guard !accountId.isEmpty else { return T("請選擇帳戶") }
            guard let value = amount.isEmpty ? store.book.claimRemaining(sheet) : positiveMinor(amount) else { return T("金額格式錯誤") }
            return store.formResult(store.run {
                try $0.payClaim(id: sheet.id, accountId: accountId, day: DayKeys.key(for: date), amountMinor: value,
                                advanceIds: useAdvances ? available.map(\.id) : [])
            })
        }) {
            Text(T("\(sheet.title)　剩餘 \(MoneyFormat.text(store.book.claimRemaining(sheet)))"))
            TextField(T("入帳金額（空白＝全部）"), text: $amount).keyboardType(.decimalPad)
            AccountPicker(title: T("收款帳戶"), selection: $accountId)
            if !available.isEmpty {
                Toggle(T("用代收款沖銷（可用 \(MoneyFormat.text(available.reduce(0) { $0 + $1.availableMinor }))）"), isOn: $useAdvances)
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

struct ClaimEditForm: View {
    let sheet: ClaimSheet

    @EnvironmentObject private var store: BookStore
    @State private var title = ""
    @State private var picked: Set<String> = []
    @State private var lines: [ClaimLine] = []
    @State private var lineTitle = ""
    @State private var lineAmount = ""
    @State private var loaded = false

    var body: some View {
        let mine = Set(sheet.transactionIds)
        let choices = store.book.transactions.filter { mine.contains($0.id) }
            + store.book.unclaimedExpenses(ledgerId: sheet.ledgerId)
        SheetForm(title: T("編輯請款單"), save: {
            store.formResult(store.run {
                try $0.updateClaim(id: sheet.id, title: title, transactionIds: Array(picked), lines: lines)
            })
        }) {
            TextField(T("名稱"), text: $title)
                .onAppear {
                    guard !loaded else { return }
                    loaded = true
                    title = sheet.title
                    picked = mine
                    lines = sheet.lines ?? []
                }
            ForEach(choices) { tx in
                Button {
                    if picked.contains(tx.id) { picked.remove(tx.id) } else { picked.insert(tx.id) }
                } label: {
                    HStack {
                        Image(systemName: picked.contains(tx.id) ? "checkmark.circle.fill" : "circle")
                        Text("\(tx.dayKey) \(store.title(of: tx))").foregroundColor(.primary)
                        Spacer()
                        Text(MoneyFormat.text(tx.amountMinor)).foregroundColor(.primary)
                    }
                }
            }
            ForEach(lines) { line in
                HStack {
                    Text(line.title)
                    Spacer()
                    Text(MoneyFormat.text(line.amountMinor))
                    Button { lines.removeAll { $0.id == line.id } } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(T("移除明細"))
                }
            }
            HStack {
                TextField(T("項目"), text: $lineTitle)
                TextField(T("金額"), text: $lineAmount).keyboardType(.decimalPad).frame(width: 90)
                Button(T("加入")) {
                    guard let value = positiveMinor(lineAmount) else { return }
                    lines.append(ClaimLine(title: lineTitle, amountMinor: value))
                    lineTitle = ""
                    lineAmount = ""
                }
                .buttonStyle(.borderless)
                .disabled(lineTitle.isEmpty || positiveMinor(lineAmount) == nil)
            }
        }
    }
}
