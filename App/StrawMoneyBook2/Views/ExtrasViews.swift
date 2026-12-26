import SwiftUI
import StrawCore

let currencyCodes = ["TWD", "USD", "JPY", "EUR", "CNY", "HKD", "KRW", "GBP"]

/// 匯率（SMB `SettingsExchangeRatePage.vue`），手動輸入。
struct RatesView: View {
    @EnvironmentObject private var store: BookStore
    @AppStorage(RateSync.autoKey) private var auto = true
    @AppStorage(RateSync.intervalKey) private var interval = 1
    @AppStorage(RateSync.lastKey) private var last = 0.0
    @State private var drafts: [String: String] = [:]
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        Form {
            Section {
                Toggle(T("自動同步匯率"), isOn: $auto)
                if auto {
                    Picker(T("同步間隔"), selection: $interval) {
                        ForEach([1, 6, 12, 24], id: \.self) { Text(T("\($0) 小時")).tag($0) }
                    }
                }
                Button(busy ? T("同步中…") : T("立即同步匯率")) {
                    busy = true
                    Task {
                        message = await store.syncRates(force: true) ?? T("匯率已更新")
                        busy = false
                    }
                }
                .disabled(busy)
            } footer: {
                Text(last > 0
                     ? T("上次同步：\(Date(timeIntervalSince1970: last).formatted(date: .abbreviated, time: .shortened))。來源 open.er-api.com。")
                     : T("有外幣帳戶時，開啟 App 會自動同步。來源 open.er-api.com。"))
            }
            Section {
                ForEach(currencyCodes.dropFirst(), id: \.self) { code in
                    HStack {
                        Text("1 \(code) =")
                        TextField(store.book.rates?[code].map { String(format: "%.4f", $0) } ?? T("未設定"),
                                  text: Binding(get: { drafts[code] ?? "" }, set: { drafts[code] = $0 }))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                        Text("TWD")
                    }
                }
                Button(T("儲存匯率"), action: save).disabled(drafts.values.allSatisfy(\.isEmpty))
            } footer: {
                Text(T("手動輸入的值在下次自動同步時會被覆蓋。已記的交易沿用記帳當時的匯率，資產總額用目前匯率換算。"))
            }
            if let message { Text(message) }
        }
        .navigationTitle(T("匯率"))
    }

    private func save() {
        for (code, text) in drafts where !text.isEmpty {
            guard let value = Double(text), store.setRate(currency: code, rate: value) else {
                message = T("\(code) 匯率格式錯誤")
                store.clearError()
                return
            }
        }
        drafts = [:]
        message = T("已儲存")
    }
}

/// 附加項目（SMB `SettingsAddonTemplatePage.vue`）：名稱與預設加減。
struct AddonsView: View {
    @EnvironmentObject private var store: BookStore
    @State private var name = ""
    @State private var isMinus = false

