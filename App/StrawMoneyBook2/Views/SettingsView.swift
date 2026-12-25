import SwiftUI

/// 設定：預算期間（曆月或發薪週期）。
struct SettingsView: View {
    @EnvironmentObject private var store: BookStore
    @AppStorage("theme") private var themeID = Theme.defaultID

    var body: some View {
        NavigationView {
            Form {
                Section("個人化") {
                    Picker("主題", selection: $themeID) {
                        ForEach(Theme.all) { Text($0.name).tag($0.id) }
                    }
                }
                Section("記帳") {
                    NavigationLink("分類") { CategoriesView() }
                    NavigationLink("備份與匯入") { DataView() }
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
        }
        .navigationViewStyle(.stack)
    }
}
