import XCTest
@testable import StrawCore

final class SMBImportTests: XCTestCase {
    private func backup() throws -> Data {
        let subscription = #"[{"id":"s1","name":"影音","accountId":"a1","categoryId":"c1","amountMinor":27000,"startDate":"2026-01-05","intervalUnit":"month","intervalValue":1}]"#
        func tx(_ id: String, _ type: String, _ amount: Int, _ extra: [String: Any] = [:]) -> [String: Any] {
            ["id": id, "account_id": "a1", "type": type, "amount_minor": amount, "occurred_at": "2026-03-01T04:00:00Z"]
                .merging(extra) { _, new in new }
        }
        let tables: [String: Any] = [
            "ledgers": [["id": "l", "name": "生活", "budget_period_mode": "pay_cycle", "budget_pay_day": 5]],
            "accounts": [["id": "a1", "name": "現金", "opening_balance_minor": 1_000_000]],
            "categories": [["id": "c1", "name": "午餐", "kind": "expense", "group_id": "g"]],
            "transactions": [
                tx("t-open", "adjust", -500_000, ["origin_type": "loan_payment", "external_ref_id": "n1"]),
                tx("t-pay", "adjust", 100_000, ["origin_type": "loan_payment", "external_ref_id": "n1"]),
                tx("t-buy", "adjust", -200_000),
                tx("t-exp", "expense", -30_000, ["category_id": "c1", "is_reimbursable": 1]),
                tx("t-paid", "adjust", 30_000),
            ],
            "counterparties": [["id": "p", "name": "小明"]],
            "loans": [["id": "n1", "counterparty_id": "p", "direction": "lend", "principal_minor": 500_000,
                       "start_date": "2026-03-01", "status": "partial"]],
            "loan_payments": [["id": "lp", "loan_id": "n1", "account_id": "a1", "paid_at": "2026-03-02",
                               "amount_minor": 100_000, "principal_component_minor": 100_000,
                               "interest_component_minor": 0, "generated_tx_id": "t-pay"]],
            "securities": [["id": "x", "symbol": "0050", "name": "台灣50", "manual_price_minor": 25_000]],
            "security_transactions": [["id": "b", "security_id": "x", "type": "buy", "occurred_at": "2026-03-01",
                                       "quantity": 10, "price_minor": 20_000, "cash_account_id": "a1",
                                       "cash_principal_tx_id": "t-buy", "settlement_status": "confirmed"]],
            "budgets": [["id": "bg", "month_key": "2026-03", "period_key": "pay:2026-03-05:2026-04-04"]],
            "budget_items": [["id": "i", "budget_id": "bg", "scope_type": "category", "category_id": "c1",
                              "amount_minor": 300_000, "amount_mode": "fixed"]],
            "app_settings": [["key": "subscription_tracker.items", "value_json": subscription]],
            "reimbursements": [["id": "r", "title": "出差", "status": "paid", "paid_at": "2026-03-03"]],
            "reimbursement_items": [
                ["id": "ri", "reimbursement_id": "r", "transaction_id": "t-exp", "amount_minor": 30_000],
                ["id": "rm", "reimbursement_id": "r", "source_type": "manual", "amount_minor": 100],
            ],
            "reimbursement_payments": [["id": "rp", "reimbursement_id": "r", "account_id": "a1", "paid_at": "2026-03-03",
                                        "amount_minor": 30_000, "generated_tx_id": "t-paid"]],
        ]
        return try JSONSerialization.data(withJSONObject: ["tables": tables])
    }

    func testImportsLinkedRecordsWithoutPostingMoneyAgain() throws {
        var book = LedgerBook()
        let report = try book.importSMBBackup(try backup(), timeZone: TimeZone(identifier: "Asia/Taipei")!)
        XCTAssertEqual([report.loans, report.holdings, report.budgets, report.subscriptions, report.claims,
                        report.droppedClaimLines], [1, 1, 1, 1, 1, 0])
        let account = try XCTUnwrap(book.accounts.first)
        XCTAssertEqual(book.balance(accountId: account.id), 400_000)
        XCTAssertEqual(book.transactions.count, 5)
        XCTAssertEqual(book.loans?.first?.remainingMinor, 400_000)
        XCTAssertEqual(book.holdings?.first?.position(includeScheduled: false).marketValueMinor, 250_000)
        XCTAssertEqual(book.ledgers.last?.payDay, 5)
        XCTAssertNotNil(book.claims?.first?.paidDay)
    }

    func testAdvanceCoversClaimAndComesBackOnDelete() throws {
        var book = LedgerBook()
        _ = try book.importSMBBackup(try backup(), timeZone: TimeZone(identifier: "Asia/Taipei")!)
        let account = try XCTUnwrap(book.accounts.first)
        try book.addAdvance(id: "a", ledgerId: account.ledgerId, accountId: account.id, amountMinor: 3_000, day: "2026-04-01")
        try book.saveTransaction(id: "park", ledgerId: account.ledgerId, kind: .expense, accountId: account.id,
                                 categoryId: try XCTUnwrap(book.categories.first { $0.kind == .expense }).id,
                                 amountMajor: 50, dayKey: "2026-04-02", extras: TransactionExtras(isReimbursable: true))
        try book.createClaim(id: "c", ledgerId: account.ledgerId, title: "雜支", transactionIds: ["park"],
                             day: "2026-04-02")
        try book.payClaim(id: "c", accountId: account.id, day: "2026-04-03", advanceIds: ["a"])
        XCTAssertEqual(book.balance(accountId: account.id), 400_000)
        XCTAssertEqual(book.advances?.first?.availableMinor, 0)
        XCTAssertThrowsError(try book.deleteAdvance(id: "a"))
        try book.deleteClaim(id: "c")
        XCTAssertEqual(book.advances?.first?.availableMinor, 3_000)
        try book.deleteAdvance(id: "a")
        XCTAssertEqual(book.balance(accountId: account.id), 395_000)
    }

    func testDeletingImportedRecordsRemovesTheirCashRows() throws {
        var book = LedgerBook()
        _ = try book.importSMBBackup(try backup(), timeZone: TimeZone(identifier: "Asia/Taipei")!)
        let account = try XCTUnwrap(book.accounts.first).id
        book.deleteLoan(id: try XCTUnwrap(book.loans?.first).id)
        XCTAssertEqual(book.balance(accountId: account), 800_000)
        book.deleteHolding(id: try XCTUnwrap(book.holdings?.first).id)
        XCTAssertEqual(book.balance(accountId: account), 1_000_000)
        try book.deleteClaim(id: try XCTUnwrap(book.claims?.first).id)
        XCTAssertEqual(book.balance(accountId: account), 970_000)
    }
}
