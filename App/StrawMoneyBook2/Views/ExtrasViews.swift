import SwiftUI
import StrawCore

let currencyCodes = ["TWD", "USD", "JPY", "EUR", "CNY", "HKD", "KRW", "GBP"]

/// 匯率（SMB `SettingsExchangeRatePage.vue`），手動輸入。
struct RatesView: View {
    @EnvironmentObject private var store: BookStore
    @State private var drafts: [String: String] = [:]
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                ForEach(currencyCodes.dropFirst(), id: \.self) { code in
                    HStack {
                        Text("1 \(code) =")
                        TextField(store.book.rates?[code].map { "\($0)" } ?? T("未設定"),
                                  text: Binding(get: { drafts[code] ?? "" }, set: { drafts[code] = $0 }))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                        Text("TWD")
                    }
                }
                Button(T("儲存匯率"), action: save).disabled(drafts.values.allSatisfy(\.isEmpty))
            } footer: {
                Text(T("不會自動更新。已記的交易沿用記帳當時的匯率，資產總額用目前匯率換算。"))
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
    @State private var name = ""
    @State private var amount = ""
    @State private var isDaily = false
    @State private var picked: Set<String> = []
    @State private var loaded = false

    var body: some View {
        SheetForm(title: pool == nil ? T("新增共享額度池") : T("編輯共享額度池"), save: save) {
            TextField(T("名稱"), text: $name)
            Picker(T("金額方式"), selection: $isDaily) {
                Text(T("本期總額")).tag(false)
                Text(T("每日額度")).tag(true)
            }
            .pickerStyle(.segmented)
            TextField(T("金額"), text: $amount).keyboardType(.decimalPad)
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
                            if picked.contains(category.id) { Image(systemName: "checkmark") }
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
        .onAppear {
            guard !loaded else { return }
            loaded = true
            guard let pool else { return }
            name = pool.name
            amount = editableAmount(pool.amountMinor)
            isDaily = pool.isDaily
            picked = Set(pool.categoryIds)
        }
    }

    private func save() -> String? {
        guard let minor = positiveMinor(amount) else { return T("請輸入大於 0 的金額") }
        return store.formResult(store.saveBudgetPool(BudgetPool(
            id: pool?.id ?? UUID().uuidString, ledgerId: store.activeLedgerId, periodKey: periodKey, name: name,
            amountMinor: minor, isDaily: isDaily, categoryIds: Array(picked))))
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
