import XCTest
@testable import StrawCore

/// Rules an audit found different from SMB.
final class ParityTests: XCTestCase {
    private func backup() throws -> Data {
        let tables: [String: Any] = [
            "ledgers": [["id": "l", "name": "家"]],
            "account_groups": [["id": "g2", "name": "乙", "sort_order": 2], ["id": "g1", "name": "甲", "sort_order": 1]],
            "accounts": [
                ["id": "a2", "name": "美金", "currency_code": "USD", "icon": "fa-solid fa-wallet", "group_id": "g2",
                 "opening_balance_minor": 10_000, "sort_order": 2],
                ["id": "a1", "name": "現金", "group_id": "g1", "opening_balance_minor": 500_000, "sort_order": 1],
            ],
            "categories": [["id": "c1", "name": "餐飲", "kind": "expense"]],
            "transactions": [
                ["id": "e", "type": "expense", "account_id": "a1", "category_id": "c1", "amount_minor": -100_000,
                 "occurred_at": "2026-03-01"],
                ["id": "rf", "type": "adjustment", "account_id": "a1", "amount_minor": 100_000,
                 "occurred_at": "2026-03-02", "origin_type": "refund", "external_ref_id": "e", "include_in_analysis": 0],
                ["id": "r1", "type": "expense", "account_id": "a1", "category_id": "c1", "amount_minor": -50_000,
                 "occurred_at": "2026-03-03", "is_reimbursable": 1, "reimbursement_state": "reimbursed"],
                ["id": "adv-src", "type": "income", "account_id": "a1", "amount_minor": 200_000,
                 "occurred_at": "2026-03-01", "include_in_analysis": 0],
                ["id": "made", "type": "income", "account_id": "a1", "amount_minor": 7_000,
                 "occurred_at": "2026-03-05", "include_in_analysis": 0, "origin_type": "reimbursement",
                 "external_ref_id": "c", "idempotency_key": "reim_paid_c:advance:i2"],
            ],
            "reimbursement_advances": [
                ["id": "adv", "account_id": "a1", "amount_minor": 200_000, "used_minor": 50_000,
                 "return_amount_minor": 60_000, "source_tx_id": "adv-src", "received_at": "2026-03-01"],
                ["id": "new", "account_id": "a1", "amount_minor": 7_000, "used_minor": 0,
                 "source_tx_id": "made", "received_at": "2026-03-05"],
            ],
            "reimbursements": [["id": "c", "title": "三月", "status": "paid", "paid_at": "2026-03-05"]],
            "reimbursement_items": [
                ["id": "i1", "reimbursement_id": "c", "source_type": "transaction", "transaction_id": "r1", "amount_minor": 50_000],
                ["id": "i2", "reimbursement_id": "c", "source_type": "advance", "amount_minor": 7_000],
            ],
            "reimbursement_advance_usages": [["id": "u", "advance_id": "adv", "expense_tx_id": "r1", "amount_minor": 50_000]],
            // With no cash received, SMB points the payment at the advance's own entry.
            "reimbursement_payments": [["id": "p", "reimbursement_id": "c", "account_id": "a1", "amount_minor": 57_000,
                                        "paid_at": "2026-03-05", "generated_tx_id": "made"]],
        ]
        return try JSONSerialization.data(withJSONObject: ["tables": tables])
    }

    private func imported() throws -> (book: LedgerBook, ledger: String) {
        var book = LedgerBook()
        _ = try book.importSMBBackup(try backup(), timeZone: TimeZone(identifier: "Asia/Taipei")!)
        return (book, try XCTUnwrap(book.ledgers.first).id)
    }

    private let march = DayRange(start: CivilDate(dayKey: "2026-03-01")!, end: CivilDate(dayKey: "2026-03-31")!)

    func testImportKeepsCurrencyIconAndOrder() throws {
        let (book, ledger) = try imported()
        XCTAssertEqual(book.accounts.map(\.name), ["現金", "美金"])
        XCTAssertEqual(book.accounts[1].currency, "USD")
        XCTAssertEqual(book.accounts[1].icon, "fa-wallet")
        XCTAssertEqual(book.ledgers.first { $0.id == ledger }?.accountGroupOrder, ["甲", "乙"])
    }

    func testRefundsComeOffTheSourceAndCannotRepeat() throws {
        var (book, ledger) = try imported()
        XCTAssertEqual(book.summary(ledgerId: ledger, in: march).expenseMinor, 50_000)
        let category = try XCTUnwrap(book.categories.first { $0.name == "餐飲" })
        XCTAssertEqual(book.breakdown(ledgerId: ledger, kind: .expense, range: march).total, 50_000)
        XCTAssertEqual(category.kind, .expense)
        let source = try XCTUnwrap(book.transactions.first { $0.amountMinor == -100_000 }).id
        XCTAssertThrowsError(try book.addRefund(of: source, dayKey: "2026-03-09"))
        let refund = try XCTUnwrap(book.refund(of: source)).id
        try book.deleteTransaction(id: refund)
        XCTAssertEqual(book.summary(ledgerId: ledger, in: march).expenseMinor, 150_000)
    }

    func testAdvancesLeaveDisposableAndReturnedPartCannotOffset() throws {
        let (book, ledger) = try imported()
        // 200,000 - 50,000 used - 60,000 to return, plus the 7,000 made by the claim.
        XCTAssertEqual(book.advances?.map(\.availableMinor).sorted(), [7_000, 90_000])
        let cash = try XCTUnwrap(book.balance(accountId: book.accounts[0].id))
        XCTAssertEqual(book.assetSummary(ledgerId: ledger).disposableMinor, cash - 97_000 + 10_000)
    }

    func testReopeningAnImportedClaimUndoesEverything() throws {
        var (book, _) = try imported()
        let account = book.accounts[0].id
        let sheet = try XCTUnwrap(book.claims?.first)
        let before = try XCTUnwrap(book.balance(accountId: account))
        try book.setClaimStatus(id: sheet.id, to: "draft")
        XCTAssertEqual(book.advances?.map(\.availableMinor), [140_000])
        XCTAssertEqual(book.balance(accountId: account), before - 7_000)
    }

    func testWholePeriodSavingIgnoresPoolAmounts() throws {
        var book = LedgerBook()
        _ = try book.addLedger(id: "l", name: "家")
        try book.saveAccount(id: "a", ledgerId: "l", profile: AccountProfile(name: "薪轉", openingMinor: 1_000_000))
        try book.saveAccount(id: "s", ledgerId: "l", profile: AccountProfile(name: "儲蓄"))
        try book.addCategory(ledgerId: "l", name: "餐飲", kind: .expense, id: "c")
        try book.saveBudgetPool(BudgetPool(id: "p", ledgerId: "l", periodKey: "2026-03", name: "池",
                                           amountMinor: 80_000, isDaily: false, categoryIds: ["c"]))
        try book.saveBudgetSaveRule(BudgetSaveRule(ledgerId: "l", periodKey: "2026-03", scope: .total,
                                                   sourceAccountId: "a", targetAccountId: "s"))
        book.runBudgetSave(today: CivilDate(dayKey: "2026-05-01")!)
        XCTAssertEqual(book.balance(accountId: "s"), 0)
    }
}
