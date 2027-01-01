import SwiftUI
import StrawCore

/// 會員權益（SMB `SettingsMembershipBenefitsPage.vue`）：上半介紹與對比，下半固定的購買區。
struct MembershipView: View {
    /// Set where it is shown on its own: draws the top bar with a close button.
    var close: (() -> Void)? = nil

    @EnvironmentObject private var membership: Membership
    @Environment(\.theme) private var theme
    @State private var selected: String?

    /// Name, what the free plan gets, what members get.
    private let comparison: [(String, String, String)] = [
        (T("帳本同步與共同帳本"), T("不可使用"), T("可使用")),
        (T("銀行同步（華南銀行）"), T("不可使用"), T("可使用")),
        (T("電子發票載具同步"), T("不可使用"), T("可使用")),
        (T("多帳本"), T("最多 1 個"), T("無限制")),
        (T("AI 記帳每日次數"), T("每天 5 次"), T("無限制")),
        (T("帳戶數"), T("最多 3 個"), T("無限制")),
        (T("存錢筒數"), T("最多 1 個"), T("無限制")),
        (T("借貸筆數"), T("最多 5 筆"), T("無限制")),
        (T("報銷筆數"), T("最多 5 筆"), T("無限制")),
        (T("請款單"), T("最多 5 張"), T("無限制")),
        (T("訂閱項目"), T("最多 1 個"), T("無限制")),
    ]

    private static let icons: [(String, UInt32)] = [
        ("fa-building-columns", 0x4C9AFF), ("fa-file-invoice", 0xFFB454), ("fa-ticket", 0x5FD08A),
        ("fa-users", 0x8B8CF8), ("fa-wallet", 0xF2D16B), ("fa-chart-pie", 0xD465E8),
        ("fa-piggy-bank", 0xFF8FA3), ("fa-credit-card", 0x6FD3E0), ("fa-receipt", 0xE89A6B),
        ("fa-wand-magic-sparkles", 0xB7E05A), ("fa-cloud-arrow-up", 0x7FB2FF), ("fa-palette", 0xFF6B6B),
    ]

    var body: some View {
        VStack(spacing: 0) {
            if let close { topBar(close) }
            ScrollView {
                VStack(spacing: 20) {
                    headline
                    iconGrid
                    comparisonCard
                    otherActions
                }
                .padding(20)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            purchasePanel
        }
        .background(theme.bg.ignoresSafeArea())
        // A message left from an earlier visit says nothing about this one.
        .onAppear { membership.message = nil }
        .navigationTitle(T("會員權益"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) { restoreButton }
        }
        .task { await membership.loadProducts() }
    }

    private var restoreButton: some View {
        Button { Task { await membership.restore() } } label: { Image(systemName: "arrow.clockwise") }
            .accessibilityLabel(T("恢復購買"))
            .disabled(membership.busy)
    }

    private func topBar(_ close: @escaping () -> Void) -> some View {
        HStack {
            Button(action: close) { Image(systemName: "xmark").frame(width: 44, height: 44).background(Circle().fill(theme.card)) }
                .accessibilityLabel(T("關閉"))
                .accessibilityIdentifier("paywall-close")
            Spacer()
            Text(T("會員")).font(.headline)
            Spacer()
            restoreButton.frame(width: 44, height: 44).background(Circle().fill(theme.card))
        }
        .foregroundColor(theme.text)
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var headline: some View {
        VStack(spacing: 8) {
            VStack(spacing: 2) {
                Text(T("記帳自動化")).foregroundColor(theme.text)
                Text(T("一次到位")).foregroundColor(theme.primary)
            }
            .font(.system(.largeTitle, design: .default).weight(.bold))
            Text(T("銀行與發票自動帶入，帳本和家人同步。帳戶與帳本不再受限。"))
                .font(.subheadline)
                .foregroundColor(theme.muted)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 12)
    }

    private var iconGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 22) {
            ForEach(Self.icons, id: \.0) { icon in
                Image(uiImage: FA.image(icon.0, side: 30))
                    .renderingMode(.template)
                    .foregroundColor(Color(hex: icon.1))
                    .frame(height: 32)
            }
        }
        .accessibilityHidden(true)
    }

