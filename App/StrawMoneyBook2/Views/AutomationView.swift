import SwiftUI
import StrawCore

/// The three steps of bank and invoice sync the user may hand to the app. The captcha stays manual.
enum Automation {
    static let loginKey = "auto.login", syncKey = "auto.sync", writeKey = "auto.write", learnKey = "auto.learn"
    static let notifyKey = "auto.notify"
    /// Hours between syncs on opening the app; 0 is every time it is opened.
    static let hoursKey = "auto.hours"
    static var hours: Int { UserDefaults.standard.object(forKey: hoursKey) as? Int ?? 8 }
    static var notify: Bool { UserDefaults.standard.object(forKey: notifyKey) as? Bool ?? true }
    static var learn: Bool { UserDefaults.standard.object(forKey: learnKey) as? Bool ?? true }
    static var login: Bool { UserDefaults.standard.object(forKey: loginKey) as? Bool ?? true }
    static var sync: Bool { UserDefaults.standard.object(forKey: syncKey) as? Bool ?? true }
    static var write: Bool { UserDefaults.standard.object(forKey: writeKey) as? Bool ?? false }
}

/// Asked once, the first time bank sync or e-invoice is opened.
struct LearningPrompt: ViewModifier {
    @State private var asking = false
    private static let askedKey = "auto.learn.asked"

    func body(content: Content) -> some View {
        content
            .onAppear { asking = !UserDefaults.standard.bool(forKey: Self.askedKey) }
            .alert(T("自動判斷分類"), isPresented: $asking) {
                Button(T("開啟")) { answer(true) }
                Button(T("不使用"), role: .cancel) { answer(false) }
            } message: {
                Text(T("先用內建的預訓練模型猜分類，之後依您自己的記帳習慣訓練。只在本機運算，資料不上傳。可隨時在「自動登入與同步設定」更改。"))
            }
    }

    private func answer(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Automation.learnKey)
        UserDefaults.standard.set(true, forKey: Self.askedKey)
    }
}

struct AutomationView: View {
    @EnvironmentObject private var store: BookStore
    @AppStorage(Automation.loginKey) private var login = true
    @AppStorage(Automation.syncKey) private var sync = true
    @AppStorage(Automation.writeKey) private var write = false
    @AppStorage(Automation.learnKey) private var learn = true
    @AppStorage(Automation.notifyKey) private var notify = true
    @AppStorage(Automation.hoursKey) private var hours = 8
    @EnvironmentObject private var membership: Membership
    @State private var editing: Editing?
    @State private var loginSite: LoginSite?

    private enum LoginSite: String, Identifiable {
        case hncb, einvoice
        var id: String { rawValue }
    }

    private func loginRow(_ title: String, _ site: LoginSite) -> some View {
        Button { loginSite = site } label: {
            HStack {
                Text(title).themeColor(\.text)
                Spacer()
                Text(LoginVault.has(site.rawValue) ? T("已儲存") : T("未設定")).themeColor(\.muted)
            }
        }
    }

    private struct Editing: Identifiable {
        let rule: ImportRule?
        var id: String { rule?.id ?? "new" }
    }

    private var rules: [ImportRule] { (store.book.importRules ?? []).filter { $0.ledgerId == store.activeLedgerId } }

    var body: some View {
        ThemedList {
            // Only members can use them; others see nothing unless something is already saved, to remove it.
            if membership.isMember || LoginVault.has(LoginSite.hncb.rawValue) || LoginVault.has(LoginSite.einvoice.rawValue) {
                Section(T("帳號密碼")) {
                    loginRow(T("華南銀行"), .hncb)
                    loginRow(T("電子發票"), .einvoice)
                }
            }
            if membership.isMember {
                Section(T("華南銀行")) {
                    NavigationLink { CardRangeView() } label: { Text(T("刷卡查詢期別")) }
                    Button(T("重新開啟餘額不符提醒")) { BankStore.shared.change { $0.unmuteAll() } }
                }
            }
            Section {
                Toggle(T("自動登入"), isOn: $login)
                Toggle(T("自動同步"), isOn: $sync)
                if sync {
                    Picker(T("同步頻率"), selection: $hours) {
                        Text(T("每 8 小時一次")).tag(8)
                        Text(T("每次開啟 App")).tag(0)
                    }
                }
                Toggle(T("自動寫入"), isOn: $write)
                Toggle(T("機器學習分類"), isOn: $learn)
                Toggle(T("同步完成通知"), isOn: $notify)
            } footer: {
                Text(T("儲存的帳密會自動填入；圖形驗證碼由手機辨識，真人驗證由您操作。"))
            }
            Section {
                ForEach(rules) { rule in
                    Button { editing = Editing(rule: rule) } label: { row(rule) }
                        .swipeActions {
                            Button(T("刪除"), role: .destructive) { _ = store.run { $0.deleteImportRule(id: rule.id) } }
                            Button(T("上移")) { _ = store.run { $0.raiseImportRule(id: rule.id) } }
                        }
                }
                Button(T("新增規則")) { editing = Editing(rule: nil) }
            } header: {
                Text(T("分析規則"))
            } footer: {
                Text(T("由上往下比對，第一條符合的生效；向左滑可上移或刪除。沒有符合時沿用智慧記帳的關鍵字規則。"))
            }
        }
        .navigationTitle(T("自動登入與同步設定"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $loginSite) { site in
            LoginForm(site: site.rawValue, fields: site == .hncb
                ? [(T("身分證字號"), true), (T("使用者代號"), false), (T("網路密碼"), true)]
                : [(T("手機號碼"), false), (T("驗證碼（載具密碼）"), true)])
        }
        .sheet(item: $editing) { ImportRuleForm(rule: $0.rule) }
    }

    private func row(_ rule: ImportRule) -> some View {
        var parts: [String] = []
        if !rule.keyword.isEmpty { parts.append(rule.keyword) }
        if rule.minMinor != nil || rule.maxMinor != nil {
            parts.append("\(rule.minMinor.map { MoneyFormat.text($0) } ?? "0")–\(rule.maxMinor.map { MoneyFormat.text($0) } ?? "∞")")
        }
        if rule.fromTime != nil || rule.toTime != nil { parts.append("\(rule.fromTime ?? "00:00")–\(rule.toTime ?? "23:59")") }
        if let days = rule.weekdays, !days.isEmpty { parts.append(days.map(ImportRuleForm.dayName).joined(separator: " ")) }
        let category = store.book.categories.first { $0.id == rule.categoryId }?.name ?? T("分類已刪除")
        return VStack(alignment: .leading) {
            Text(category).themeColor(\.text)
            Text(parts.isEmpty ? T("所有明細") : parts.joined(separator: " · ")).font(.caption).themeColor(\.muted)
        }
    }
}

/// The guessed category and claim mark of one line in a confirmation list, both changeable.
struct ChoiceRows: View {
    let categories: [LedgerCategory]
    let income: Bool
    @Binding var choice: ImportChoice

