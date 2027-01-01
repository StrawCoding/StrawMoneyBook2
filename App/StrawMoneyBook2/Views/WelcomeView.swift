import SwiftUI
import StrawCore

/// 首次啟動，依 SMB `WelcomePage.vue`：建立帳本 → 建立帳戶，之後接 `IntroView`。也可直接從備份恢復。
struct WelcomeView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.theme) private var theme
    @State private var step = 1
    @State private var ledgerName = T("個人")
    @State private var groupName = T("現金")
    @State private var accountName = T("錢包")
    @State private var currency = "TWD"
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
                .buttonStyle(PrimaryButtonStyle())
                .disabled(ledgerName.trimmingCharacters(in: .whitespaces).isEmpty)
            NavigationLink(T("從備份恢復")) { RestoreView() }
                .foregroundColor(theme.primary)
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
                    message = nil
                } else {
                    message = store.takeError()
                }
            }
            .buttonStyle(PrimaryButtonStyle())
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
struct WelcomeBadge: View {
    let icon: String
    @Environment(\.theme) private var theme

    var body: some View {
        Image(uiImage: FA.image(icon, side: 40))
            .renderingMode(.template)
            .foregroundColor(theme.onPrimary)
            .frame(width: 88, height: 88)
            .background(theme.primary)
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .accessibilityHidden(true)
    }
}

struct StepBar: View {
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

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundColor(theme.onPrimary)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(theme.primary)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
    }
}

/// Where the intro stands: the current page is the long one.
struct PageDots: View {
    let count: Int
    let current: Int
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 10) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == current ? theme.primary : theme.muted.opacity(0.35))
                    .frame(width: index == current ? 28 : 10, height: 10)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: current)
        .accessibilityElement()
    }
}

struct CapsuleButtonStyle: ButtonStyle {
    var wide = true
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundColor(theme.onPrimary)
            .padding(.horizontal, wide ? 0 : 36)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: 56)
            .background(Capsule().fill(theme.primary))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
    }
}
