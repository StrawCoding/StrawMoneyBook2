import SwiftUI
import StrawCore

/// SMB `nav-items.js`：首頁／分析／資產／功能／設定。
struct RootTabs: View {
    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("首頁", systemImage: "house.fill") }
            NotPortedView(title: "分析", items: ["收支分析圖表", "分類明細", "PDF 報表"])
                .tabItem { Label("分析", systemImage: "chart.pie.fill") }
            AccountsView()
                .tabItem { Label("資產", systemImage: "wallet.pass.fill") }
            NotPortedView(title: "功能", items: ["預算", "日曆", "搜尋交易", "信用卡", "訂閱", "借貸", "報銷",
                                                "請款單", "存錢筒", "證券", "AI 記帳", "電子發票"])
                .tabItem { Label("功能", systemImage: "square.grid.2x2.fill") }
            SettingsView()
                .tabItem { Label("設定", systemImage: "gearshape.fill") }
        }
    }
}

/// Honest placeholder: lists what SMB has on this tab that SMB2 does not have yet.
struct NotPortedView: View {
    let title: String
    let items: [String]

    var body: some View {
        NavigationView {
            List {
                Section("尚未移植") {
                    ForEach(items, id: \.self) { Text($0).foregroundColor(.secondary) }
                }
            }
            .navigationTitle(title)
        }
        .navigationViewStyle(.stack)
    }
}
