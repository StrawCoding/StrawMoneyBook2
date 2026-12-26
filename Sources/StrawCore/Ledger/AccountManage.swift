import Foundation

// Deleting accounts and ordering account groups.

extension LedgerBook {

    /// True when something recorded still points at the account.
    public func accountHasHistory(_ id: String) -> Bool {
        transactions.contains { $0.accountId == id || $0.peerAccountId == id }
            || (loans ?? []).contains { $0.accountId == id || $0.payments.contains { $0.accountId == id } }
            || (advances ?? []).contains { $0.accountId == id }
            || (holdings ?? []).contains { $0.settlementAccountId == id || $0.trades.contains { $0.accountId == id } }
            || (claims ?? []).contains { $0.paidAccountId == id || ($0.payments ?? []).contains { $0.accountId == id } }
            || (reimbursements ?? []).contains { $0.accountId == id }
    }

    /// An unused account is removed. One with history is hidden and no longer counted (SMB `softDeleteAccount`),
    /// so its entries keep their account name.
    public mutating func deleteAccount(id: String) throws {
        guard let i = accounts.firstIndex(where: { $0.id == id }) else { throw LedgerBookError.notFound("帳戶") }
        guard !(jars ?? []).contains(where: { $0.id == id }) else { throw StrawCoreError("存錢罐請到存錢筒頁面刪除") }
        // Anything that would post into the account later has to be changed first.
        if (subscriptions ?? []).contains(where: { $0.accountId == id }) { throw StrawCoreError("有訂閱使用這個帳戶，請先修改或刪除訂閱") }
        if (jars ?? []).contains(where: { $0.autoSourceAccountId == id }) { throw StrawCoreError("有自動存錢從這個帳戶扣款，請先修改") }
        if (budgetSaveRules ?? []).contains(where: { $0.sourceAccountId == id }) { throw StrawCoreError("有結餘自動轉帳使用這個帳戶，請先修改") }
        if (holdings ?? []).contains(where: { $0.trades.contains { $0.accountId == id && $0.status == .scheduled } }) {
            throw StrawCoreError("這個帳戶還有排程中的交割，請先處理")
        }
        var rules = autoRules ?? []
        for j in rules.indices {
            if rules[j].accountId == id { rules[j].accountId = nil }
            if rules[j].peerAccountId == id { rules[j].peerAccountId = nil }
        }
        if autoRules != nil { autoRules = rules }
        if accountHasHistory(id) {
            accounts[i].archived = true
            accounts[i].deleted = true
        } else {
            accounts.remove(at: i)
        }
    }

    /// Removes an emptied savings jar; its account is treated like any deleted account.
    public mutating func deleteJar(id: String) throws {
        guard (jars ?? []).contains(where: { $0.id == id }) else { throw LedgerBookError.notFound("存錢筒") }
        guard balance(accountId: id) == 0 else { throw StrawCoreError("請先把存錢筒裡的錢提領完") }
        var copy = self
        copy.jars?.removeAll { $0.id == id }
        try copy.deleteAccount(id: id)
        self = copy
    }

    /// The ledger's accounts with their groups in the chosen order; groups not listed keep their place after.
    public func orderedAccounts(ledgerId: String) -> [Account] {
        let order = ledgers.first { $0.id == ledgerId }?.accountGroupOrder ?? []
        return accounts(ledgerId: ledgerId).enumerated().sorted {
            let a = order.firstIndex(of: $0.element.group ?? "") ?? order.count
            let b = order.firstIndex(of: $1.element.group ?? "") ?? order.count
            return (a, $0.offset) < (b, $1.offset)
        }.map(\.element)
    }

    public mutating func setAccountGroupOrder(ledgerId: String, _ names: [String]) {
        guard let i = ledgers.firstIndex(where: { $0.id == ledgerId }) else { return }
        ledgers[i].accountGroupOrder = names
    }
}
