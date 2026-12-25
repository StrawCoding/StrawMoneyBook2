import XCTest
@testable import StrawCore

final class ClaimSheetTests: XCTestCase {
    private func backup() throws -> Data {
        let subscriptions = #"[{"id":"s1","name":" 影音 ","accountId":"a1","categoryId":"c1","amountMinor":"27000","lastPaidAt":"2026-01-05T02:00:00.000Z","intervalValue":"2","paused":"false"},{"id":"s2","name":"雲端","accountId":"gone","categoryId":"c1","amountMinor":9000,"startDate":"2026-02-10","chargeDay":20,"paused":true}]"#
        let tables: [String: Any] = [
            "ledgers": [["id": "l", "name": "家"]],
            "accounts": [["id": "a1", "name": "現金", "opening_balance_minor": 0]],
            "categories": [["id": "c1", "name": "餐飲", "kind": "expense"], ["id": "c2", "name": "其他收入", "kind": "income"]],
            "counterparties": [["id": "p", "name": "公司"]],
            "app_settings": [["key": "subscription_tracker.items", "value_json": subscriptions]],
            "transactions": [["id": "t1", "type": "expense", "account_id": "a1", "category_id": "c1",
                              "amount_minor": -50_000, "occurred_at": "2026-03-01", "is_reimbursable": 1, "note": "聚餐"]],
            "reimbursements": [["id": "r", "title": "三月", "status": "submitted", "counterparty_id": "p", "note": "請盡快"]],
            "reimbursement_items": [
                ["id": "i1", "reimbursement_id": "r", "source_type": "transaction", "entry_type": "expense",
                 "transaction_id": "t1", "amount_minor": 30_000],
                ["id": "i2", "reimbursement_id": "r", "source_type": "manual", "entry_type": "income",
                 "category_id": "c2", "description": "稿費", "amount_minor": 20_000, "occurred_at": "2026-03-02"],
                ["id": "i3", "reimbursement_id": "r", "source_type": "advance", "entry_type": "income",
                 "description": "", "amount_minor": 5_000],
            ],
        ]
        return try JSONSerialization.data(withJSONObject: ["tables": tables])
    }

    private func imported() throws -> (LedgerBook, ImportReport) {
        var book = LedgerBook()
        let report = try book.importSMBBackup(try backup(), timeZone: TimeZone(identifier: "Asia/Taipei")!)
        return (book, report)
    }

    func testManualIncomeAndAdvanceItemsSurviveImport() throws {
        let (book, report) = try imported()
        XCTAssertEqual(report.droppedClaimLines, 0)
        let sheet = try XCTUnwrap(book.claims?.first)
        XCTAssertEqual(sheet.counterparty, "公司")
        XCTAssertEqual(sheet.note, "請盡快")
        XCTAssertEqual(book.claimTotal(sheet), 55_000)
        let items = book.claimItems(sheet)
        XCTAssertEqual(items.map(\.amountMinor), [30_000, 20_000, 5_000])
        XCTAssertEqual(items.map(\.source), [.reimbursement, .manual, .advance])
        XCTAssertEqual(items[0].note, "聚餐")
        XCTAssertTrue(items[1].isIncome)
        XCTAssertEqual(items[1].dayKey, "2026-03-02")
        XCTAssertNotNil(items[1].categoryId)
        XCTAssertEqual(items[2].title, "代收項目")
    }

    func testSubscriptionsUseSMBFallbacks() throws {
        let (book, report) = try imported()
        XCTAssertEqual(report.subscriptions, 2)
        let subs = try XCTUnwrap(book.subscriptions)
        XCTAssertEqual(subs[0].name, "影音")
        XCTAssertEqual(subs[0].amountMinor, 27_000)
        XCTAssertEqual(subs[0].rule.startDay, "2026-01-05")
        XCTAssertEqual(subs[0].rule.intervalValue, 2)
        XCTAssertEqual(subs[0].rule.chargeDay, 5)
        XCTAssertFalse(subs[0].rule.paused)
        XCTAssertEqual(subs[1].accountId, "")
        XCTAssertEqual(subs[1].rule.chargeDay, 20)
        XCTAssertTrue(subs[1].rule.paused)
    }

    func testAdvancesOnlyOffsetImportedExpenses() throws {
        var (book, _) = try imported()
        var sheet = try XCTUnwrap(book.claims?.first)
        let account = try XCTUnwrap(book.accounts.first)
        try book.addAdvance(id: "a", ledgerId: sheet.ledgerId, accountId: account.id, amountMinor: 100_000,
                            day: "2026-03-03", note: "")
        XCTAssertEqual(book.claimOffsettable(sheet, receiving: 55_000), 30_000)
        let before = book.balance(accountId: account.id)
        try book.payClaim(id: sheet.id, accountId: account.id, day: "2026-03-04", advanceIds: ["a"])
        sheet = try XCTUnwrap(book.claims?.first)
        // 20,000 manual income arrives as cash; the 5,000 advance item becomes a new advance.
        XCTAssertEqual(book.balance(accountId: account.id), (before ?? 0) + 25_000)
        XCTAssertEqual(book.advances?.first { $0.id == "a" }?.availableMinor, 70_000)
        XCTAssertEqual(book.claimItems(sheet).map(\.remainingMinor), [0, 0, 0])
    }

