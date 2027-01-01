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

/// 初始化（或恢復）之後：三頁功能介紹 → 開啟備份 → 準備就緒 → 會員。備份與會員都可以略過。
struct IntroView: View {
    let finish: () -> Void

    @EnvironmentObject private var membership: Membership
    @Environment(\.theme) private var theme
    @State private var page = 0
    @State private var buying = false

    private struct Feature: Identifiable {
        let icon: String
        let color: UInt32
        let title: String
        let detail: String
        var id: String { title }
    }

    private var pages: [(title: String, subtitle: String, features: [Feature])] {
        [
            ("StrawMB", T("記帳、資產、統計與預算"), [
                Feature(icon: "fa-keyboard", color: 0x4C9AFF, title: T("快速記帳"), detail: T("計算機、文字與 AI 記帳")),
                Feature(icon: "fa-building-columns", color: 0xFFB454, title: T("資產管理"), detail: T("帳戶、信用卡與證券")),
                Feature(icon: "fa-chart-pie", color: 0xD465E8, title: T("統計分析"), detail: T("收支圖表與 PDF 匯出")),
                Feature(icon: "fa-sack-dollar", color: 0x5FD08A, title: T("預算規劃"), detail: T("日均額度與發薪週期")),
            ]),
            (T("自動帶入"), T("銀行、發票與電子票證（會員功能）"), [
                Feature(icon: "fa-money-bill-transfer", color: 0x4C9AFF, title: T("銀行同步"), detail: T("開啟 App 時抓取新明細")),
                Feature(icon: "fa-file-invoice", color: 0xFFB454, title: T("電子發票"), detail: T("載具發票與銀行扣款併成一筆")),
                Feature(icon: "fa-ticket", color: 0x5FD08A, title: T("電子票證"), detail: T("悠遊卡、一卡通與 icash")),
                Feature(icon: "fa-wand-magic-sparkles", color: 0xD465E8, title: T("自動分類"), detail: T("在手機上學習你的記帳習慣")),
            ]),
            (T("不只記帳"), T("共享、備份、個人化"), [
                Feature(icon: "fa-users", color: 0x8B8CF8, title: T("共同帳本"), detail: T("和家人或夥伴一起記帳")),
                Feature(icon: "fa-grip", color: 0xFFB454, title: T("桌面小工具"), detail: T("快速查看與記一筆")),
                Feature(icon: "fa-cloud-arrow-up", color: 0xFF6B6B, title: T("自動備份"), detail: T("iCloud、Google Drive 或伺服器")),
                Feature(icon: "fa-palette", color: 0xD465E8, title: T("個人化設定"), detail: T("主題與字型隨喜好調整")),
            ]),
        ]
    }

    /// The feature pages, the backup step and the last page.
    private var count: Int { pages.count + 2 }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                if buying {
                    MembershipView(close: finish)
                } else {
                    if page < pages.count { features(pages[page]) }
                    else if page == pages.count { BackupSetupView(next: { page += 1 }) }
                    else { ready }
                    PageDots(count: count, current: page)
                        .accessibilityLabel(T("第 \(page + 1) / \(count) 步"))
                        .padding(.vertical, 16)
                    controls
                        .padding(.bottom, 24)
                }
            }
            .background(theme.bg.ignoresSafeArea())
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
        // Bought on the way: there is nothing left to show.
        .onChange(of: membership.isMember) { member in if member && buying { finish() } }
    }

    @ViewBuilder private var controls: some View {
        if page < pages.count {
            Button { page += 1 } label: { Image(systemName: "arrow.right").frame(width: 72) }
                .buttonStyle(CapsuleButtonStyle(wide: false))
                .accessibilityLabel(T("下一步"))
        } else if page > pages.count {
            Button(membership.trialEligible && !membership.isMember ? T("開始免費試用") : T("開始使用")) {
                if membership.isMember { finish() } else { buying = true }
            }
            .buttonStyle(CapsuleButtonStyle(wide: false))
            .accessibilityIdentifier("intro-start")
        }
    }

    private func features(_ content: (title: String, subtitle: String, features: [Feature])) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(content.title).font(.largeTitle.bold()).foregroundColor(theme.text)
                    Text(content.subtitle).font(.title3).foregroundColor(theme.muted)
                }
                .padding(.horizontal, 16)
                .padding(.top, 40)
                .padding(.bottom, 12)
                ForEach(content.features) { feature in
                    HStack(spacing: 16) {
                        Image(uiImage: FA.image(feature.icon, side: 24))
                            .renderingMode(.template)
                            .foregroundColor(Color(hex: feature.color))
                            .frame(width: 52, height: 52)
                            .background(Circle().fill(Color(hex: feature.color).opacity(0.18)))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(feature.title).font(.headline).foregroundColor(theme.text)
                            Text(feature.detail).font(.subheadline).foregroundColor(theme.muted)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 22).fill(theme.card))
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
    }

    private var ready: some View {
        VStack(spacing: 20) {
            Spacer()
            ZStack {
                Circle().fill(theme.primary.opacity(0.08)).frame(width: 220, height: 220)
                Circle().fill(theme.primary.opacity(0.16)).frame(width: 156, height: 156)
                Circle().fill(theme.primary).frame(width: 90, height: 90)
                Image(systemName: "checkmark").font(.system(size: 40, weight: .bold)).foregroundColor(theme.onPrimary)
            }
            .accessibilityHidden(true)
            Text(T("準備就緒")).font(.largeTitle.bold()).foregroundColor(theme.text)
            Text(T("從第一筆記錄開始")).font(.title3).foregroundColor(theme.muted)
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity)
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
