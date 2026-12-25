import SwiftUI

@main
struct StrawMoneyBook2App: App {
    @StateObject private var store = BookStore()

    var body: some Scene {
        WindowGroup {
            TabView {
                HomeView()
                    .tabItem { Label("首頁", systemImage: "house") }
                AccountsView()
                    .tabItem { Label("帳戶", systemImage: "creditcard") }
                CategoriesView()
                    .tabItem { Label("分類", systemImage: "tag") }
                SettingsView()
                    .tabItem { Label("設定", systemImage: "gearshape") }
            }
            .environmentObject(store)
        }
    }
}
