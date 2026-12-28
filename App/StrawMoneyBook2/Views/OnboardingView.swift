import SwiftUI
import UniformTypeIdentifiers
import StrawCore

/// 歡迎畫面的「從備份恢復」：雲端、伺服器或檔案。
struct RestoreView: View {
    @EnvironmentObject private var store: BookStore
    @State private var picking = false
    @State private var message: String?

    var body: some View {
        ThemedForm {
            Section {
                NavigationLink("iCloud") { ICloudBackupView(restoreOnly: true) }
                NavigationLink("Google Drive") { GoogleDriveView(restoreOnly: true) }
                NavigationLink("WebDAV") { RemoteBackupView(kind: .webdav, restoreOnly: true) }
                NavigationLink("SFTP") { RemoteBackupView(kind: .sftp, restoreOnly: true) }
                Button(T("從檔案選取（StrawMB 或 SMB）")) { picking = true }
            }
            if let message { Text(message).themeColor(\.danger) }
        }
        .navigationTitle(T("從備份恢復"))
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: url)
                // Either a StrawMB full backup or an SMB JSON export.
                if !store.restore(data) {
                    store.clearError()
                    if store.importSMB(data) == nil { message = store.takeError() }
                    else { store.notice = T("備份還原成功") }
                }
            } catch {
                message = T("讀取失敗：\(L(error.localizedDescription))")
            }
        }
    }
}

/// 初始化（或恢復）之後：功能介紹 → 開啟備份 → 會員。後兩步都可以略過。
struct IntroView: View {
    let finish: () -> Void

    @EnvironmentObject private var membership: Membership
    @Environment(\.theme) private var theme
    @State private var page = 0

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                StepBar(count: 3, current: page)
                    .accessibilityLabel(T("第 \(page + 1) / \(3) 步"))
                    .padding(.top, 16)
                switch page {
                case 0: features
                case 1: BackupSetupView(next: afterBackup)
                default: paywall
                }
            }
            .background(theme.bg.ignoresSafeArea())
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
    }

    private var features: some View {
        VStack(spacing: 20) {
            Spacer()
            WelcomeBadge(icon: "fa-grip")
            Text(T("特色功能介紹")).font(.title2.bold()).foregroundColor(theme.text)
            Text(T("底部「功能」頁可以打開信用卡、訂閱、存錢筒、借貸、請款與證券。"))
                .foregroundColor(theme.muted).multilineTextAlignment(.center)
            Spacer()
            Button(T("下一步")) { page = 1 }.buttonStyle(PrimaryButtonStyle())
        }
        .padding(24)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
    }

    /// Members have nothing to buy.
    private func afterBackup() {
        if membership.isMember { finish() } else { page = 2 }
    }

    private var paywall: some View {
        VStack(spacing: 0) {
            MembershipView()
            Button(membership.isMember ? T("開始使用") : T("略過"), action: finish)
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
        }
    }
}

/// Turns automatic backup on for one destination, after a first backup has really worked.
private struct BackupSetupView: View {
    let next: () -> Void

    @EnvironmentObject private var store: BookStore
    @Environment(\.theme) private var theme
    @State private var busy = false
    @State private var message: String?
    /// Set when the destination already holds backups, which old-file cleanup would eat into.
    @State private var existing: BackupDestination?
    @State private var restoreFrom: BackupDestination?

    private var enabled: [BackupDestination] { BackupDestination.allCases.filter(\.autoEnabled) }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                WelcomeBadge(icon: "fa-database").padding(.top, 20)
                Text(T("開啟自動備份")).font(.title2.bold()).foregroundColor(theme.text)
                Text(T("換手機或刪掉 App 時，可以用備份恢復帳本。"))
                    .foregroundColor(theme.muted).multilineTextAlignment(.center)
                    .padding(.bottom, 8)
                choice(.icloud, "iCloud")
                choice(.google, "Google Drive")
                NavigationLink(T("WebDAV／SFTP 伺服器")) {
                    ThemedForm {
                        NavigationLink("WebDAV") { RemoteBackupView(kind: .webdav) }
                        NavigationLink("SFTP") { RemoteBackupView(kind: .sftp) }
                    }
                }
                .foregroundColor(theme.primary)
                .padding(.vertical, 8)
                if busy { ProgressView() }
                if let message {
                    Text(message).font(.footnote).foregroundColor(theme.danger).multilineTextAlignment(.center)
                }
                Button(enabled.isEmpty ? T("暫不開啟") : T("下一步"), action: next)
                    .foregroundColor(theme.primary)
                    .padding(.top, 12)
                    .disabled(busy)
                NavigationLink(isActive: Binding(get: { restoreFrom != nil }, set: { if !$0 { restoreFrom = nil } })) {
                    if restoreFrom == .google { GoogleDriveView(restoreOnly: true) }
                    else { ICloudBackupView(restoreOnly: true) }
                } label: { EmptyView() }
                .hidden()
            }
            .padding(24)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .confirmationDialog(T("這裡已經有備份"),
                            isPresented: Binding(get: { existing != nil }, set: { if !$0 { existing = nil } }),
                            titleVisibility: .visible, presenting: existing) { destination in
            Button(T("改為從備份恢復")) { restoreFrom = destination }
            Button(T("保留舊備份並開啟")) {
                run(destination) {
                    UserDefaults.standard.set(BackupFiles.defaultKeep, forKey: "auto.\(destination.rawValue).keep")
                    try await enable(destination)
                }
            }
            Button(T("取消"), role: .cancel) {}
        } message: { _ in Text(T("開啟後最多保留 \(BackupFiles.defaultKeep) 份，超過時刪除最舊的。")) }
    }

    private func choice(_ destination: BackupDestination, _ name: String) -> some View {
        let on = enabled.contains(destination)
        return Button(on ? T("\(name) 已開啟") : T("用 \(name) 備份")) {
            run(destination) {
                if destination == .google {
                    let drive = GoogleDrive()
                    if !drive.signedIn { try await drive.signIn() }
                }
                if try await destination.list().isEmpty { try await enable(destination) }
                else { existing = destination }
            }
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(busy || on)
    }

    private func enable(_ destination: BackupDestination) async throws {
        guard let data = store.backupData() else { throw RemoteError(T("匯出失敗")) }
        try await destination.upload(data)
        for key in ["enabled", "onChange"] {
            UserDefaults.standard.set(true, forKey: "auto.\(destination.rawValue).\(key)")
        }
    }

    private func run(_ destination: BackupDestination, _ work: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        message = nil
        Task {
            do { try await work() } catch {
                message = T("失敗：\(L(error.localizedDescription))")
                AppLog.shared.write("連線失敗 \(destination.rawValue)：\(error.localizedDescription)")
            }
            busy = false
        }
    }
}
