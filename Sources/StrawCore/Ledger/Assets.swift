import Foundation

/// SMB account kinds: cash (asset) and credit (liability).
public enum AccountKind: String, Codable, Equatable, CaseIterable {
    case cash, credit
}

/// Editable account fields (SMB `AccountDetailPage.vue`).
public struct AccountProfile: Equatable {
    public var name: String
    public var kind: AccountKind
    public var group: String
    /// Cash: starting balance. Credit: current debt at creation, as a positive number.
    public var openingMinor: MinorAmount
    public var includeInAssets: Bool
    public var includeInGroupStatistics: Bool
    public var creditLimitMinor: MinorAmount?
    public var closeDay: Int?
    public var dueDay: Int?
    public var currency: String
    public var icon: String

    public init(name: String, kind: AccountKind = .cash, group: String = "", openingMinor: MinorAmount = 0,
                includeInAssets: Bool = true, includeInGroupStatistics: Bool = true,
                creditLimitMinor: MinorAmount? = nil, closeDay: Int? = nil, dueDay: Int? = nil,
                currency: String = "TWD", icon: String = "") {
        self.name = name
        self.kind = kind
        self.group = group
        self.openingMinor = openingMinor
        self.includeInAssets = includeInAssets
        self.includeInGroupStatistics = includeInGroupStatistics
        self.creditLimitMinor = creditLimitMinor
        self.closeDay = closeDay
        self.dueDay = dueDay
        self.currency = currency
        self.icon = icon
    }
}

public struct AssetSummary: Equatable {
    public let totalMinor: MinorAmount
    public let disposableMinor: MinorAmount
    public let liabilityMinor: MinorAmount
}

public struct AccountHistoryRow: Equatable, Identifiable {
    public let transaction: Transaction
    /// Signed effect on this account (transfers are negative on the source side).
    public let changeMinor: MinorAmount
    public let balanceAfterMinor: MinorAmount
    public var id: String { transaction.id }
}

extension Account {
    public var accountKind: AccountKind { kind ?? .cash }
    public var isArchived: Bool { archived ?? false }
    public var countsInAssets: Bool { includeInAssets ?? true }
    public var countsInGroup: Bool { includeInGroupStatistics ?? true }

    public var profile: AccountProfile {
        AccountProfile(name: name, kind: accountKind, group: group ?? "",
                       openingMinor: accountKind == .credit ? -openingMinor : openingMinor,
                       includeInAssets: countsInAssets, includeInGroupStatistics: countsInGroup,
                       creditLimitMinor: creditLimitMinor, closeDay: closeDay, dueDay: dueDay,
                       currency: currencyCode, icon: icon ?? "")
    }
}

extension LedgerBook {
    /// SMB `calculateAssetSummary`: total = disposable + receivable - payable + unreimbursed + securities,
    /// plus what open claim sheets still expect (added here on request; SMB leaves it out).
    /// As in SMB, liabilities are shown separately and are not subtracted from the total.
    public func assetSummary(ledgerId: String) -> AssetSummary {
        var disposable: MinorAmount = 0
        var liability: MinorAmount = 0
        for account in accounts(ledgerId: ledgerId) where account.countsInAssets && !account.isArchived {
            let value = toBase(balance(accountId: account.id) ?? 0, accountId: account.id)
            let magnitude = value == .min ? .max : abs(value)
            if account.accountKind == .credit || value < 0 {
                liability = saturatingAdd(liability, magnitude)
            } else {
                // Money held for others is not disposable (SMB `calculateAssetSummary`).
                let held = (advances ?? []).filter { $0.accountId == account.id }
                    .reduce(MinorAmount(0)) { saturatingAdd($0, $1.availableMinor) }
                disposable = saturatingAdd(disposable, max(0, value - toBase(held, accountId: account.id)))
            }
        }
        let loans = loanTotals(ledgerId: ledgerId)
        var total = saturatingAdd(disposable, loans.receivable)
        total = saturatingAdd(total, -loans.payable)
        total = saturatingAdd(total, unreimbursedMinor(ledgerId: ledgerId))
        total = saturatingAdd(total, openClaimExtraMinor(ledgerId: ledgerId))
        total = saturatingAdd(total, includedSecuritiesMinor(ledgerId: ledgerId))
        return AssetSummary(totalMinor: total, disposableMinor: disposable, liabilityMinor: liability)
    }

    /// Newest first, each with the account balance right after it.
    public func history(accountId: String) -> [AccountHistoryRow] {
        guard let account = accounts.first(where: { $0.id == accountId }) else { return [] }
        var running = account.openingMinor
        let ordered = transactions.enumerated()
            .filter { $0.element.accountId == accountId || $0.element.peerAccountId == accountId }
            .sorted { ($0.element.dayKey, $0.element.time ?? "", $0.offset) < ($1.element.dayKey, $1.element.time ?? "", $1.offset) }
        let rows = ordered.map { item -> AccountHistoryRow in
            let tx = item.element
            var change = tx.amountMinor
            if tx.kind == .transfer && tx.accountId == accountId { change = -max(-MinorAmount.max, tx.amountMinor) }
            if tx.kind == .transfer && tx.peerAccountId == accountId { change = tx.peerAmountMinor ?? tx.amountMinor }
            running = saturatingAdd(running, change)
            return AccountHistoryRow(transaction: tx, changeMinor: change, balanceAfterMinor: running)
        }
        return rows.reversed()
    }
}
