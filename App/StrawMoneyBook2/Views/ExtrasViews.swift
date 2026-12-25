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

/// 自動分類規則（SMB `SettingsAutoFillRulesPage.vue`）。
struct RulesView: View {
    @EnvironmentObject private var store: BookStore
    @State private var keyword = ""
    @State private var categoryId = ""
    @State private var accountId = ""

    var body: some View {
        Form {
            Section {
                TextField(T("關鍵字"), text: $keyword)
                GroupedPicker(title: T("分類"), selection: $categoryId, groups: categoryGroups(store.categories(kind: .expense) + store.categories(kind: .income)))
                GroupedPicker(title: T("帳戶（選填）"), selection: $accountId, groups: accountGroups(store.activeAccounts), emptyLabel: T("不指定"))
                Button(T("新增規則")) {
                    if store.saveRule(keyword: keyword, categoryId: categoryId,
                                      accountId: accountId.isEmpty ? nil : accountId) {
                        keyword = ""
                    }
                }
                .disabled(keyword.isEmpty || categoryId.isEmpty)
            } footer: {
                Text(T("備註或 AI 記帳的文字包含關鍵字時，自動帶入分類與帳戶。"))
            }
            Section(T("規則（左滑刪除）")) {
                ForEach(store.rules) { rule in
                    HStack {
                        Text("\(rule.keyword) →")
                        Label { Text(store.name(ofCategory: rule.categoryId)) } icon: { CategoryIcon(icon: store.icon(ofCategory: rule.categoryId)) }
                    }
                }
                .onDelete { offsets in offsets.map { store.rules[$0].id }.forEach { store.deleteRule(id: $0) } }
            }
        }
        .navigationTitle(T("自動分類規則"))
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
            if !picked.isEmpty {
                Section(T("子項目預算（選填）")) {
                    ForEach(store.categories(kind: .expense).filter { picked.contains($0.id) }) { category in
                        HStack {
                            Text(category.name)
                            TextField(T("不限"), text: Binding(get: { own[category.id] ?? "" }, set: { own[category.id] = $0 }))
                                .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        }
                    }
                }
            }
            ForEach(categoryGroups(store.categories(kind: .expense))) { group in
              Section(T("共用的分類 · \(group.title)")) {
                ForEach(group.options) { category in
                    Button {
                        if picked.contains(category.id) { picked.remove(category.id) } else { picked.insert(category.id) }
                    } label: {
                        HStack {
                            CategoryIcon(icon: category.icon).frame(width: 24)
                            Text(category.name).foregroundColor(.primary)
                            Spacer()
                            if picked.contains(category.id) {
                                Image(systemName: "checkmark").accessibilityIdentifier("pool-picked")
                            }
                        }
                    }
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
