import XCTest
@testable import StrawCore

/// One test per defect found in the v0.73.0 logic review.
final class ReviewFixTests: XCTestCase {
    private var b = LedgerBook()
    private var ledger = "", account = "", food = ""

    override func setUpWithError() throws {
        b = LedgerBook()
        ledger = try b.addLedger(name: "個人").id
        account = try b.addAccount(ledgerId: ledger, name: "華南", openingMinor: 1_000_000).id
        food = try b.addCategory(ledgerId: ledger, name: "午餐", kind: .expense).id
    }

    private func row(_ id: String, _ amount: MinorAmount = -10000, day: String = "2026-12-01",
                     summary: String = "超商消費") -> BankRow {
        BankRow(id: "bank-hncb-" + id, dayKey: day, amountMinor: amount, summary: summary)
    }

    private func expense(_ id: String, _ amount: Double, reimbursable: Bool = false) throws {
        try b.saveTransaction(id: id, ledgerId: ledger, kind: .expense, accountId: account, categoryId: food,
                              amountMajor: amount, dayKey: "2026-12-01",
                              extras: TransactionExtras(isReimbursable: reimbursable))
    }

    func testSyncKeepsWhatThisVersionCannotRead() throws {
        try expense("e1", 100)
        var base = b.syncItems(ledgerId: ledger)
        base["future:1"] = "{\"a\":1}"
        base["tx:e1"] = String(base["tx:e1"]!.dropLast()) + ",\"newField\":7}"
        base["tx:e2"] = "{\"id\":\"e2\",\"kind\":\"somethingNew\"}"
        let local = LedgerSync.keepingUnknown(b.syncItems(ledgerId: ledger), base: base)
        XCTAssertEqual(local, base)
        XCTAssertEqual(LedgerSync.merge(base: base, local: local, remote: base), base)
        // A local edit keeps the field it does not know.
        try expense("e1", 200)
        let edited = LedgerSync.keepingUnknown(b.syncItems(ledgerId: ledger), base: base)
        XCTAssertTrue(edited["tx:e1"]!.contains("\"newField\":7"))
        // Deleting what it can read is still a deletion.
        try b.deleteTransaction(id: "e1")
        XCTAssertNil(LedgerSync.keepingUnknown(b.syncItems(ledgerId: ledger), base: base)["tx:e1"])
    }

    func testMergeUnitesClaimPaymentsAndAdvanceUse() {
        let claim = { (ids: [String]) in
            "{\"id\":\"c\",\"payments\":[" + ids.map { "{\"id\":\"\($0)\"}" }.joined(separator: ",") + "]}"
        }
        let merged = LedgerSync.merge(base: ["claim:c": claim([])], local: ["claim:c": claim(["a"])],
                                      remote: ["claim:c": claim(["b"])])
        XCTAssertTrue(merged["claim:c"]!.contains("\"a\"") && merged["claim:c"]!.contains("\"b\""))
        let advance = { (used: Int) in "{\"amountMinor\":100,\"id\":\"v\",\"usedMinor\":\(used)}" }
        let used = LedgerSync.merge(base: ["advance:v": advance(0)], local: ["advance:v": advance(30)],
                                    remote: ["advance:v": advance(50)])
        XCTAssertEqual(used["advance:v"], advance(80))
    }

    func testDeletedBankEntryStaysDeleted() throws {
        try b.importBankRows([row("a")], ledgerId: ledger, accountId: account)
        try b.deleteTransaction(id: "bank-hncb-a-" + account)
        XCTAssertEqual(try b.importBankRows([row("a")], ledgerId: ledger, accountId: account), 0)
    }

    func testDeletedSwipeIsNotBookedAgainFromTheStatement() throws {
        try b.importBankRows([row("s", summary: "簽帳扣")], ledgerId: ledger, accountId: account)
        try b.deleteTransaction(id: "bank-hncb-s-" + account)
        let statement = row("card", day: "2026-12-01", summary: "刷卡 超商")
        XCTAssertEqual(try b.importBankRows([statement], ledgerId: ledger, accountId: account), 0)
    }

    func testDiscardedPendingRowStaysOut() {
        var inbox = PendingImports()
        inbox.add([row("a")], accountId: account, book: b)
        inbox.discard(bank: ["bank-hncb-a-" + account], invoices: [])
        inbox.add([row("a")], accountId: account, book: b)
        XCTAssertEqual(inbox.count, 0)
    }

    func testEditingARepaymentKeepsItsStatement() throws {
        let card = try b.addAccount(ledgerId: ledger, name: "卡", openingMinor: 0).id
        try b.saveTransaction(id: "p", ledgerId: ledger, kind: .transfer, accountId: account, peerAccountId: card,
                              amountMajor: 100, dayKey: "2026-12-10")
        b.transactions[0].statementClose = "2026-12-05"
        try b.saveTransaction(id: "p", ledgerId: ledger, kind: .transfer, accountId: account, peerAccountId: card,
                              amountMajor: 100, dayKey: "2026-12-10", extras: TransactionExtras(note: "改備註"))
        XCTAssertEqual(b.transactions[0].statementClose, "2026-12-05")
    }

    func testRefundedExpense() throws {
        try expense("e", 100, reimbursable: true)
        try b.addRefund(of: "e", dayKey: "2026-12-02")
        XCTAssertEqual(b.claimableMinor(b.transactions[0]), 0)
        XCTAssertThrowsError(try expense("e", 40, reimbursable: true))
    }

    func testRemovedAccountTakesNoImports() throws {
        try expense("e", 1)
        try b.deleteAccount(id: account)
        XCTAssertThrowsError(try b.importBankRows([row("a")], ledgerId: ledger, accountId: account))
    }

    func testRevokedInvoiceFromAnotherDeviceStaysOut() throws {
        let invoice = EInvoice(number: "AB12345678", amount: 50, dayKey: "2026-12-01", merchant: "店")
        _ = try b.importInvoices([invoice], ledgerId: ledger, accountId: account, categoryId: food)
        XCTAssertTrue(b.mayBeBooked(amountMinor: -5000, dayKey: "2026-12-02", prefix: "einvoice-"))
        try b.revokeImports(ids: ["einvoice-AB12345678"])
        b.importedInvoices = nil
        XCTAssertTrue(b.hasInvoice("AB12345678"))
    }
}
