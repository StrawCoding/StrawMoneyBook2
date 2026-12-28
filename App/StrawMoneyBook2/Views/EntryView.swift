import SwiftUI
import StrawCore

/// 快速新增／編輯交易，依 SMB `QuickAddPage.vue`：類型鈕、金額計算鍵盤、時間、附加資訊、帳戶與分類、再記／建立交易。
struct EntryView: View {
    var editing: StrawCore.Transaction? = nil

    @EnvironmentObject private var store: BookStore
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var kind: TransactionKind = .expense
    @State private var expression = ""
    @State private var accountId = ""
    @State private var peerAccountId = ""
    @State private var categoryId = ""
    @State private var date = Date()
    @State private var extras = TransactionExtras()
    @State private var showingExtra = false
    @State private var showingAI = false
    @State private var refunding: StrawCore.Transaction?
    @State private var addonRows: [AddonRow] = []
    @State private var confirmingDelete = false
    @State private var formError: String?
    @State private var loaded = false

    private var value: Double? { AmountExpression.evaluate(AmountExpression.normalizeSource(expression)) }

    private let keys = [["7", "8", "9", "÷"], ["4", "5", "6", "×"], ["1", "2", "3", "-"], ["C", "0", ".", "+"]]

    private var locked: Bool {
        guard let editing, !editing.id.hasPrefix("refund-") else { return false }
        return store.book.isManaged(editing.id)
    }

    var body: some View {
        NavigationView {
            ZStack {
                theme.bg.ignoresSafeArea()
                VStack(spacing: 10) {
                    ScrollView {
                        VStack(spacing: 10) {
                            typeButtons
                            amountCard
                            detailsCard
                            if let formError {
                                Text(formError).font(.footnote).foregroundColor(theme.danger)
                            }
                            if let editing, editing.id.hasPrefix("refund-") {
                                Button(T("刪除退款"), role: .destructive) { confirmingDelete = true }
                            } else if let editing, store.book.isManaged(editing.id) {
                                Text(T("這筆由借貸、請款單或證券管理，請到該功能內修改"))
                                    .font(.footnote).foregroundColor(theme.muted)
                            } else if editing != nil {
                                if (editing?.kind == .expense || editing?.kind == .income)
                                    && editing.map({ store.book.refund(of: $0.id) == nil }) == true {
                                    Button(T("退款")) { refunding = editing }
                                }
                                Button(T("刪除"), role: .destructive) { confirmingDelete = true }
                            }
                        }
                    }
                    if !locked {
                        keypad
                        actions
                    }
                }
                .padding(12)
            }
            .navigationTitle(editing == nil ? T("快速新增") : T("編輯交易"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(T("取消")) { dismiss() } } }
            .sheet(isPresented: $showingExtra) { extraSheet }
            .sheet(item: $refunding) { RefundForm(source: $0) }
            .confirmationDialog(T("刪除這筆交易？"), isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button(T("刪除"), role: .destructive) {
                    if let id = editing?.id, store.deleteTransaction(id: id) { dismiss() }
                }
            }
            .onAppear(perform: load)
            .onChange(of: extras.note) { note in
                // Auto-fill only for new entries that have no category yet.
                guard editing == nil, categoryId.isEmpty,
                      let rule = store.book.matchingRule(note, ledgerId: store.activeLedgerId) else { return }
                apply(rule)
            }
            .onChange(of: categoryId) { id in
                // New entries take the category's defaults; edits keep what was saved.
                guard editing == nil, let profile = store.book.categories.first(where: { $0.id == id })?.profile else { return }
                let rule = store.book.matchingRule(extras.note, ledgerId: store.activeLedgerId)
                let on = profile.defaultReimbursable || (rule?.categoryId == id && rule?.reimbursable == true)
                extras.isReimbursable = on
                // A reimbursable expense is money to get back, so it starts outside budget and statistics.
                extras.includeInBudget = profile.defaultInBudget && !on
                extras.includeInAnalysis = profile.defaultInAnalysis && !on
            }
        }
        .navigationViewStyle(.stack)
    }

