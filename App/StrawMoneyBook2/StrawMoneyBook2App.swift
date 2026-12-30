import SwiftUI
import UserNotifications

@main
struct StrawMoneyBook2App: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var inbox = ShareInbox.shared
    @StateObject private var store = BookStore()
    @StateObject private var lock = AppLock()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppLanguage.key) private var language = AppLanguage.system.rawValue

    init() {
        AppLog.shared.start()
        // Number pads have no return key; dragging the page puts them away.
        UIScrollView.appearance().keyboardDismissMode = .onDrag
        let defaults = UserDefaults.standard
        guard let address = defaults.string(forKey: "remote.address"), !address.isEmpty else { return }
        let kind = defaults.string(forKey: "remote.kind") == "SFTP" ? "sftp" : "webdav"
        for key in ["address", "port", "user", "folder"] {
            if let value = defaults.string(forKey: "remote.\(key)") { defaults.set(value, forKey: "remote.\(kind).\(key)") }
        }
        defaults.removeObject(forKey: "remote.address")
    }
    @AppStorage("theme") private var themeID = Theme.defaultID
    @AppStorage(ThemeCustom.key) private var themeCustom = ""
    @AppStorage("intro.pending") private var introPending = false
    var body: some Scene {
        WindowGroup {
            Group {
                if let failure = store.loadFailure {
                    LoadFailureView(message: failure)
                } else if lock.locked {
                    VStack(spacing: 16) {
                        Image(systemName: "lock.fill").font(.largeTitle)
                        Button(T("解鎖")) { lock.unlock() }
                    }
                    .themedPage()
                    .onAppear { if scenePhase == .active { lock.unlock() } }
                } else if store.needsSetup {
                    // Set up front: restoring a backup leaves this screen without a callback.
                    WelcomeView()
                        // A new install keeps nothing of an earlier one's logins.
                        .onAppear {
                            introPending = true
                            LoginVault.deleteAll()
                        }
                } else if introPending {
                    IntroView { introPending = false }
                } else {
                    tabs
                }
            }
            // Here rather than on the tabs: the link may arrive while the app is locked.
            .onOpenURL { url in
                guard url.scheme == "strawmb2", url.host == "audit" else { return }
                // A second sheet cannot open over one that is already up.
                if ErrorAlert.sheetIsUp {
                    ErrorAlert.show(T("請先關閉目前的畫面，再點一次連結，或到「功能 → AI 查帳」貼上。"))
                } else {
                    AuditInbox.shared.link = AuditInbox.Link(text: url.absoluteString)
                }
            }
            .alert(store.notice ?? "", isPresented: Binding(
                get: { store.notice != nil },
                set: { if !$0 { store.notice = nil } }
            )) {
                Button(T("好"), role: .cancel) {}
            }
            // A new language rebuilds every screen.
            .id(language)
            .environment(\.locale, AppLanguage.locale)
            .environmentObject(store)
            .environmentObject(store.membership)
            .environmentObject(store.cloud)
            .task(id: inbox.metadata) {
                guard let metadata = inbox.metadata else { return }
                await store.membership.refresh()
                await store.cloud.accept(metadata)
                inbox.metadata = nil
            }
            // Push local edits a few seconds after they settle.
            .onReceive(store.$book.dropFirst().debounce(for: .seconds(5), scheduler: RunLoop.main)) { _ in
                Task {
                    store.updateWidget()
                    await store.cloud.sync()
                    await BackupDestination.runDue(store: store, changed: true)
                }
            }
            .modifier(ThemeModifier(theme: Theme.resolve(themeID, custom: themeCustom),
                                    font: ThemeCustom(themeCustom).font))
            .task { await store.syncRates() }
            .task { store.updateWidget() }
            .onAppear {
                AppLog.shared.setActive(true)
                UNUserNotificationCenter.current().delegate = NoticePresenter.shared
            }
            .onChange(of: scenePhase) { phase in
                if phase != .inactive { AppLog.shared.setActive(phase == .active) }
                // A half-run sign-in is not picked up again later.
                if phase == .background { BackgroundSync.shared.cancel() }
                if phase == .active {
                    store.refreshToday()
                    Task {
                        await store.membership.refresh()
                        await store.cloud.sync()
                        await store.syncRates()
                        await BackupDestination.runDue(store: store, changed: false)
                    }
                    lock.unlock()
                } else if phase == .background {
                    store.updateWidget()
                    Reminders.refresh(dues: store.cardDues)
                    lock.lockIfEnabled()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
                .receive(on: RunLoop.main)) { _ in
                store.refreshToday()
                Task { await store.membership.refresh() }
            }
        }
    }

    private func startAutoSync() async {
        await store.membership.refresh()
        BackgroundSync.shared.start(AutoSync.due(member: store.membership.isMember), store: store)
    }

    private var tabs: some View {
        RootTabs()
            .task { await startAutoSync() }
            .onReceive(store.membership.$isMember.removeDuplicates().dropFirst()) { member in
                if member { Task { await store.cloud.sync() } }
            }
            .onChange(of: scenePhase) { if $0 == .active { Task { await startAutoSync() } } }
            .onChange(of: store.lastError) { message in
                // Callers that show the error in place have cleared it before this runs.
                guard let message else { return }
                store.clearError()
                ErrorAlert.show(message)
            }
    }
}

/// Presented on whatever is on top: a SwiftUI alert on the root cannot appear over a sheet.
@MainActor
private enum ErrorAlert {
    static var sheetIsUp: Bool {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        return windows.first(where: \.isKeyWindow)?.rootViewController?.presentedViewController != nil
    }

    static func show(_ message: String) {
        // Leaves time for a confirmation dialog that is still closing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            var top = windows.first(where: \.isKeyWindow)?.rootViewController
            while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
            let alert = UIAlertController(title: T("錯誤"), message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: T("好"), style: .default))
            top?.present(alert, animated: true)
        }
    }
}

/// Shown instead of the app when the existing ledger cannot be loaded. The file is left as it is.
private struct LoadFailureView: View {
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            Text(T("無法開啟帳本")).font(.title2.bold())
            Text(message)
            Text(T("原始帳本檔沒有被修改。請先不要刪除 App，更新版本後再試一次。"))
                .themeColor(\.muted)
        }
        .multilineTextAlignment(.center)
        .padding()
        .themedPage()
    }
}
