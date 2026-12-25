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
    @State private var copyTo: Set<String> = []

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
            let others = store.book.ledgers.filter { $0.id != store.activeLedgerId }
            if !others.isEmpty {
                Section(T("同步記一筆支出到其他帳本")) {
                    ForEach(others) { ledger in
                        Toggle(ledger.name, isOn: Binding(
                            get: { copyTo.contains(ledger.id) },
                            set: { on in if on { copyTo.insert(ledger.id) } else { copyTo.remove(ledger.id) } }))
                    }
                }
            }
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
                for target in copyTo {
                    try book.copyExpense(transactionId: tx.id, toLedger: target,
                                         amountMinor: partial ?? book.claimableMinor(tx), day: day)
                }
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

struct AdvanceForm: View {
    @EnvironmentObject private var store: BookStore
    @State private var accountId = ""
    @State private var date = Date()
    @State private var amount = ""
    @State private var note = ""
    @State private var returnAmount = ""

    var body: some View {
        SheetForm(title: T("新增代收款"), save: {
            guard !accountId.isEmpty else { return T("請選擇帳戶") }
            guard let value = positiveMinor(amount) else { return T("金額格式錯誤") }
            let back = returnAmount.isEmpty ? nil : positiveMinor(returnAmount)
            guard returnAmount.isEmpty || back.map({ $0 <= value }) == true else { return T("金額格式錯誤") }
            let ledgerId = store.activeLedgerId
            return store.formResult(store.run {
                try $0.addAdvance(ledgerId: ledgerId, accountId: accountId, amountMinor: value,
                                  day: DayKeys.key(for: date), note: note, returnMinor: back)
            })
        }) {
            TextField(T("金額"), text: $amount).keyboardType(.decimalPad)
            TextField(T("退回金額（選填，不可沖銷）"), text: $returnAmount).keyboardType(.decimalPad)
            AccountPicker(title: T("入帳帳戶"), selection: $accountId)
            DatePicker(T("日期"), selection: $date, displayedComponents: .date)
            TextField(T("備註"), text: $note)
        }
    }
}