    /// Fills the fields a rule sets, without overwriting anything already entered.
    private func apply(_ rule: AutoRule) {
        if let type = rule.type, type != kind { return }
        let active = Set(store.activeAccounts.map(\.id))
        if let account = rule.accountId, active.contains(account) { accountId = account }
        if let peer = rule.peerAccountId, active.contains(peer), kind == .transfer { peerAccountId = peer }
        if expression.isEmpty, let amount = rule.amountMinor { expression = plain(Double(amount) / 100) }
        if addonRows.isEmpty, kind != .transfer {
            addonRows = (rule.addons ?? []).map {
                AddonRow(name: $0.name, isMinus: $0.isMinus, amount: editableAmount($0.amountMinor))
            }
        }
        if kind != .transfer,
           store.categories(kind: kind == .income ? .income : .expense).contains(where: { $0.id == rule.categoryId }) {
            categoryId = rule.categoryId
        }
    }

    /// Turning 報銷 on switches both records off; turning it off goes back to the category's defaults.
    /// Either can still be changed by hand afterwards.
    private var reimbursable: Binding<Bool> {
        Binding(get: { extras.isReimbursable }, set: { on in
            let profile = store.book.categories.first { $0.id == categoryId }?.profile
            extras.isReimbursable = on
            extras.includeInBudget = !on && (profile?.defaultInBudget ?? true)
            extras.includeInAnalysis = !on && (profile?.defaultInAnalysis ?? true)
        })
    }

    private var typeButtons: some View {
        HStack(spacing: 8) {
            if editing == nil {
                Button { showingAI = true } label: {
                    Text(T("AI 記帳"))
                        .fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(Capsule().fill(theme.button))
                        .foregroundColor(theme.primary)
                }
                .sheet(isPresented: $showingAI) { TextEntryView() }
                // AI bookkeeping finished: close this sheet too and land on the home page.
                .onReceive(NotificationCenter.default.publisher(for: .goHome)) { _ in dismiss() }
            }
            ForEach([(TransactionKind.expense, T("支出")), (.income, T("收入")), (.transfer, T("轉帳"))], id: \.0) { item in
                Button {
                    if kind != item.0 { kind = item.0; categoryId = "" }
                } label: {
                    Text(item.1)
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(Capsule().fill(kind == item.0 ? theme.primary : theme.button))
                        .foregroundColor(kind == item.0 ? theme.onPrimary : theme.text)
                }
                .accessibilityAddTraits(kind == item.0 ? .isSelected : [])
            }
        }
    }

    private var amountCard: some View {
        Card {
            VStack(alignment: .trailing, spacing: 2) {
                Text(T("金額（元）")).font(.caption).foregroundColor(theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(expression.isEmpty ? "0" : expression)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundColor(theme.text).lineLimit(1).minimumScaleFactor(0.4)
                    .accessibilityIdentifier("amount-display")
                if let value, expression.contains(where: { "+-×÷".contains($0) }) {
                    Text("= \(MoneyFormat.text((try? MoneyScale.minor(fromMajor: value)) ?? 0))")
                        .font(.subheadline).foregroundColor(theme.muted)
                }
            }
        }
    }

    private var detailsCard: some View {
        Card {
            VStack(spacing: 10) {
                HStack {
                    DatePicker(T("交易時間"), selection: $date).labelsHidden()
                    Spacer()
                    Button(T("附加資訊")) { showingExtra = true }.foregroundColor(theme.primary)
                }
                if kind == .transfer {
                    accountPicker(T("轉出帳戶"), $accountId)
                    accountPicker(T("轉入帳戶"), $peerAccountId)
                } else {
                    accountPicker(T("帳戶"), $accountId)
                    GroupedPicker(title: T("分類"), selection: $categoryId,
                                  groups: categoryGroups(store.categories(kind: kind == .income ? .income : .expense)))
                }
            }
        }
    }

    private func accountPicker(_ title: String, _ selection: Binding<String>) -> some View {
        GroupedPicker(title: title, selection: selection, groups: accountGroups(store.activeAccounts))
    }

    private var keypad: some View {
        VStack(spacing: 6) {
            ForEach(keys, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(row, id: \.self) { key in
                        keyButton(key) { press(key) }
                    }
                }
            }
            HStack(spacing: 6) {
                keyButton("⌫") { if !expression.isEmpty { expression.removeLast() } }
                    .accessibilityLabel(T("倒退"))
                keyButton("=") { if let value { expression = plain(value) } }
            }
        }
    }

