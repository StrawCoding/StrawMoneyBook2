import SwiftUI
import StrawCore

/// SMB `nav-items.js`：首頁／分析／資產／功能／設定。
struct RootTabs: View {
    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("首頁", systemImage: "house.fill") }
            AnalysisView()
                .tabItem { Label("分析", systemImage: "chart.pie.fill") }
            AccountsView()
                .tabItem { Label("資產", systemImage: "wallet.pass.fill") }
            FeaturesView()
                .tabItem { Label("功能", systemImage: "square.grid.2x2.fill") }
            SettingsView()
                .tabItem { Label("設定", systemImage: "gearshape.fill") }
        }
    }
}

/// SMB `FeatureListPage.vue`: ported modules open, the rest are listed as missing.
struct FeaturesView: View {
    @State private var showingBudget = false
    @State private var showingCalendar = false
    @State private var showingSearch = false
    private let missing = ["信用卡", "訂閱", "借貸", "報銷", "請款單", "存錢筒", "證券", "AI 記帳", "電子發票"]

    var body: some View {
        NavigationView {
            List {
                Section {
                    Button { showingBudget = true } label: { Label("預算", systemImage: "chart.bar.fill") }
                        .sheet(isPresented: $showingBudget) { BudgetView() }
                    Button { showingCalendar = true } label: { Label("交易日曆", systemImage: "calendar") }
                        .sheet(isPresented: $showingCalendar) { CalendarView() }
                    Button { showingSearch = true } label: { Label("搜尋交易", systemImage: "magnifyingglass") }
                        .sheet(isPresented: $showingSearch) { SearchView() }
                }
                Section("尚未移植") {
                    ForEach(missing, id: \.self) { Text($0).foregroundColor(.secondary) }
                }
            }
            .navigationTitle("功能")
        }
        .navigationViewStyle(.stack)
    }
}
