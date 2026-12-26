import Foundation

/// SMB `membership.service.js`: free-tier limits and their messages. Members have no limits.
public enum MembershipFeature: CaseIterable {
    case ledger, account, savingsJar, loan, reimbursement, claimSheet, subscription, aiBookkeeping

    public var freeLimit: Int {
        switch self {
        case .ledger, .savingsJar, .subscription: return 1
        case .account: return 3
        case .loan, .reimbursement, .claimSheet, .aiBookkeeping: return 5
        }
    }

    public var limitMessage: String {
        switch self {
        case .ledger: return "免費版最多可建立 1 個帳本"
        case .account: return "免費版帳戶最多 3 個"
        case .savingsJar: return "免費版存錢罐最多 1 個"
        case .loan: return "免費版借貸最多 5 筆"
        case .reimbursement: return "免費版報銷最多 5 筆"
        case .claimSheet: return "免費版請款單最多 5 張"
        case .subscription: return "免費版訂閱項目最多 1 個"
        case .aiBookkeeping: return "免費版 AI 記帳每日最多 5 次"
        }
    }
}

extension LedgerBook {
    /// How many of the limited things already exist.
    public func usage(of feature: MembershipFeature, ledgerId: String) -> Int {
        let jarIds = Set((jars ?? []).map(\.id))
        switch feature {
        case .ledger: return ledgers.count
        // Savings jars have their own limit.
        case .account: return accounts(ledgerId: ledgerId).filter { !jarIds.contains($0.id) && $0.deleted != true }.count
        case .savingsJar: return (jars ?? []).filter { $0.ledgerId == ledgerId }.count
        case .loan: return (loans ?? []).filter { $0.ledgerId == ledgerId }.count
        case .reimbursement:
            return transactions.filter { $0.ledgerId == ledgerId && $0.isReimbursable == true }.count
        case .claimSheet: return (claims ?? []).filter { $0.ledgerId == ledgerId }.count
        case .subscription: return (subscriptions ?? []).filter { $0.ledgerId == ledgerId }.count
        case .aiBookkeeping: return 0
        }
    }

    /// The first free limit that `next` would newly exceed compared with this book.
    /// Data already over a limit (after a membership lapses) stays usable.
    public func exceededLimit(by next: LedgerBook) -> MembershipFeature? {
        for feature in MembershipFeature.allCases where feature != .aiBookkeeping {
            let ids = feature == .ledger ? [""] : next.ledgers.map(\.id)
            for id in ids {
                let after = next.usage(of: feature, ledgerId: id)
                if after > feature.freeLimit && after > usage(of: feature, ledgerId: id) { return feature }
            }
        }
        return nil
    }
}
