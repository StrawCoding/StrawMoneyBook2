import Foundation

// Deleting accounts and categories with or without their records, and removing those records later.

/// A deleted account or category whose records are still in the ledger.
public struct DeletedLeftover: Equatable, Identifiable {
    public let id: String
    public let name: String
    public let isAccount: Bool
    /// Records that can still be removed.
    public let removable: Int
    /// Records that stay: shared with another account, or managed by loans, claims or securities.
    public let kept: Int
}

extension LedgerBook {

    private func usesAccount(_ tx: Transaction, _ id: String) -> Bool { tx.accountId == id || tx.peerAccountId == id }

    private func isLive(_ accountId: String?, except id: String) -> Bool {
        accounts.contains { $0.id == accountId && $0.id != id && $0.deleted != true }
    }

    /// What deleting the account's data removes. Anything that would change another account's balance stays.
    public func removableEntries(accountId id: String) -> [String] {
        transactions.filter { tx in
            // Refunds are read-only but removable, as in `deleteTransaction`.
            guard usesAccount(tx, id), tx.refundSourceId != nil || !isManaged(tx.id) else { return false }
            if tx.kind == .transfer {
                return !isLive(tx.accountId, except: id) && !isLive(tx.peerAccountId, except: id)
            }
            // A refund and its source on two accounts: removing one would change the other.
            if let source = tx.refundSourceId, let other = transactions.first(where: { $0.id == source }),
               isLive(other.accountId, except: id) { return false }
            if let refunded = refund(of: tx.id), isLive(refunded.accountId, except: id) { return false }
            return true
        }.map(\.id)
    }

    /// What deleting the category's data removes. Closed card statements stay as they were billed.
    public func removableEntries(categoryId id: String, today: CivilDate) -> [String] {
        transactions.filter { tx in
            guard tx.categoryId == id, !isManaged(tx.id) else { return false }
            let onDeleted = accounts.contains { $0.id == tx.accountId && $0.deleted == true }
            return onDeleted || !isInClosedStatement(transactionId: tx.id, today: today)
        }.map(\.id)
    }

    public func categoryHasRecords(_ id: String) -> Bool {
        transactions.contains { $0.categoryId == id }
            || (claims ?? []).contains(where: { ($0.lines ?? []).contains(where: { $0.categoryId == id }) })
    }

    /// Deletes the account; with `removingData` its own records go too.
    public mutating func deleteAccount(id: String, removingData: Bool) throws {
        var copy = self
        try copy.deleteAccount(id: id)
        if removingData { try copy.removeData(accountId: id) }
        self = copy
    }

    /// Removes the records left behind by a deleted account.
    public mutating func removeData(accountId id: String) throws {
        if accounts.contains(where: { $0.id == id && $0.deleted != true }) { throw StrawCoreError("請先刪除帳戶") }
        var copy = self
        try copy.removeEntries(copy.removableEntries(accountId: id))
        copy.dropEmptyDeleted()
        self = copy
    }

    /// Hides the category for good. Its records keep the name unless `removingData`.
    public mutating func deleteCategory(id: String, removingData: Bool, today: CivilDate) throws {
        guard let i = categories.firstIndex(where: { $0.id == id }) else { throw LedgerBookError.notFound("分類") }
        if (subscriptions ?? []).contains(where: { $0.categoryId == id }) {
            throw StrawCoreError("有訂閱使用這個分類，請先修改或刪除訂閱")
        }
        var copy = self
        let ledgerId = categories[i].ledgerId
        copy.categories[i].archived = true
        copy.categories[i].deleted = true
        copy.dropSettings(categoryId: id, ledgerId: ledgerId, today: today, allPeriods: removingData)
        if removingData { try copy.removeEntries(copy.removableEntries(categoryId: id, today: today)) }
        copy.dropEmptyDeleted()
        self = copy
    }