    var body: some View {
        Form {
            Section(T("新增")) {
                TextField(T("名稱"), text: $name)
                Picker(T("方向"), selection: $isMinus) {
                    Text(T("加 +")).tag(false)
                    Text(T("減 −")).tag(true)
                }
                .pickerStyle(.segmented)
                Button(T("新增附加項目")) {
                    if store.saveAddon(name: name, isMinus: isMinus) { name = "" }
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Section(T("附加項目（左滑刪除）")) {
                ForEach(store.addons) { addon in
                    HStack {
                        Text(addon.name)
                        Spacer()
                        Text((addon.isMinus ?? false) ? T("減") : T("加")).foregroundColor(.secondary)
                    }
                }
                .onDelete { offsets in offsets.map { store.addons[$0].id }.forEach { store.deleteAddon(id: $0) } }
            }
        }
        .navigationTitle(T("附加項目"))
    }
}

/// 自動分類規則（SMB `SettingsAutoFillRulesPage.vue` 與 `SettingsAutoFillRuleEditPage.vue`）。
struct RulesView: View {
    @EnvironmentObject private var store: BookStore
    @State private var adding = false
    @State private var editing: AutoRule?

    var body: some View {
        List {
            Section {
                ForEach(store.rules) { rule in
                    Button { editing = rule } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.keyword).foregroundColor(.primary)
                            Text(summary(rule)).font(.caption).foregroundColor(.secondary)
                        }
                    }
                }
                .onDelete { offsets in offsets.map { store.rules[$0].id }.forEach { store.deleteRule(id: $0) } }
            } footer: {
                Text(T("備註或 AI 記帳的文字符合關鍵字時，自動帶入規則設定的欄位。點一下編輯，左滑刪除。"))
            }
        }
        .navigationTitle(T("自動分類規則"))
        .toolbar {
            Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel(T("新增規則"))
        }
        .sheet(isPresented: $adding) { RuleForm(rule: nil) }
        .sheet(item: $editing) { RuleForm(rule: $0) }
    }

    private func summary(_ rule: AutoRule) -> String {
        var parts: [String] = []
        if !rule.categoryId.isEmpty { parts.append(store.name(ofCategory: rule.categoryId)) }
        if let account = rule.accountId {
            parts.append(store.name(ofAccount: account)
                + (rule.peerAccountId.map { " → " + store.name(ofAccount: $0) } ?? ""))
        }
        if let amount = rule.amountMinor { parts.append(MoneyFormat.text(amount)) }
        if let note = rule.note { parts.append(note) }
        if rule.reimbursable == true { parts.append(T("報銷")) }
        parts += (rule.addons ?? []).map(\.name)
        return parts.joined(separator: " · ")
    }
}

struct RuleForm: View {
    let rule: AutoRule?

    @EnvironmentObject private var store: BookStore
    @State private var keyword = ""
    @State private var type: TransactionKind = .expense
    @State private var accountId = ""
    @State private var peerId = ""
    @State private var categoryId = ""
    @State private var amount = ""
    @State private var note = ""
    @State private var reimbursable = false
    @State private var rows: [AddonRow] = []
    @State private var loaded = false

    var body: some View {
        SheetForm(title: rule == nil ? T("新增規則") : T("編輯規則"), save: save) {
            Section {
                TextField(T("關鍵字"), text: $keyword)
                Picker(T("類型"), selection: $type) {
                    Text(T("支出")).tag(TransactionKind.expense)
                    Text(T("收入")).tag(TransactionKind.income)
                    Text(T("轉帳")).tag(TransactionKind.transfer)
                }
                .pickerStyle(.segmented)
                .onChange(of: type) { _ in
                    if !categoryGroups(categories).flatMap(\.options).contains(where: { $0.id == categoryId }) {
                        categoryId = ""
                    }
                }
            } footer: {
                Text(T("多個關鍵字可用「或」（任一個）或「和」（全部）連接。"))
            }
            Section {
                GroupedPicker(title: type == .transfer ? T("轉出帳戶") : T("帳戶"), selection: $accountId,
                              groups: accountGroups(store.activeAccounts), emptyLabel: T("不指定"))
                if type == .transfer {
                    GroupedPicker(title: T("轉入帳戶"), selection: $peerId,
                                  groups: accountGroups(store.activeAccounts), emptyLabel: T("不指定"))
                } else {
                    GroupedPicker(title: T("分類"), selection: $categoryId, groups: categoryGroups(categories),
                                  emptyLabel: T("不指定"))
                }
                TextField(T("金額（選填）"), text: $amount).keyboardType(.decimalPad)
                TextField(T("備註（選填）"), text: $note)
                if type == .expense { Toggle(T("報銷"), isOn: $reimbursable) }
            }
            if type != .transfer {
                Section(T("附加項目")) {
                    ForEach($rows) { $row in
                        HStack {
                            Text("\(row.name) \(row.isMinus ? "−" : "+")")
                            TextField(T("金額"), text: $row.amount)
                                .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        }
                    }
                    .onDelete { rows.remove(atOffsets: $0) }
                    if store.addons.isEmpty {
                        Text(T("先到「附加項目」建立項目")).foregroundColor(.secondary)
                    } else {
                        Menu(T("加入附加項目")) {
                            ForEach(store.addons) { addon in
                                Button(addon.name) {
                                    rows.append(AddonRow(
                                        name: addon.name, isMinus: addon.isMinus ?? false,
                                        amount: addon.amountMinor > 0 ? editableAmount(addon.amountMinor) : ""))
                                }
                            }
                        }
                    }
                }
            }
        }
        .onAppear(perform: load)
    }

