import SwiftUI
import StrawCore

/// 會員權益（SMB `SettingsMembershipBenefitsPage.vue`）。
struct MembershipView: View {
    @EnvironmentObject private var membership: Membership

    /// Name, what the free plan gets, what members get.
    private let comparison: [(String, String, String)] = [
        (T("帳本同步與共同帳本"), T("不可使用"), T("可使用")),
        (T("銀行同步（華南銀行）"), T("不可使用"), T("可使用")),
        (T("電子發票載具同步"), T("不可使用"), T("可使用")),
        (T("開 App 自動同步"), T("不可使用"), T("可使用")),
        (T("多帳本"), T("最多 1 個"), T("無限制")),
        (T("AI 記帳每日次數"), T("每天 5 次"), T("無限制")),
        (T("帳戶數"), T("最多 3 個"), T("無限制")),
        (T("存錢罐數"), T("最多 1 個"), T("無限制")),
        (T("借貸筆數"), T("最多 5 筆"), T("無限制")),
        (T("報銷筆數"), T("最多 5 筆"), T("無限制")),
        (T("請款單"), T("最多 5 張"), T("無限制")),
        (T("訂閱項目"), T("最多 1 個"), T("無限制")),
    ]

    var body: some View {
        List {
            Section {
                HStack {
                    Text(T("目前方案"))
                    Spacer()
                    Text(planLabel).foregroundColor(.secondary)
                }
            }
            Section(T("方案對比（免費版 / 會員）")) {
                ForEach(comparison, id: \.0) { row in
                    HStack {
                        Text(row.0)
                        Spacer()
                        Text(row.1).font(.caption).foregroundColor(.secondary)
                        Text(row.2).font(.caption)
                    }
                }
            }
            Section {
                Text(T("帳戶數含封存帳戶；各項上限（帳本除外）以每本帳本計；借貸與報銷含已結清的。小工具、備份、匯出、預算與分析免費使用。"))
                    .font(.footnote).foregroundColor(.secondary)
            }
            if membership.plan != .lifetime {
                Section {
                    VStack(spacing: 12) {
                        if let product = membership.monthly, membership.plan != .monthly {
                            PlanButton(title: T("1 個月會員"), price: product.displayPrice, unit: T("／月"),
                                       note: membership.trialEligible ? T("首次 3 天免費，之後自動續訂") : T("自動續訂，可隨時取消"),
                                       badge: membership.trialEligible ? T("3 天免費") : nil, filled: false) {
                                Task { await membership.buy(product) }
                            }
                        }
                        if let product = membership.lifetime {
                            PlanButton(title: T("永久會員"), price: product.displayPrice, unit: "",
                                       note: T("付一次，永久使用"), badge: T("一次買斷"), filled: true) {
                                Task { await membership.buy(product) }
                            }
                        }
                        if membership.products.isEmpty {
                            Button(T("讀取商店價格")) { Task { await membership.loadProducts() } }
                                .buttonStyle(.bordered)
                        }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                } footer: {
                    Text(membership.plan == .monthly
                        ? T("改買永久會員不會停止月訂閱，請另外到「管理訂閱」取消。")
                        : T("月訂閱到期前 24 小時自動續訂，可隨時在 Apple ID 的訂閱項目取消。"))
                }
            }
            Section {
                Button(T("恢復購買")) { Task { await membership.restore() } }
                Button(T("優惠代碼兌換")) { membership.redeemCode() }
                Link(T("管理訂閱"), destination: URL(string: "https://apps.apple.com/account/subscriptions")!)
                Link(T("使用條款"), destination:
                    URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                Link(T("隱私權政策"), destination:
                    URL(string: "https://github.com/StrawCoding/StrawMoneyBook2/blob/main/PRIVACY.md")!)
            }
            if let message = membership.message { Section { Text(message) } }
        }
        .disabled(membership.busy)
        .navigationTitle(T("會員權益"))
        .task { await membership.loadProducts() }
    }

    private var planLabel: String {
        switch membership.plan {
        case .lifetime: return T("永久會員")
        case .monthly: return T("會員")
        case nil: return T("免費版")
        }
    }
}

/// A purchase card: what it is, what it costs, and one clear tap target.
private struct PlanButton: View {
    let title: String
    let price: String
    let unit: String
    let note: String
    let badge: String?
    let filled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(title).font(.headline)
                        if let badge {
                            Text(badge).font(.caption2.bold())
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Capsule().fill(filled ? Color.white.opacity(0.25) : Color.accentColor.opacity(0.15)))
                        }
                    }
                    Text(note).font(.caption).opacity(0.8)
                }
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(price).font(.title2.bold())
                    Text(unit).font(.caption)
                }
            }
            .foregroundColor(filled ? .white : .accentColor)
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 76)
            .background(RoundedRectangle(cornerRadius: 16).fill(filled ? Color.accentColor : Color.accentColor.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.accentColor, lineWidth: filled ? 0 : 1.5))
        }
        .buttonStyle(.plain)
    }
}
