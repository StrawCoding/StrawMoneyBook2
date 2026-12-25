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
    @State private var showingCards = false
    @State private var showingSubscriptions = false
    @State private var showingJars = false
    @State private var showingLoans = false
    @State private var showingClaims = false
    @State private var showingSecurities = false
    @State private var showingTextEntry = false
    private let missing = ["電子發票（需財政部 API 金鑰）", "雲端同步與共享帳本"]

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
                Section {
                    Button { showingCards = true } label: { Label("信用卡", systemImage: "creditcard.fill") }
                        .sheet(isPresented: $showingCards) { CardsView() }
                    Button { showingSubscriptions = true } label: { Label("訂閱追蹤", systemImage: "repeat") }
                        .sheet(isPresented: $showingSubscriptions) { SubscriptionsView() }
                    Button { showingJars = true } label: { Label("存錢筒", systemImage: "archivebox.fill") }
                        .sheet(isPresented: $showingJars) { JarsView() }
                    Button { showingLoans = true } label: { Label("借貸", systemImage: "person.2.fill") }
                        .sheet(isPresented: $showingLoans) { LoansView() }
                    Button { showingClaims = true } label: { Label("報銷與請款單", systemImage: "doc.text.fill") }
                        .sheet(isPresented: $showingClaims) { ClaimsView() }
                    Button { showingSecurities = true } label: { Label("證券", systemImage: "chart.line.uptrend.xyaxis") }
                        .sheet(isPresented: $showingSecurities) { SecuritiesView() }
                    Button { showingTextEntry = true } label: { Label("AI 記帳", systemImage: "text.bubble.fill") }
                        .sheet(isPresented: $showingTextEntry) { TextEntryView() }
                }
                Section("尚未移植") {
                    ForEach(missing, id: \.self) { Text($0).foregroundColor(.secondary) }
                }
            }
            .navigationTitle("功能")
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(.stack)
    }
}
