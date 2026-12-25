import SwiftUI

/// 設定：預算期間（曆月或發薪週期）。
struct SettingsView: View {
    @EnvironmentObject private var store: BookStore
    @AppStorage("theme") private var themeID = Theme.defaultID
    @AppStorage(AppLanguage.key) private var language = AppLanguage.system.rawValue
    @AppStorage(Reminders.dailyKey) private var dailyReminder = false
    @AppStorage(Reminders.hourKey) private var hour = 21
    @AppStorage(Reminders.minuteKey) private var minute = 0
    @AppStorage(Reminders.cardKey) private var cardReminder = false
    @AppStorage(AppLock.key) private var appLock = false

    var body: some View {
        NavigationView {
            Form {
                Section(T("帳本與記帳")) {
                    NavigationLink { LedgersView() } label: { FALabel(T("帳本管理"), "fa-book") }
                    NavigationLink { CategoriesView() } label: { FALabel(T("分類管理"), "fa-tags") }
                    NavigationLink { AddonsView() } label: { FALabel(T("附加項目"), "fa-receipt") }
                    NavigationLink { RulesView() } label: { FALabel(T("自動分類規則"), "fa-wand-magic-sparkles") }
                    NavigationLink { RatesView() } label: { FALabel(T("匯率"), "fa-arrow-right-arrow-left") }
                }
                Section(T("資料與備份")) {
                    NavigationLink { DataView() } label: { FALabel(T("資料管理與備份"), "fa-database") }
                    NavigationLink { CloudSyncView() } label: { FALabel(T("帳本同步與共享"), "fa-cloud-arrow-up") }
                }
                Section(T("介面與安全")) {
                    Picker(selection: $language) {
                        ForEach(AppLanguage.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                    } label: { FALabel(T("語言"), "fa-language") }
                    Picker(selection: $themeID) {
                        ForEach(Theme.all) { Text(L($0.name)).tag($0.id) }
                    } label: { FALabel(T("主題"), "fa-palette") }
                    Toggle(isOn: $appLock) { FALabel(T("開啟 App 需驗證"), "fa-shield-halved") }
                    Toggle(isOn: $dailyReminder) { FALabel(T("每日記帳提醒"), "fa-calendar-days") }
                    if dailyReminder {
                        DatePicker(T("提醒時間"), selection: Binding(
                            get: { Calendar.current.date(from: DateComponents(hour: hour, minute: minute)) ?? Date() },
                            set: {
                                let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                                hour = c.hour ?? 21
                                minute = c.minute ?? 0
                                Reminders.refresh(dues: store.cardDues)
                            }
                        ), displayedComponents: .hourAndMinute)
                    }
                    Toggle(isOn: $cardReminder) { FALabel(T("信用卡繳款提醒"), "fa-credit-card") }
                }
                Section {
                    Toggle(isOn: Binding(
                        get: { store.activePayDay != nil },
                        set: { on in _ = store.setPayDay(on ? (store.activePayDay ?? 1) : nil) }
                    )) { FALabel(T("依發薪日劃分期間"), "fa-sliders") }
                    if let payDay = store.activePayDay {
                        Stepper(T("發薪日：每月 \(payDay) 日"), value: Binding(
                            get: { payDay },
                            set: { _ = store.setPayDay($0) }
                        ), in: 1...31)
                    }
                } header: {
                    Text(T("預算期間"))
                } footer: {
                    Text(T("關閉時以曆月計算。開啟後，期間從發薪日（含）起算，到下次發薪日前一天為止；29 到 31 日在短月會落在月底。"))
                }
                Section {
                    NavigationLink { MembershipView() } label: { FALabel(T("會員權益"), "fa-money-check-dollar") }
                    HStack {
                        FALabel(T("版本資訊"), "fa-circle-info")
                        Spacer()
                        Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                            .foregroundColor(.secondary)
                    }
                } header: {
                    Text(T("會員與關於"))
                } footer: {
                    Text(T("圖示：Font Awesome Free by Fonticons, Inc.（CC BY 4.0）。"))
                }
            }
            .navigationTitle(T("設定"))
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: dailyReminder) { apply($0) { dailyReminder = false } }
            .onChange(of: cardReminder) { apply($0) { cardReminder = false } }
        }
        .navigationViewStyle(.stack)
    }

    private func apply(_ on: Bool, revert: @escaping () -> Void) {
        guard on else { Reminders.refresh(dues: store.cardDues); return }
        Reminders.requestPermission { ok in
            if ok { Reminders.refresh(dues: store.cardDues) } else { revert() }
        }
    }
}
