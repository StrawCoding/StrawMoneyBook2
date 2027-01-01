import Foundation
import StoreKit
import UIKit
import StrawCore

/// App Store membership (StoreKit 2). Entitlements are signed by Apple and checked on device.
@MainActor
final class Membership: ObservableObject {
    static let monthlyId = "com.strawcoding.strawmoneybook2.monthly"
    static let lifetimeId = "com.strawcoding.strawmoneybook2.lifetime"

    enum Plan: String { case monthly, lifetime }

    /// Cached so limits are right before StoreKit answers.
    @Published private(set) var isMember = UserDefaults.standard.bool(forKey: "membership.member")
    @Published private(set) var plan = Plan(rawValue: UserDefaults.standard.string(forKey: "membership.plan") ?? "")
    @Published private(set) var products: [Product] = []
    @Published private(set) var trialEligible = false
    /// Length of the free trial on offer, e.g. "3 天".
    @Published private(set) var trialLength = ""
    @Published var message: String?
    @Published private(set) var busy = false
    private var updates: Task<Void, Never>?

    init() {
        updates = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refresh()
            }
        }
        Task { await refresh(); await loadProducts() }
    }

    deinit { updates?.cancel() }

    var monthly: Product? { products.first { $0.id == Self.monthlyId } }
    var lifetime: Product? { products.first { $0.id == Self.lifetimeId } }

    func refresh() async {
        var found: Plan?
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let transaction) = result, transaction.revocationDate == nil else { continue }
            if transaction.productID == Self.lifetimeId { found = .lifetime }
            if transaction.productID == Self.monthlyId && found == nil { found = .monthly }
        }
        // A look cut short has found nothing either way.
        if Task.isCancelled && found == nil { return }
        plan = found
        isMember = found != nil
        UserDefaults.standard.set(isMember, forKey: "membership.member")
        UserDefaults.standard.set(found?.rawValue, forKey: "membership.plan")
    }

    private var offline: String { T("目前無法連線 App Store，請稍後再試") }

    func loadProducts() async {
        do {
            products = try await Product.products(for: [Self.monthlyId, Self.lifetimeId])
            // Eligibility alone says nothing about whether a free trial is set up.
            if let subscription = monthly?.subscription, let offer = subscription.introductoryOffer,
               offer.paymentMode == .freeTrial {
                trialLength = Self.length(offer.period)
                trialEligible = await subscription.isEligibleForIntroOffer
            } else {
                trialEligible = false
            }
            if products.isEmpty { message = T("目前讀不到商店價格，請稍後再試") }
            else if message == offline { message = nil }
        } catch {
            message = offline
        }
    }

    private static func length(_ period: Product.SubscriptionPeriod) -> String {
        let n = period.value
        switch period.unit {
        case .day: return T("\(n) 天")
        case .week: return T("\(n) 週")
        case .month: return T("\(n) 個月")
        case .year: return T("\(n) 年")
        @unknown default: return ""
        }
    }

    func buy(_ product: Product) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let wasMonthly = plan == .monthly
        do {
            switch try await product.purchase() {
            case .success(let result):
                guard case .verified(let transaction) = result else { message = T("訂閱失敗"); return }
                await transaction.finish()
                await refresh()
                message = product.id == Self.lifetimeId ? T("已開通永久會員") : T("已開通 1 個月會員")
                // Buying once does not stop a subscription that is already running.
                if product.id == Self.lifetimeId && wasMonthly { message = T("已開通永久會員。月訂閱仍會續訂，請到「管理訂閱」取消。") }
            case .userCancelled: message = T("你已取消購買")
            case .pending: message = T("購買等待核准中")
            @unknown default: message = T("訂閱失敗")
            }
        } catch {
            message = T("訂閱失敗：\(L(error.localizedDescription))")
        }
    }

    func restore() async {
        busy = true
        defer { busy = false }
        do {
            try await AppStore.sync()
            await refresh()
            message = isMember ? T("已完成恢復購買") : T("找不到可恢復的購買")
        } catch {
            message = T("恢復購買失敗")
        }
    }

    func redeemCode() { SKPaymentQueue.default().presentCodeRedemptionSheet() }

    private func aiUsed(today: String) -> Int {
        UserDefaults.standard.string(forKey: "ai.day") == today ? UserDefaults.standard.integer(forKey: "ai.used") : 0
    }

    func canUseAI(today: String) -> Bool { isMember || aiUsed(today: today) < MembershipFeature.aiBookkeeping.freeLimit }

    /// Called once something was recognised; text with nothing in it costs no use.
    func countAI(today: String) {
        guard !isMember else { return }
        let used = aiUsed(today: today)
        UserDefaults.standard.set(today, forKey: "ai.day")
        UserDefaults.standard.set(used + 1, forKey: "ai.used")
    }
}