    /// Removes the records left behind by a deleted category.
    public mutating func removeData(categoryId id: String, today: CivilDate) throws {
        guard let category = categories.first(where: { $0.id == id }), category.deleted == true else {
            throw StrawCoreError("請先刪除分類")
        }
        var copy = self
        copy.dropSettings(categoryId: id, ledgerId: category.ledgerId, today: today, allPeriods: true)
        try copy.removeEntries(copy.removableEntries(categoryId: id, today: today))
        copy.dropEmptyDeleted()
        self = copy
    }

    /// Deleted accounts and categories of the ledger that still have records.
    public func deletedLeftovers(ledgerId: String, today: CivilDate) -> [DeletedLeftover] {
        let gone = accounts(ledgerId: ledgerId).filter { $0.deleted == true }.map { account in
            let removable = removableEntries(accountId: account.id).count
            let total = transactions.filter { usesAccount($0, account.id) }.count
            return DeletedLeftover(id: account.id, name: account.name, isAccount: true,
                                   removable: removable, kept: total - removable)
        }
        let dropped = categories(ledgerId: ledgerId).filter { $0.deleted == true }.map { category in
            let removable = removableEntries(categoryId: category.id, today: today).count
            let total = transactions.filter { $0.categoryId == category.id }.count
            return DeletedLeftover(id: category.id, name: category.name, isAccount: false,
                                   removable: removable, kept: total - removable)
        }
        return (gone + dropped).filter { $0.removable + $0.kept > 0 }
    }

    private mutating func removeEntries(_ ids: [String]) throws {
        // A refund goes together with its source, so some ids are already gone.
        for id in ids where transactions.contains(where: { $0.id == id }) { try deleteTransaction(id: id) }
    }

    /// Deleted accounts and categories that nothing names any more are removed outright.
    private mutating func dropEmptyDeleted() {
        let goneAccounts = Set(accounts.filter { $0.deleted == true && !accountHasHistory($0.id) }.map(\.id))
        accounts.removeAll { goneAccounts.contains($0.id) }
        let goneCategories = Set(categories.filter { $0.deleted == true && !categoryHasRecords($0.id) }.map(\.id))
        categories.removeAll { goneCategories.contains($0.id) }
    }

    /// Rules and budgets that would keep using a deleted category. Past budgets stay unless `allPeriods`.
    private mutating func dropSettings(categoryId id: String, ledgerId: String, today: CivilDate, allPeriods: Bool) {
        let payDay = ledgers.first { $0.id == ledgerId }?.payDay
        let current = Self.periodKey(containing: today, payDay: payDay)
        func affected(_ key: String) -> Bool {
            guard !allPeriods else { return true }
            guard let range = Self.range(ofPeriodKey: key), let now = Self.range(ofPeriodKey: current) else {
                return key == current
            }
            return range.start >= now.start
        }

        importRules?.removeAll { $0.categoryId == id }
        for i in (autoRules ?? []).indices where autoRules![i].categoryId == id { autoRules![i].categoryId = "" }
        autoRules?.removeAll { $0.ledgerId == ledgerId && $0.categoryId.isEmpty && $0.accountId == nil && $0.peerAccountId == nil }

        var removed = Set((budgetItems ?? []).filter { $0.categoryId == id && affected($0.periodKey) }.map(\.id))
        budgetItems?.removeAll { removed.contains($0.id) }
        for i in (budgetPools ?? []).indices where affected(budgetPools![i].periodKey) {
            budgetPools![i].categoryIds.removeAll { $0 == id }
            budgetPools![i].children?.removeAll { $0.categoryId == id }
        }
        let emptied = (budgetPools ?? []).filter { $0.ledgerId == ledgerId && $0.categoryIds.isEmpty }.map(\.id)
        budgetPools?.removeAll { emptied.contains($0.id) }
        removed.formUnion(emptied)
        budgetSaveRules?.removeAll { removed.contains($0.refId) || $0.refId.hasSuffix("/\(id)") && affected($0.periodKey) }
    }
}
