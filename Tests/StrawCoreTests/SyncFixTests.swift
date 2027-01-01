import XCTest
@testable import StrawCore

final class SyncFixTests: XCTestCase {
    private func book() throws -> (LedgerBook, String, String, String) {
        var b = LedgerBook()
        try b.addLedger(name: "個人")
        let ledger = b.ledgers[0].id
        let bank = try b.addAccount(ledgerId: ledger, name: "甲銀行")
        let card = try b.addAccount(ledgerId: ledger, name: "乙票卡")
        return (b, ledger, bank.id, card.id)
    }

    private func topUp(_ from: String) -> BankRow {
        var row = TransitCard.easycard.rows(tables: [[["交易日期", "交易類別", "交易金額"], ["2026/12/02", "自動加值", "500"]]])[0]
        row.transferFrom = from
        return row
    }

    private func debit(_ day: String) -> BankRow {
        BankRow(id: "bank-hncb-x\(day)", dayKey: day, amountMinor: -50000, summary: "悠遊卡加值")
    }

    func testBankFirstThenTopUpIsOneTransfer() throws {
        var (b, l, bank, card) = try book()
        try b.importBankRows([debit("2026-12-03")], ledgerId: l, accountId: bank)
        try b.importBankRows([topUp(bank)], ledgerId: l, accountId: card)
        XCTAssertEqual(b.transactions.map(\.kind), [.transfer])
        XCTAssertEqual(try b.importBankRows([debit("2026-12-03")], ledgerId: l, accountId: bank), 0)
        XCTAssertEqual(b.transactions.count, 1)
    }

    func testTopUpFirstThenLaterBankDebit() throws {
        var (b, l, bank, card) = try book()
        try b.importBankRows([topUp(bank)], ledgerId: l, accountId: card)
        XCTAssertEqual(try b.importBankRows([debit("2026-12-03")], ledgerId: l, accountId: bank), 0)
        // A second debit of the same amount is its own.
        XCTAssertEqual(try b.importBankRows([debit("2026-12-03"), debit("2026-12-04")], ledgerId: l, accountId: bank), 1)
    }

    func testTopUpWithoutSourceIsNeverIncome() throws {
        var (b, l, _, card) = try book()
        XCTAssertEqual(try b.importBankRows([topUp("gone")], ledgerId: l, accountId: card), 0)
        XCTAssertTrue(b.transactions.isEmpty)
    }

    func testDeletedCardEntryStaysOut() throws {
        var (b, l, _, card) = try book()
        let row = BankRow(id: "card-easycard-a", dayKey: "2026-12-01", amountMinor: -100, summary: "扣款")
        try b.importBankRows([row], ledgerId: l, accountId: card)
        try b.deleteTransaction(id: b.transactions[0].id)
        XCTAssertEqual(try b.importBankRows([row], ledgerId: l, accountId: card), 0)
    }

    func testDiscardedInvoiceAndVoided() {
        let json = #"{"content":[{"invoiceNumber":"AB12345678","totalAmount":50,"invoiceDate":"20261201"}]}"#
        let invoices = EInvoice.parse(json: json)
        var pending = PendingImports()
        pending.add(invoices, book: LedgerBook())
        pending.discard(bank: [], invoices: ["AB12345678"])
        pending.add(invoices, book: LedgerBook())
        XCTAssertEqual(pending.count, 0)
        XCTAssertTrue(EInvoice.parse(json: json.replacingOccurrences(of: "50,", with: "50,\"invoiceStatus\":\"已作廢\",")).isEmpty)
    }

    func testLayoutHidesShopNames() {
        let text = BankRow.layout(tables: [[["交易日期", "交易場所", "交易金額"], ["2026/12/01", "日藥本舖站前", "65"]]])
        XCTAssertFalse(text.contains("日藥"))
        XCTAssertTrue(text.contains("交易場所"))
    }

    func testPagesAndNoTypeColumn() {
        let header = ["交易日期", "交易金額", "餘額"]
        let one = TransitCard.easycard.rows(tables: [[header, ["2026/12/01", "20", "80"]]])
        let two = TransitCard.easycard.rows(tables: [[header, ["2026/12/01", "20", "60"]]])
        XCTAssertEqual(BankRow.merge(BankRow.merge(one, two), one).count, 2)
        let added = TransitCard.icash.rows(tables: [[["交易日期", "交易金額", "說明"], ["2026/12/01", "+500", "加值"]]])
        XCTAssertEqual(added.map(\.amountMinor), [50000])
    }

    func testThrottle() {
        XCTAssertTrue(SyncThrottle.due(now: 100000, succeeded: 0, tried: 0))
        XCTAssertFalse(SyncThrottle.due(now: 100000, succeeded: 100000 - 7 * 3600, tried: 0))
        XCTAssertTrue(SyncThrottle.due(now: 100000, succeeded: 100000 - 8 * 3600, tried: 0))
        XCTAssertTrue(SyncThrottle.due(now: 100000, succeeded: 99999, tried: 99999, every: 0))
        XCTAssertFalse(SyncThrottle.due(now: 100000, succeeded: 0, tried: 99999, failures: 1, every: 0))
        XCTAssertTrue(SyncThrottle.due(now: 10000, succeeded: 0, tried: 0, every: 3600))
        XCTAssertFalse(SyncThrottle.due(now: 10000, succeeded: 9000, tried: 9000, every: 3600))
        XCTAssertFalse(SyncThrottle.due(now: 10000, succeeded: 0, tried: 9900, every: 3600))
    }

