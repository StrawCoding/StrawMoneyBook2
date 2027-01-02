import SwiftUI
import StrawCore

/// SMB `nav-items.js`：首頁／分析／資產／功能／設定。
struct RootTabs: View {
    @State private var tab: Int
    @State private var adding = false
    @ObservedObject private var audit = AuditInbox.shared

    init(tab: Int = 0) { _tab = State(initialValue: tab) }
    @ObservedObject private var sync = BackgroundSync.shared
    @EnvironmentObject private var store: BookStore
    @EnvironmentObject private var membership: Membership
    @EnvironmentObject private var cloud: CloudSync

    var body: some View {
        TabView(selection: $tab) {
            HomeView()
                .tabItem { Label { Text(T("首頁")) } icon: { Image(uiImage: FA.image("fa-house", side: 22)) } }
                .tag(0)
            AnalysisView()
                .tabItem { Label { Text(T("分析")) } icon: { Image(uiImage: FA.image("fa-chart-pie", side: 22)) } }
                .tag(1)
            AccountsView()
                .tabItem { Label { Text(T("資產")) } icon: { Image(uiImage: FA.image("fa-wallet", side: 22)) } }
                .tag(2)
            FeaturesView()
                .tabItem { Label { Text(T("功能")) } icon: { Image(uiImage: FA.image("fa-grip", side: 22)) } }
                .tag(3)
            SettingsView()
                .tabItem { Label { Text(T("設定")) } icon: { Image(uiImage: FA.image("fa-gear", side: 22)) } }
                .tag(4)
        }
        .overlay(SyncIndicator(), alignment: .bottom)
        .onReceive(NotificationCenter.default.publisher(for: .goHome)) { _ in tab = 0 }
        // The widget's 記一筆.
        .onOpenURL { url in
            guard url.scheme == "strawmb2", url.host == "add" else { return }
            tab = 0
            // A sheet on its way out has to be gone before the next one can open.
            DispatchQueue.main.asyncAfter(deadline: .now() + (ErrorAlert.sheetIsUp ? 0.6 : 0)) { adding = true }
        }
        .sheet(isPresented: $adding) { EntryView() }
        .background(EmptyView().sheet(item: $audit.link) { AuditReviewView(link: $0.text) })
        .background(EmptyView().sheet(item: $sync.opening) {
            SyncScreen(source: $0).environmentObject(store).environmentObject(membership).environmentObject(cloud)
        })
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
    @State private var showingReimbursements = false
    @State private var showingSecurities = false
    @State private var showingTextEntry = false
    var body: some View {
        NavigationView {
            ThemedList {
                Section(T("一般功能")) {
                    Group {
                    Button { showingBudget = true } label: { FALabel(T("預算"), "fa-chart-pie") }
                        .sheet(isPresented: $showingBudget) { BudgetView() }
                    Button { showingCalendar = true } label: { FALabel(T("交易日曆"), "fa-calendar") }
                        .sheet(isPresented: $showingCalendar) { CalendarView() }
                    Button { showingSearch = true } label: { FALabel(T("搜尋交易"), "fa-magnifying-glass") }
                        .sheet(isPresented: $showingSearch) { SearchView() }
                    Button { showingLoans = true } label: { FALabel(T("借貸"), "fa-hand-holding-dollar") }
                        .sheet(isPresented: $showingLoans) { LoansView() }
                    Button { showingReimbursements = true } label: { FALabel(T("報銷"), "fa-receipt") }
                        .sheet(isPresented: $showingReimbursements) { ReimbursementView() }
                    Button { showingClaims = true } label: { FALabel(T("請款單"), "fa-file-invoice-dollar") }
                        .sheet(isPresented: $showingClaims) { ClaimsView() }
                    Button { showingJars = true } label: { FALabel(T("存錢筒"), "fa-piggy-bank") }
                        .sheet(isPresented: $showingJars) { JarsView() }
                    }
                    Group {
                    Button { showingSecurities = true } label: { FALabel(T("證券"), "fa-chart-line") }
                        .sheet(isPresented: $showingSecurities) { SecuritiesView() }
                    Button { showingCards = true } label: { FALabel(T("信用卡"), "fa-credit-card") }
                        .sheet(isPresented: $showingCards) { CardsView() }
                    Button { showingSubscriptions = true } label: { FALabel(T("訂閱追蹤"), "fa-clock-rotate-left") }
                        .sheet(isPresented: $showingSubscriptions) { SubscriptionsView() }
                    Button { showingTextEntry = true } label: { FALabel(T("AI 記帳"), "fa-wand-magic-sparkles") }
                        .sheet(isPresented: $showingTextEntry) { TextEntryView() }
                    }
                }
                Section(T("進階功能")) {
                    NavigationLink { SyncHubView() } label: { FALabel(T("同步與匯入"), "fa-building-columns") }
                    NavigationLink { CloudSyncView() } label: { FALabel(T("帳本同步與共享"), "fa-users") }
                    NavigationLink { AIAuditView() } label: { FALabel(T("AI 查帳"), "fa-wand-magic-sparkles") }
                    NavigationLink { DataView() } label: { FALabel(T("備份與匯入"), "fa-cloud-arrow-up") }
                }
            }
            .navigationTitle(T("功能"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(.stack)
    }
}