    private var categories: [LedgerCategory] { store.categories(kind: type == .income ? .income : .expense) }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let rule else { return }
        keyword = rule.keyword
        type = rule.type ?? (store.categories(kind: .income).contains { $0.id == rule.categoryId } ? .income : .expense)
        accountId = rule.accountId ?? ""
        peerId = rule.peerAccountId ?? ""
        categoryId = rule.categoryId
        amount = rule.amountMinor.map(editableAmount) ?? ""
        note = rule.note ?? ""
        reimbursable = rule.reimbursable ?? false
        rows = (rule.addons ?? []).map { AddonRow(name: $0.name, isMinus: $0.isMinus, amount: editableAmount($0.amountMinor)) }
    }

    private func save() -> String? {
        guard !keyword.trimmingCharacters(in: .whitespaces).isEmpty else { return T("請輸入關鍵字") }
        if !amount.isEmpty && positiveMinor(amount) == nil { return T("請輸入大於 0 的金額") }
        var addons: [RuleAddon] = []
        for row in rows where type != .transfer {
            guard let minor = positiveMinor(row.amount) else { return T("請填寫附加項目金額") }
            addons.append(RuleAddon(name: row.name, amountMinor: minor, isMinus: row.isMinus))
        }
        let saved = AutoRule(
            id: rule?.id ?? UUID().uuidString, ledgerId: store.activeLedgerId, keyword: keyword, categoryId: categoryId,
            accountId: accountId.isEmpty ? nil : accountId, type: type, peerAccountId: peerId.isEmpty ? nil : peerId,
            amountMinor: amount.isEmpty ? nil : positiveMinor(amount), note: note.isEmpty ? nil : note,
            reimbursable: reimbursable, addons: addons.isEmpty ? nil : addons)
        return store.formResult(store.saveRule(saved))
    }
}

/// 共享額度池表單（SMB `BudgetPoolPage.vue`）。
struct PoolForm: View {
    let periodKey: String
    let pool: BudgetPool?

    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var amount: String
    @State private var isDaily: Bool
    @State private var picked: Set<String>
    @State private var rolls: Bool
    @State private var own: [String: String]

    init(periodKey: String, pool: BudgetPool?) {
        self.periodKey = periodKey
        self.pool = pool
        _name = State(initialValue: pool?.name ?? "")
        _amount = State(initialValue: pool.map { editableAmount($0.amountMinor) } ?? "")
        _isDaily = State(initialValue: pool?.isDaily ?? false)
        _picked = State(initialValue: Set(pool?.categoryIds ?? []))
        _rolls = State(initialValue: pool?.rolls != false)
        _own = State(initialValue: Dictionary((pool?.children ?? []).map { ($0.categoryId, editableAmount($0.amountMinor)) },
                                              uniquingKeysWith: { a, _ in a }))
    }