    private func cardDay(_ day: String, _ from: String) -> BankRow {
        var row = TransitCard.easycard.rows(tables: [[["交易日期", "交易類別", "交易金額"], [day, "自動加值", "500"]]])[0]
        row.transferFrom = from
        return row
    }

    func testAPairedDebitTakesNoSecondTopUp() throws {
        var (b, l, bank, card) = try book()
        try b.importBankRows([cardDay("2026/12/02", bank)], ledgerId: l, accountId: card)
        try b.importBankRows([debit("2026-12-03")], ledgerId: l, accountId: bank)
        try b.importBankRows([cardDay("2026/12/04", bank)], ledgerId: l, accountId: card)
        XCTAssertEqual(try b.importBankRows([debit("2026-12-03"), debit("2026-12-05")], ledgerId: l, accountId: bank), 0)
        XCTAssertEqual(b.transactions.map(\.kind), [.transfer, .transfer])
    }

    func testUnrelatedDebitIsKeptAndDeletingATransferReleasesItsDebit() throws {
        var (b, l, bank, card) = try book()
        try b.importBankRows([topUp(bank)], ledgerId: l, accountId: card)
        let rent = BankRow(id: "bank-hncb-rent", dayKey: "2026-12-04", amountMinor: -50000, summary: "房東轉帳")
        XCTAssertEqual(b.doubtfulTopUps([rent], accountId: bank), ["bank-hncb-rent"])
        XCTAssertEqual(try b.importBankRows([rent], ledgerId: l, accountId: bank), 1)
        try b.importBankRows([debit("2026-12-03")], ledgerId: l, accountId: bank)
        try b.deleteTransaction(id: b.transactions[0].id)
        // The debit came back by itself.
        XCTAssertEqual(b.transactions.map(\.kind), [.expense, .expense])
        XCTAssertEqual(try b.importBankRows([debit("2026-12-03")], ledgerId: l, accountId: bank), 0)
    }

    func testDiscardedIsNotBookedByItself() {
        var pending = PendingImports()
        let row = debit("2026-12-03")
        pending.add([row], accountId: "a", book: LedgerBook())
        pending.discard(bank: [row.id + "-a"], invoices: [])
        XCTAssertTrue(pending.wanted([row], accountId: "a").isEmpty)
    }

    func testBankDomainAndSteps() {
        XCTAssertEqual(CustomBank(name: "x", url: "https://www.bank.com.hk").domain, "bank.com.hk")
        XCTAssertFalse(CustomBank.isSafeStep("活期存款0123456789"))
    }

    func testForeignCurrencyCSVKeepsItsCurrency() throws {
        var (b, l, bank, _) = try book()
        try b.setRate(currency: "USD", rate: 32)
        let csv = b.exportCSV(ledgerId: l)
        var other = LedgerBook()
        try other.addLedger(name: "x")
        let line = "支出,2026-12-01 10:00,美金,x,USD,-100,0,,,,,,,,32"
        _ = try other.importCSV(csv.split(separator: "\n")[0] + "\n" + line, ledgerId: other.ledgers[0].id)
        XCTAssertEqual(other.accounts.first { $0.name == "美金" }?.currencyCode, "USD")
        XCTAssertEqual(other.rate(of: "USD"), 32)
        XCTAssertFalse(bank.isEmpty)
    }

    func testEqualRowsOfOnePageSurviveMerge() {
        let header = ["交易日期", "交易金額"]
        let page = TransitCard.icash.rows(tables: [[header, ["2026/12/01", "15"], ["2026/12/01", "15"]]])
        XCTAssertEqual(BankRow.merge([], page).count, 2)
        XCTAssertEqual(BankRow.merge(BankRow.merge([], page), page).count, 2)
    }

    func testOneCardPaymentShownTwiceWithATopUp() throws {
        var (b, l, bank, card) = try book()
        try b.importBankRows([topUp(bank)], ledgerId: l, accountId: card)
        let used = BankRow(id: "bank-hncb-u", dayKey: "2026-12-02", amountMinor: -50000, summary: "簽帳扣 悠遊卡加值")
        let record = BankRow(id: "bank-hncb-r", dayKey: "2026-12-02", amountMinor: -50000, summary: "刷卡 悠遊卡加值",
                             isCardRecord: true)
        XCTAssertEqual(try b.importBankRows([used, record], ledgerId: l, accountId: bank), 0)
    }

    func testRevokingTheCardBatchReturnsTheDebitAndRestoringPairsAgain() throws {
        var (b, l, bank, card) = try book()
        try b.importBankRows([debit("2026-12-03")], ledgerId: l, accountId: bank)
        try b.importBankRows([topUp(bank)], ledgerId: l, accountId: card)
        let transfer = b.transactions[0].id
        try b.revokeImports(ids: [transfer])
        XCTAssertEqual(b.transactions.map(\.kind), [.expense])
        try b.restoreImports(ids: [transfer])
        XCTAssertEqual(b.transactions.map(\.kind), [.transfer])
    }
}
