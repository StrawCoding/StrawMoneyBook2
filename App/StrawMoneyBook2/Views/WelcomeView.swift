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
            ScrollView {
                VStack(spacing: 20) {
                    WelcomeBadge(icon: "fa-wallet")
                        .padding(.top, 28)
                    VStack(spacing: 8) {
                        Text(T("歡迎使用 StrawMB")).font(.title.bold()).foregroundColor(theme.text)
                        Text(T("兩個步驟完成初始化：建立帳本、建立帳戶。"))
                            .font(.subheadline).foregroundColor(theme.muted)
                            .multilineTextAlignment(.center)
                    }
                    StepBar(count: 2, current: step - 1)
                        .accessibilityLabel(T("步驟 \(step) / 2"))
                    if step == 1 { ledgerStep } else { accountStep }
                    if let message {
                        Text(message).font(.footnote).foregroundColor(theme.danger)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
            .background(theme.bg.ignoresSafeArea())
            .navigationBarHidden(true)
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

    private var ledgerStep: some View {
        VStack(spacing: 16) {
            card {
                field(T("帳本名稱"), T("請輸入帳本名稱"), $ledgerName)
                Divider()
                HStack {
                    Text(T("語言")).foregroundColor(theme.text)
                    Spacer()
                    Picker(T("語言"), selection: $language) {
                        ForEach(AppLanguage.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                    }
                    .pickerStyle(.menu)
                }
            }
            Button(T("下一步")) { step = 2; message = nil }
                .buttonStyle(WelcomeButtonStyle())
                .disabled(ledgerName.trimmingCharacters(in: .whitespaces).isEmpty)
            VStack(spacing: 4) {
                Button(T("恢復備份")) { restoring = true }.foregroundColor(theme.primary)
                Text(T("選擇 StrawMB 或 SMB 的備份檔（可從 iCloud Drive 或 Google Drive 選取）。"))
                    .font(.caption).foregroundColor(theme.muted)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 8)
        }
    }

    private var accountStep: some View {
        VStack(spacing: 16) {
            card {
                field(T("群組"), T("群組名稱（例如：現金 / 銀行）"), $groupName)
                Divider()
                field(T("第一個帳戶"), T("帳戶名稱（例如：錢包）"), $accountName)
                Divider()
                HStack {
                    Text(T("帳戶幣別")).foregroundColor(theme.text)
                    Spacer()
                    Picker(T("帳戶幣別"), selection: $currency) {
                        ForEach(["TWD", "USD", "JPY", "CNY", "HKD", "EUR"], id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.menu)
                }
            }
            Button(T("開始使用")) {
                if store.completeSetup(ledger: ledgerName, group: groupName, account: accountName,
                                       currency: currency) {
                    finish()
                } else {
                    message = store.takeError()
                }
            }
            .buttonStyle(WelcomeButtonStyle())
            .disabled(accountName.trimmingCharacters(in: .whitespaces).isEmpty)
            Button(T("上一步")) { step = 1 }.foregroundColor(theme.primary)
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .padding(16)
            .background(theme.card)
            .clipShape(RoundedRectangle(cornerRadius: theme.radius))
    }

    private func field(_ title: String, _ placeholder: String, _ value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundColor(theme.muted)
            TextField(placeholder, text: value).foregroundColor(theme.text)
        }
    }
}

/// The square mark above the welcome and intro titles.
private struct WelcomeBadge: View {
    let icon: String
    @Environment(\.theme) private var theme

    var body: some View {
        Image(uiImage: FA.image(icon, side: 40))
            .renderingMode(.template)
            .foregroundColor(theme.dark ? theme.bg : .white)
            .frame(width: 88, height: 88)
            .background(theme.primary)
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .accessibilityHidden(true)
    }
}

private struct StepBar: View {
    let count: Int
    let current: Int
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index <= current ? theme.primary : theme.muted.opacity(0.3))
                    .frame(width: 32, height: 4)
            }
        }
        .accessibilityElement()
    }
}

private struct WelcomeButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundColor(theme.dark ? theme.bg : .white)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(theme.primary)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
    }
}

/// 初始化後的功能導覽（SMB `PostSetupIntroPage.vue`）。
struct IntroView: View {
    let finish: () -> Void

    @State private var page = 0
    @Environment(\.theme) private var theme

    private let slides: [(icon: String, title: String, text: String)] = [
        ("fa-grip", T("特色功能介紹"),
         T("底部「功能」頁可以打開信用卡、訂閱、存錢罐、借貸、請款與證券。")),
        ("fa-database", T("備份你的帳本"),
         T("設定 →「備份與匯入」可匯出到 iCloud Drive、Google Drive，或備份到 WebDAV／SFTP。也能匯入 SMB 的備份。")),
        ("fa-money-check-dollar", T("會員權益"),
         T("免費版有帳本、帳戶等數量限制。設定 →「會員權益」可訂閱（首次 3 天免費）或購買永久會員。")),
    ]

    var body: some View {
        VStack(spacing: 20) {
            StepBar(count: slides.count, current: page)
                .accessibilityLabel(T("第 \(page + 1) / \(slides.count) 步"))
            Spacer()
            WelcomeBadge(icon: slides[page].icon)
            Text(slides[page].title).font(.title2.bold()).foregroundColor(theme.text)
            Text(slides[page].text).foregroundColor(theme.muted).multilineTextAlignment(.center)
            Spacer()
            Button(page == slides.count - 1 ? T("完成並進入首頁") : T("下一步")) {
                if page == slides.count - 1 { finish() } else { page += 1 }
            }
            .buttonStyle(WelcomeButtonStyle())
            HStack {
                Button(T("上一步")) { page -= 1 }.opacity(page == 0 ? 0 : 1).disabled(page == 0)
                Spacer()
                Button(T("先開始使用"), action: finish)
            }
            .foregroundColor(theme.primary)
        }
        .padding(24)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
        .background(theme.bg.ignoresSafeArea())
    }
}