    var body: some View {
        SheetForm(title: pool == nil ? T("新增共享額度池") : T("編輯共享額度池"), save: save) {
            TextField(T("名稱"), text: $name)
            Picker(T("金額方式"), selection: $isDaily) {
                Text(T("本期總額")).tag(false)
                Text(T("每日額度")).tag(true)
            }
            .pickerStyle(.segmented)
            TextField(isDaily ? T("每日金額") : T("本期金額"), text: $amount).keyboardType(.decimalPad)
                .accessibilityIdentifier("pool-amount")
            Toggle(T("剩餘額度留在池內"), isOn: $rolls)
            Section {
                NavigationLink(destination: PoolCategoryPicker(picked: $picked)) {
                    HStack {
                        Text(T("共用的分類"))
                        Spacer()
                        Text(T("已選 \(picked.count) 個")).foregroundColor(.secondary)
                    }
                }
                .accessibilityIdentifier("pool-categories")
            }
            if !picked.isEmpty {
                Section(T("子項目預算（選填）")) {
                    ForEach(store.categories(kind: .expense).filter { picked.contains($0.id) }) { category in
                        HStack(spacing: 12) {
                            CategoryIcon(icon: store.icon(ofCategory: category.id)).frame(width: 28)
                            Text(category.name)
                            Spacer()
                            TextField(T("不限"), text: Binding(get: { own[category.id] ?? "" }, set: { own[category.id] = $0 }))
                                .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                .frame(maxWidth: 120)
                                .accessibilityIdentifier("pool-child-\(category.name)")
                        }
                        .frame(minHeight: 36)
                    }
                }
            }
            if let pool {
                Button(T("刪除額度池"), role: .destructive) {
                    if store.deleteBudgetPool(id: pool.id) { dismiss() }
                }
            }
        }
    }

    private func save() -> String? {
        guard let minor = positiveMinor(amount) else { return T("請輸入大於 0 的金額") }
        var result = BudgetPool(id: pool?.id ?? UUID().uuidString, ledgerId: store.activeLedgerId, periodKey: periodKey,
                                name: name, amountMinor: minor, isDaily: isDaily, categoryIds: Array(picked))
        result.rolls = rolls ? nil : false
        result.children = picked.compactMap { id in
            guard let text = own[id], let value = positiveMinor(text) else { return nil }
            // Keeps the daily rule an imported child item came with.
            var child = pool?.children?.first { $0.categoryId == id } ?? PoolChild(categoryId: id, amountMinor: value)
            child.amountMinor = value
            return child
        }
        return store.formResult(store.saveBudgetPool(result))
    }
}

/// Which categories draw from a pool.
private struct PoolCategoryPicker: View {
    @Binding var picked: Set<String>
    @EnvironmentObject private var store: BookStore

    var body: some View {
        List {
            ForEach(categoryGroups(store.categories(kind: .expense))) { group in
                Section(group.title) {
                    ForEach(group.options) { category in
                        Button {
                            if picked.contains(category.id) { picked.remove(category.id) } else { picked.insert(category.id) }
                        } label: {
                            HStack(spacing: 12) {
                                CategoryIcon(icon: category.icon).frame(width: 28)
                                Text(category.name).foregroundColor(.primary)
                                Spacer()
                                Image(systemName: picked.contains(category.id) ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                            }
                            .frame(minHeight: 36)
                        }
                    }
                }
            }
        }
        .navigationTitle(T("共用的分類"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 預算結餘轉存（手動）。
struct SurplusForm: View {
    let remaining: MinorAmount

    @EnvironmentObject private var store: BookStore
    @State private var from = ""
    @State private var to = ""
    @State private var amount = ""

    var body: some View {
        SheetForm(title: T("結餘存入帳戶"), save: {
            guard let minor = positiveMinor(amount) else { return T("請輸入大於 0 的金額") }
            guard !from.isEmpty, !to.isEmpty else { return T("請選擇帳戶") }
            return store.formResult(store.saveTransaction(
                id: nil, kind: .transfer, accountId: from, peerAccountId: to, categoryId: "",
                amountMajor: Double(minor) / 100, dayKey: store.today.description,
                extras: TransactionExtras(note: T("預算結餘"))))
        }) {
            AccountPicker(title: T("轉出帳戶"), selection: $from)
            AccountPicker(title: T("存入帳戶"), selection: $to)
            TextField(T("金額"), text: $amount).keyboardType(.decimalPad)
        }
        .onAppear { if amount.isEmpty { amount = editableAmount(remaining) } }
    }
}