    func testEditingKeepsDetailsAndClampsAmounts() throws {
        var (book, _) = try imported()
        let sheet = try XCTUnwrap(book.claims?.first)
        let tx = sheet.transactionIds[0]
        try book.updateClaim(id: sheet.id, title: "三月", transactionIds: [tx], lines: [], counterparty: " ",
                             note: "n", amounts: [tx: 999_999], day: "2026-03-09")
        let updated = try XCTUnwrap(book.claims?.first)
        XCTAssertNil(updated.counterparty)
        XCTAssertNil(updated.amounts)
        XCTAssertEqual(updated.updatedDay, "2026-03-09")
        XCTAssertEqual(book.claimTotal(updated), 50_000)
    }

    func testTotalAssetsIncludeOpenClaimSheets() throws {
        var (book, _) = try imported()
        let sheet = try XCTUnwrap(book.claims?.first)
        let account = try XCTUnwrap(book.accounts.first)
        // Cash -50,000, the expense still to be reimbursed 50,000, the manual item 20,000; the advance item is not ours.
        XCTAssertEqual(book.openClaimExtraMinor(ledgerId: sheet.ledgerId), 20_000)
        let before = book.assetSummary(ledgerId: sheet.ledgerId).totalMinor
        try book.payClaim(id: sheet.id, accountId: account.id, day: "2026-03-04", amountMinor: 40_000)
        // 30,000 of the expense and 10,000 of the manual item arrive.
        XCTAssertEqual(book.openClaimExtraMinor(ledgerId: sheet.ledgerId), 10_000)
        try book.setClaimStatus(id: sheet.id, to: "draft")
        XCTAssertEqual(book.assetSummary(ledgerId: sheet.ledgerId).totalMinor, before)
    }

    func testReceiptsCanBeCorrectedAndRemoved() throws {
        var (book, _) = try imported()
        let id = try XCTUnwrap(book.claims?.first).id
        let account = try XCTUnwrap(book.accounts.first).id
        let start = try XCTUnwrap(book.balance(accountId: account))
        try book.payClaim(id: id, accountId: account, day: "2026-03-04", amountMinor: 40_000, paymentId: "p1")
        try book.payClaim(id: id, accountId: account, day: "2026-03-05", paymentId: "p2", note: "尾款")
        XCTAssertNotNil(book.claims?.first?.paidDay)

        try book.updateClaimPayment(claimId: id, paymentId: "p1", accountId: account, day: "2026-03-06",
                                    amountMinor: 10_000)
        var sheet = try XCTUnwrap(book.claims?.first)
        XCTAssertNil(sheet.paidDay)
        XCTAssertEqual(book.claimPaid(sheet), 25_000)
        XCTAssertEqual(book.balance(accountId: account), start + 25_000)
        XCTAssertEqual(book.claimPaymentNote(claimId: id, paymentId: "p2"), "尾款")

        XCTAssertThrowsError(try book.updateClaimPayment(claimId: id, paymentId: "p1", accountId: account,
                                                         day: "2026-03-06", amountMinor: 999_999))
        try book.deleteClaimPayment(claimId: id, paymentId: "p2")
        sheet = try XCTUnwrap(book.claims?.first)
        XCTAssertEqual(sheet.payments?.map(\.id), ["p1"])
        XCTAssertEqual(book.balance(accountId: account), start + 10_000)
        XCTAssertEqual(book.advances?.count ?? 0, 0)
    }

    /// A reduced 本次請款金額 decides which expenses a partial receipt has reached.
    func testPartialReceiptUsesThisClaimsAmounts() throws {
        var (book, _) = try imported()
        let sheet = try XCTUnwrap(book.claims?.first)
        let account = try XCTUnwrap(book.accounts.first).id
        let category = try XCTUnwrap(book.categories.first { $0.kind == .expense }).id
        try book.saveTransaction(id: "t2", ledgerId: sheet.ledgerId, kind: .expense, accountId: account,
                                 categoryId: category, amountMajor: 500, dayKey: "2026-03-03",
                                 extras: TransactionExtras(isReimbursable: true))
        try book.updateClaim(id: sheet.id, title: "三月", transactionIds: sheet.transactionIds + ["t2"], lines: [],
                             amounts: [sheet.transactionIds[0]: 30_000])
        try book.payClaim(id: sheet.id, accountId: account, day: "2026-03-04", amountMinor: 50_000)
        XCTAssertFalse(book.pendingReimbursements(ledgerId: sheet.ledgerId).contains { $0.id == "t2" })
    }
}
