import SwiftUI

/// 設定：預算期間（曆月或發薪週期）。
struct SettingsView: View {
    @EnvironmentObject private var store: BookStore
    @AppStorage("theme") private var themeID = Theme.defaultID
    @AppStorage(Reminders.dailyKey) private var dailyReminder = false
    @AppStorage(Reminders.hourKey) private var hour = 21
    @AppStorage(Reminders.minuteKey) private var minute = 0
    @AppStorage(Reminders.cardKey) private var cardReminder = false
    @AppStorage(AppLock.key) private var appLock = false

    var body: some View {
        NavigationView {
            Form {
                Section("帳本與記帳") {
                    NavigationLink { LedgersView() } label: { FALabel("帳本管理", "fa-book") }
                    NavigationLink { CategoriesView() } label: { FALabel("分類管理", "fa-tags") }
                    NavigationLink { AddonsView() } label: { FALabel("附加項目", "fa-receipt") }
                    NavigationLink { RulesView() } label: { FALabel("自動分類規則", "fa-wand-magic-sparkles") }
                    NavigationLink { RatesView() } label: { FALabel("匯率", "fa-arrow-right-arrow-left") }
                }
                Section("資料與備份") {
                    NavigationLink { DataView() } label: { FALabel("資料管理與備份", "fa-database") }
                    NavigationLink { CloudSyncView() } label: { FALabel("帳本同步與共享", "fa-cloud-arrow-up") }
                }
                Section("介面與安全") {
                    Picker(selection: $themeID) {
                        ForEach(Theme.all) { Text($0.name).tag($0.id) }
                    } label: { FALabel("主題", "fa-palette") }
                    Toggle(isOn: $appLock) { FALabel("開啟 App 需驗證", "fa-shield-halved") }
                    Toggle(isOn: $dailyReminder) { FALabel("每日記帳提醒", "fa-calendar-days") }
                    if dailyReminder {
                        DatePicker("提醒時間", selection: Binding(
                            get: { Calendar.current.date(from: DateComponents(hour: hour, minute: minute)) ?? Date() },
                            set: {
                                let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                                hour = c.hour ?? 21
                                minute = c.minute ?? 0
                                Reminders.refresh(dues: store.cardDues)
                            }
                        ), displayedComponents: .hourAndMinute)
                    }
                    Toggle(isOn: $cardReminder) { FALabel("信用卡繳款提醒", "fa-credit-card") }
                }
                Section {
                    Toggle(isOn: Binding(
                        get: { store.activePayDay != nil },
                        set: { on in _ = store.setPayDay(on ? (store.activePayDay ?? 1) : nil) }
                    )) { FALabel("依發薪日劃分期間", "fa-sliders") }
                    if let payDay = store.activePayDay {
                        Stepper("發薪日：每月 \(payDay) 日", value: Binding(
                            get: { payDay },
                            set: { _ = store.setPayDay($0) }
                        ), in: 1...31)
                    }
                } header: {
                    Text("預算期間")
                } footer: {
                    Text("關閉時以曆月計算。開啟後，期間從發薪日（含）起算，到下次發薪日前一天為止；29 到 31 日在短月會落在月底。")
                }
                Section {
                    NavigationLink { MembershipView() } label: { FALabel("會員權益", "fa-money-check-dollar") }
                    HStack {
                        FALabel("版本資訊", "fa-circle-info")
                        Spacer()
                        Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                            .foregroundColor(.secondary)
                    }
                } header: {
                    Text("會員與關於")
                } footer: {
                    Text("圖示：Font Awesome Free by Fonticons, Inc.（CC BY 4.0）。")
                }
            }
            .navigationTitle("設定")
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