    private func keyButton(_ key: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(key)
                .font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 42)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme.button))
                .foregroundColor("÷×-+=".contains(key) ? theme.primary : theme.text)
        }
        .accessibilityIdentifier("key-\(key)")
    }

    private var actions: some View {
        HStack(spacing: 8) {
            if editing == nil {
                Button { save(close: false) } label: {
                    Text(T("再記")).fontWeight(.bold).frame(maxWidth: .infinity, minHeight: 46)
                        .background(Capsule().fill(theme.button)).foregroundColor(theme.text)
                }
            }
            Button { save(close: true) } label: {
                Text(editing == nil ? T("建立交易") : T("儲存")).fontWeight(.bold)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Capsule().fill(theme.primary)).foregroundColor(theme.onPrimary)
            }
        }
    }

    private var extraSheet: some View {
        NavigationView {
            ThemedForm {
                Section(T("備註")) { TextField(T("備註"), text: $extras.note) }
                if kind != .transfer {
                    Section(T("附加項目")) {
                        ForEach($addonRows) { $row in
                            HStack {
                                Button(row.isMinus ? "−" : "+") { row.isMinus.toggle() }
                                    .buttonStyle(.bordered)
                                    .accessibilityLabel(row.isMinus ? T("減") : T("加"))
                                Text(row.name)
                                TextField(T("金額"), text: $row.amount)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                            }
                        }
                        .onDelete { addonRows.remove(atOffsets: $0) }
                        Menu(T("新增附加項目")) {
                            ForEach(store.addons) { addon in
                                Button(addon.name) {
                                    addonRows.append(AddonRow(
                                        name: addon.name, isMinus: addon.isMinus ?? false,
                                        amount: addon.amountMinor > 0 ? editableAmount(addon.amountMinor) : ""))
                                }
                            }
                        }
                    }
                }
                Section {
                    if kind == .expense { Toggle(T("報銷"), isOn: reimbursable) }
                    Toggle(T("紀錄預算"), isOn: $extras.includeInBudget)
                    Toggle(T("紀錄收支"), isOn: $extras.includeInAnalysis)
                }
            }
            .navigationTitle(T("附加資訊"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(T("完成")) { showingExtra = false } } }
        }
        .navigationViewStyle(.stack)
    }

    /// Keypad amount plus the add-on rows; nil when a row has no valid amount.
    private func totalWithAddons(_ base: Double) -> (Double, String)? {
        var total = base
        var parts: [String] = []
        for row in addonRows where kind != .transfer {
            guard let minor = positiveMinor(row.amount) else { return nil }
            total += (row.isMinus ? -1 : 1) * Double(minor) / 100
            parts.append("\(row.name)\(row.isMinus ? "-" : "+")\(editableAmount(minor))")
        }
        return (total, parts.joined(separator: "、"))
    }

    private func press(_ key: String) {
        formError = nil
        if key == "C" { expression = ""; return }
        if "÷×-+".contains(key) {
            if expression.isEmpty { return }
            if let last = expression.last, "÷×-+".contains(last) { expression.removeLast() }
        }
        if key == "." {
            let current = expression.split(whereSeparator: { "÷×-+".contains($0) }).last.map(String.init) ?? ""
            let endsWithOperator = expression.last.map { "÷×-+".contains($0) } ?? true
            if !endsWithOperator && current.contains(".") { return }
            if endsWithOperator { expression += "0" }
        }
        if expression.count < 40 { expression += key }
    }

    private func plain(_ value: Double) -> String {
        value == value.rounded() && abs(value) < 1e15 ? String(Int64(value)) : String(value)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let tx = editing else {
            accountId = store.activeAccounts.first?.id ?? ""
            return
        }
        kind = tx.kind
        expression = plain(abs(Double(tx.amountMinor)) / 100)
        accountId = tx.accountId
        peerAccountId = tx.peerAccountId ?? ""
        categoryId = tx.categoryId
        date = DayKeys.date(dayKey: tx.dayKey, time: tx.time) ?? Date()
        extras = TransactionExtras(time: tx.time, note: tx.note, includeInBudget: tx.includeInBudget ?? true,
                                   includeInAnalysis: tx.includeInAnalysis ?? true,
                                   isReimbursable: tx.isReimbursable ?? false)
    }

    private func save(close: Bool) {
        guard let amount = value, amount > 0 else { formError = T("請輸入大於 0 的金額"); return }
        guard !accountId.isEmpty else { formError = T("請選擇帳戶"); return }
        if kind == .transfer {
            guard !peerAccountId.isEmpty else { formError = T("請選擇轉入帳戶"); return }
        } else if categoryId.isEmpty {
            formError = T("請選擇分類")
            return
        }
        guard let (total, addonText) = totalWithAddons(amount) else { formError = T("請填寫附加項目金額"); return }
        guard total > 0 else { formError = T("加上附加項目後金額需大於 0"); return }
        var details = extras
        details.time = DayKeys.time(for: date)
        if !addonText.isEmpty {
            let line = AddonNote.prefix + addonText
            details.note = details.note.isEmpty ? line : details.note + "\n" + line
        }
        let ok = store.saveTransaction(
            id: editing?.id, kind: kind, accountId: accountId,
            peerAccountId: kind == .transfer ? peerAccountId : nil,
            categoryId: kind == .transfer ? "" : categoryId,
            amountMajor: total, dayKey: DayKeys.key(for: date), extras: details)
        guard ok else {
            formError = store.lastError
            store.clearError()
            return
        }
        if close {
            dismiss()
        } else {
            expression = ""
            addonRows = []
            extras = TransactionExtras()
            // The category stays, so its defaults apply to the next entry too.
            if let profile = store.book.categories.first(where: { $0.id == categoryId })?.profile {
                let on = profile.defaultReimbursable
                extras.isReimbursable = on
                extras.includeInBudget = profile.defaultInBudget && !on
                extras.includeInAnalysis = profile.defaultInAnalysis && !on
            }
            formError = nil
        }
    }
}

struct AddonRow: Identifiable {
    let id = UUID()
    var name: String
    var isMinus: Bool
    var amount: String
}

/// 退款（SMB `createRefundAdjustment`）：可退部分或全部，一筆交易一次。
struct RefundForm: View {
    let source: StrawCore.Transaction

    @EnvironmentObject private var store: BookStore
    @State private var amount = ""
    @State private var accountId = ""
    @State private var date = Date()

    var body: some View {
        SheetForm(title: T("退款"), save: {
            guard let value = amount.isEmpty ? abs(source.amountMinor) : positiveMinor(amount) else { return T("金額格式錯誤") }
            return store.formResult(store.run {
                try $0.addRefund(of: source.id, amountMinor: value, accountId: accountId, dayKey: DayKeys.key(for: date))
            })
        }) {
            TextField(T("退款金額（空白＝\(MoneyFormat.text(abs(source.amountMinor)))）"), text: $amount)
                .keyboardType(.decimalPad)
            AccountPicker(title: T("退款帳戶"), selection: $accountId)
            DatePicker(T("日期"), selection: $date, displayedComponents: .date)
        }
        .onAppear { if accountId.isEmpty { accountId = source.accountId } }
    }
}