    private var comparisonCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(T("方案對比（免費版 / 會員）")).font(.headline)
                Spacer()
                Text(planLabel).font(.caption).foregroundColor(theme.muted)
            }
            ForEach(comparison, id: \.0) { row in
                Divider()
                HStack {
                    Text(row.0).font(.subheadline)
                    Spacer()
                    Text(row.1).font(.caption).foregroundColor(theme.muted)
                    Text(row.2).font(.caption.bold()).foregroundColor(theme.primary)
                }
                .accessibilityElement(children: .combine)
            }
            Text(T("帳戶數含封存帳戶；各項上限（帳本除外）以每本帳本計；借貸與報銷含已結清的。小工具、備份、匯出、預算與分析免費使用。"))
                .font(.footnote).foregroundColor(theme.muted)
        }
        .foregroundColor(theme.text)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16).fill(theme.card))
    }

    private var otherActions: some View {
        VStack(spacing: 14) {
            Button(T("恢復購買")) { Task { await membership.restore() } }
            Button(T("優惠代碼兌換")) { membership.redeemCode() }
            Link(T("管理訂閱"), destination: URL(string: "https://apps.apple.com/account/subscriptions")!)
        }
        .font(.subheadline)
        .foregroundColor(theme.primary)
        .disabled(membership.busy)
    }

    /// A monthly member is only offered the lifetime plan.
    private var offered: [String] {
        var ids: [String] = []
        if membership.monthly != nil && membership.plan == nil { ids.append(Membership.monthlyId) }
        if membership.lifetime != nil && membership.plan != .lifetime { ids.append(Membership.lifetimeId) }
        return ids
    }

    private var choice: String? {
        if let selected, offered.contains(selected) { return selected }
        return offered.first
    }

    private var purchasePanel: some View {
        VStack(spacing: 12) {
            if membership.plan == .lifetime {
                Text(T("已開通永久會員")).font(.headline).foregroundColor(theme.text)
            } else if offered.isEmpty {
                Button(T("讀取商店價格")) { Task { await membership.loadProducts() } }
                    .buttonStyle(PrimaryButtonStyle())
            } else {
                HStack(spacing: 12) {
                    ForEach(offered, id: \.self) { planCard($0) }
                }
                Text(terms).font(.footnote).foregroundColor(theme.text).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button(buyTitle, action: buy).buttonStyle(CapsuleButtonStyle())
                    .disabled(membership.busy)
                if choice == Membership.monthlyId {
                    Text(T("到期前 24 小時內自動續訂，可隨時在 Apple ID 的訂閱設定取消。"))
                        .font(.caption2).foregroundColor(theme.muted).multilineTextAlignment(.center)
                }
            }
            if let message = membership.message {
                Text(message).font(.footnote).foregroundColor(theme.muted).multilineTextAlignment(.center)
            }
            if let close {
                Button(T("先用免費版"), action: close).font(.subheadline).foregroundColor(theme.muted)
            }
            HStack(spacing: 28) {
                Link(T("隱私權政策"), destination:
                    URL(string: "https://github.com/StrawCoding/StrawMoneyBook2/blob/main/PRIVACY.md")!)
                Link(T("使用條款"), destination:
                    URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
            }
            .font(.footnote)
            .foregroundColor(theme.primary)
        }
        .padding(20)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(theme.card.opacity(0.6).ignoresSafeArea(edges: .bottom))
    }

    private func planCard(_ id: String) -> some View {
        let product = id == Membership.monthlyId ? membership.monthly : membership.lifetime
        let on = choice == id
        let rainbow = LinearGradient(colors: [.red, .orange, .yellow, .green, .blue, .purple],
                                     startPoint: .leading, endPoint: .trailing)
        return Button { selected = id } label: {
            VStack(spacing: 6) {
                Text(id == Membership.monthlyId ? T("1 個月會員") : T("永久會員"))
                    .font(.headline).foregroundColor(theme.primary)
                Text((product?.displayPrice ?? "") + (id == Membership.monthlyId ? T("／月") : ""))
                    .font(.title3.bold()).foregroundColor(theme.danger)
            }
            .frame(maxWidth: .infinity, minHeight: 88)
            .background(RoundedRectangle(cornerRadius: 22).fill(theme.card))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(theme.muted.opacity(0.3), lineWidth: on ? 0 : 1))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(rainbow, lineWidth: 2.5).opacity(on ? 1 : 0))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var trial: Bool { choice == Membership.monthlyId && membership.trialEligible }

    private var terms: String {
        if choice == Membership.monthlyId {
            let price = membership.monthly?.displayPrice ?? ""
            return trial ? T("免費試用 \(membership.trialLength)，之後以 \(price)／月自動續訂，直至取消")
                : T("以 \(price)／月自動續訂，直至取消")
        }
        return membership.plan == .monthly ? T("改買永久會員不會停止月訂閱，請另外到「管理訂閱」取消。")
            : T("付一次，永久使用")
    }

    private var buyTitle: String {
        if choice == Membership.lifetimeId { return T("購買永久會員") }
        return trial ? T("開始免費試用") : T("訂閱")
    }

    private func buy() {
        guard let product = choice == Membership.monthlyId ? membership.monthly : membership.lifetime else { return }
        Task { await membership.buy(product) }
    }

    private var planLabel: String {
        switch membership.plan {
        case .lifetime: return T("永久會員")
        case .monthly: return T("會員")
        case nil: return T("免費版")
        }
    }
}
