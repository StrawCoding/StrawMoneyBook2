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
                Section("個人化") {
                    Picker("主題", selection: $themeID) {
                        ForEach(Theme.all) { Text($0.name).tag($0.id) }
                    }
                }
                Section("會員") {
                    NavigationLink("會員權益") { MembershipView() }
                }
                Section("記帳") {
                    NavigationLink("帳本") { LedgersView() }
                    NavigationLink("分類") { CategoriesView() }
                    NavigationLink("匯率") { RatesView() }
                    NavigationLink("附加項目") { AddonsView() }
                    NavigationLink("自動分類規則") { RulesView() }
                    NavigationLink("備份與匯入") { DataView() }
                    NavigationLink("帳本同步與共享") { CloudSyncView() }
                }
                Section("提醒與安全") {
                    Toggle("每日記帳提醒", isOn: $dailyReminder)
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
                    Toggle("信用卡繳款提醒", isOn: $cardReminder)
                    Toggle("開啟 App 需驗證", isOn: $appLock)
                }
                Section {
                    Toggle("依發薪日劃分期間", isOn: Binding(
                        get: { store.activePayDay != nil },
                        set: { on in _ = store.setPayDay(on ? (store.activePayDay ?? 1) : nil) }
                    ))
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
