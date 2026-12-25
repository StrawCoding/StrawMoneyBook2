import SwiftUI

@main
struct StrawMoneyBook2App: App {
    @StateObject private var store = BookStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if let failure = store.loadFailure {
                    LoadFailureView(message: failure)
                } else {
                    tabs
                }
            }
            .environmentObject(store)
            .onChange(of: scenePhase) { phase in
                if phase == .active { store.refreshToday() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
                .receive(on: RunLoop.main)) { _ in
                store.refreshToday()
            }
        }
    }

    private var tabs: some View {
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
        .alert("錯誤", isPresented: Binding(
            get: { store.lastError != nil },
            set: { if !$0 { store.clearError() } }
        )) {
            Button("好") { store.clearError() }
        } message: {
            Text(store.lastError ?? "")
        }
    }
}

/// Shown instead of the app when the existing ledger cannot be loaded. The file is left as it is.
private struct LoadFailureView: View {
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            Text("無法開啟帳本").font(.title2.bold())
            Text(message)
            Text("原始帳本檔沒有被修改。請先不要刪除 App，更新版本後再試一次。")
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding()
    }
}
