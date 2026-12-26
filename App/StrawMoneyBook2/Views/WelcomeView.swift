import SwiftUI
import UniformTypeIdentifiers
import StrawCore

/// 首次啟動，依 SMB `WelcomePage.vue`：建立帳本 → 建立帳戶 → 功能導覽。
struct WelcomeView: View {
    let finish: () -> Void

    @EnvironmentObject private var store: BookStore
    @Environment(\.theme) private var theme
    @State private var step = 1
    @State private var ledgerName = T("個人")
    @State private var groupName = T("現金")
    @State private var accountName = T("錢包")
    @State private var currency = "TWD"
    @State private var restoring = false
    @State private var message: String?

    @AppStorage(AppLanguage.key) private var language = AppLanguage.system.rawValue

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Text(T("步驟 \(step) / 2")).font(.caption).foregroundColor(theme.muted)
                    Text(T("兩個步驟完成初始化：建立帳本、建立帳戶。"))
                }
                if step == 1 {
                    Section {
                        Picker(T("語言"), selection: $language) {
                            ForEach(AppLanguage.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                        }
                    }
                    Section(T("帳本名稱")) {
                        TextField(T("請輸入帳本名稱"), text: $ledgerName)
                        Button(T("下一步")) { step = 2; message = nil }
                            .disabled(ledgerName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    Section {
                        Button(T("恢復備份")) { restoring = true }
                    } footer: {
                        Text(T("選擇 StrawMB 或 SMB 的備份檔（可從 iCloud Drive 或 Google Drive 選取）。"))
                    }
                } else {
                    Section(T("第一個帳戶")) {
                        TextField(T("群組名稱（例如：現金 / 銀行）"), text: $groupName)
                        TextField(T("帳戶名稱（例如：錢包）"), text: $accountName)
                        Picker(T("帳戶幣別"), selection: $currency) {
                            ForEach(["TWD", "USD", "JPY", "CNY", "HKD", "EUR"], id: \.self) { Text($0).tag($0) }
                        }
                    }
                    Section {
                        Button(T("開始使用")) {
                            if store.completeSetup(ledger: ledgerName, group: groupName, account: accountName,
                                                   currency: currency) {
                                finish()
                            } else {
                                message = store.takeError()
                            }
                        }
                        .disabled(accountName.trimmingCharacters(in: .whitespaces).isEmpty)
                        Button(T("上一步")) { step = 1 }
                    }
                }
                if let message { Section { Text(message).foregroundColor(.red) } }
            }
            .navigationTitle(T("歡迎使用 StrawMB"))
            .fileImporter(isPresented: $restoring, allowedContentTypes: [.json]) { result in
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
        .navigationViewStyle(.stack)
    }
}

/// 初始化後的功能導覽（SMB `PostSetupIntroPage.vue`）。
struct IntroView: View {
    let finish: () -> Void

    @State private var page = 0

    private let slides: [(icon: String, title: String, text: String)] = [
        ("square.grid.2x2.fill", T("特色功能介紹"),
         T("底部「功能」頁可以打開信用卡、訂閱、存錢罐、借貸、請款與證券。")),
        ("externaldrive.fill", T("備份你的帳本"),
         T("設定 →「備份與匯入」可匯出到 iCloud Drive、Google Drive，或備份到 WebDAV／SFTP。也能匯入 SMB 的備份。")),
        ("star.fill", T("會員權益"),
         T("免費版有帳本、帳戶等數量限制。設定 →「會員權益」可訂閱（首次 3 天免費）或購買永久會員。")),
    ]

    var body: some View {
        VStack(spacing: 20) {
            Text(T("第 \(page + 1) / \(slides.count) 步")).font(.caption).foregroundColor(.secondary)
            Spacer()
            Image(systemName: slides[page].icon).font(.system(size: 56)).foregroundColor(.accentColor)
            Text(slides[page].title).font(.title2.bold())
            Text(slides[page].text).multilineTextAlignment(.center)
            Spacer()
            Button(page == slides.count - 1 ? T("完成並進入首頁") : T("下一步")) {
                if page == slides.count - 1 { finish() } else { page += 1 }
            }
            .buttonStyle(.borderedProminent)
            HStack {
                Button(T("上一步")) { page -= 1 }.disabled(page == 0)
                Spacer()
                Button(T("先開始使用"), action: finish)
            }
        }
        .padding(24)
    }
}