    var body: some View {
        GroupedPicker(title: T("分類"), selection: $choice.categoryId, groups: categoryGroups(categories),
                      emptyLabel: T("未分類"))
        if !income { Toggle(T("可報銷"), isOn: $choice.reimbursable) }
    }
}

private struct ImportRuleForm: View {
    let rule: ImportRule?

    @EnvironmentObject private var store: BookStore
    @State private var keyword = ""
    @State private var low = ""
    @State private var high = ""
    @State private var from = ""
    @State private var to = ""
    @State private var days: Set<Int> = []
    @State private var categoryId = ""

    static func dayName(_ day: Int) -> String {
        [T("週一"), T("週二"), T("週三"), T("週四"), T("週五"), T("週六"), T("週日")][max(0, min(6, day - 1))]
    }

    var body: some View {
        SheetForm(title: rule == nil ? T("新增規則") : T("編輯規則"), save: save) {
            Section {
                GroupedPicker(title: T("記到分類"), selection: $categoryId,
                              groups: categoryGroups(store.book.categories.filter {
                                  $0.ledgerId == store.activeLedgerId && $0.archived != true
                              }))
            }
            Section {
                TextField(T("商家或摘要包含（可用「或」「和」）"), text: $keyword)
                TextField(T("最低金額"), text: $low).keyboardType(.decimalPad)
                TextField(T("最高金額"), text: $high).keyboardType(.decimalPad)
                TextField(T("開始時間（例 11:00）"), text: $from).keyboardType(.numbersAndPunctuation)
                TextField(T("結束時間（例 14:00）"), text: $to).keyboardType(.numbersAndPunctuation)
            } header: {
                Text(T("條件（留空表示不限）"))
            } footer: {
                Text(T("銀行與發票沒有提供位置，地點請用商家名稱比對。沒有時間的明細不符合時間條件。"))
            }
            Section(T("星期（不選表示每天）")) {
                ForEach(1...7, id: \.self) { day in
                    Toggle(Self.dayName(day), isOn: Binding(
                        get: { days.contains(day) },
                        set: { if $0 { days.insert(day) } else { days.remove(day) } }))
                }
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard let rule, categoryId.isEmpty else { return }
        keyword = rule.keyword
        low = rule.minMinor.map(editableAmount) ?? ""
        high = rule.maxMinor.map(editableAmount) ?? ""
        from = rule.fromTime ?? ""
        to = rule.toTime ?? ""
        days = Set(rule.weekdays ?? [])
        categoryId = rule.categoryId
    }

    private func save() -> String? {
        guard !categoryId.isEmpty else { return T("請選擇分類") }
        var amounts: [MinorAmount?] = []
        for text in [low, high] {
            if text.isEmpty { amounts.append(nil); continue }
            guard let value = Double(text), value >= 0, value < 1e11 else { return T("金額格式不正確") }
            amounts.append(MinorAmount((value * 100).rounded()))
        }
        var times: [String?] = []
        for text in [from, to] {
            if text.isEmpty { times.append(nil); continue }
            let parts = text.replacingOccurrences(of: "：", with: ":").split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return T("時間格式不正確") }
            times.append(String(format: "%02d:%02d", parts[0], parts[1]))
        }
        let next = ImportRule(id: rule?.id ?? UUID().uuidString, ledgerId: store.activeLedgerId, keyword: keyword,
                              minMinor: amounts[0], maxMinor: amounts[1], fromTime: times[0], toTime: times[1],
                              weekdays: days.isEmpty ? nil : days.sorted(), categoryId: categoryId)
        return store.formResult(store.run { try $0.saveImportRule(next) })
    }
}
