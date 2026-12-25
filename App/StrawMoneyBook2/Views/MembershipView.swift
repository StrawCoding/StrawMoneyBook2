import SwiftUI
import StrawCore

/// 會員權益（SMB `SettingsMembershipBenefitsPage.vue`）。
struct MembershipView: View {
    @EnvironmentObject private var membership: Membership

    private let comparison: [(String, String)] = [
        ("帳本同步與共同帳本", "不可使用"), ("多帳本", "最多 1 個"), ("AI 記帳每日次數", "每天 5 次"),
        ("帳戶數", "最多 3 個"), ("存錢罐數", "最多 1 個"), ("借貸筆數", "最多 5 筆"),
        ("報銷筆數", "最多 5 筆"), ("訂閱項目", "最多 1 個"),
    ]

    var body: some View {
        List {
            Section {
                HStack {
                    Text("目前方案")
                    Spacer()
                    Text(planLabel).foregroundColor(.secondary)
                }
            }
            Section("方案對比（免費版 / 會員）") {
                ForEach(comparison, id: \.0) { row in
                    HStack {
                        Text(row.0)
                        Spacer()
                        Text(row.1).font(.caption).foregroundColor(.secondary)
                        Text(row.0.hasPrefix("帳本同步") ? "可使用" : "無限制").font(.caption)
                    }
                }
            }
            if membership.plan != .lifetime {
                Section {
                    VStack(spacing: 12) {
                        if let product = membership.monthly, membership.plan != .monthly {
                            PlanButton(title: "1 個月會員", price: product.displayPrice, unit: "／月",
                                       note: membership.trialEligible ? "首次 3 天免費，之後自動續訂" : "自動續訂，可隨時取消",
                                       badge: membership.trialEligible ? "3 天免費" : nil, filled: false) {
                                Task { await membership.buy(product) }
                            }
                        }
                        if let product = membership.lifetime {
                            PlanButton(title: "永久會員", price: product.displayPrice, unit: "",
                                       note: "付一次，永久使用", badge: "一次買斷", filled: true) {
                                Task { await membership.buy(product) }
                            }
                        }
                        if membership.products.isEmpty {
                            Button("讀取商店價格") { Task { await membership.loadProducts() } }
                                .buttonStyle(.bordered)
                        }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                } footer: {
                    Text("月訂閱到期前 24 小時自動續訂，可隨時在 Apple ID 的訂閱項目取消。")
                }
            }
            Section {
                Button("恢復購買") { Task { await membership.restore() } }
                Button("優惠代碼兌換") { membership.redeemCode() }
                Link("管理訂閱", destination: URL(string: "https://apps.apple.com/account/subscriptions")!)
                Link("使用條款", destination:
                    URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                Link("隱私權政策", destination:
                    URL(string: "https://github.com/StrawCoding/StrawMoneyBook2/blob/main/PRIVACY.md")!)
            }
            if let message = membership.message { Section { Text(message) } }
        }
        .disabled(membership.busy)
        .navigationTitle("會員權益")
        .task { await membership.loadProducts() }
    }

    private var planLabel: String {
        switch membership.plan {
        case .lifetime: return "永久會員"
        case .monthly: return "會員"
        case nil: return "免費版"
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
