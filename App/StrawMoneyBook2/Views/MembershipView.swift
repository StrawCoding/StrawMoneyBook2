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
                    if let product = membership.monthly, membership.plan != .monthly {
                        Button {
                            Task { await membership.buy(product) }
                        } label: {
                            offer(membership.trialEligible ? "1 個月會員（首次 3 天免費）" : "1 個月會員",
                                  "\(product.displayPrice)／月")
                        }
                    }
                    if let product = membership.lifetime {
                        Button { Task { await membership.buy(product) } } label: { offer("永久會員", product.displayPrice) }
                    }
                    if membership.products.isEmpty {
                        Button("讀取商店價格") { Task { await membership.loadProducts() } }
                    }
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

    private func offer(_ title: String, _ price: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(price).bold()
        }
    }
}
