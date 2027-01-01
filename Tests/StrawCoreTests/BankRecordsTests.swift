import Foundation
import XCTest
@testable import StrawCore

final class BankRecordsTests: XCTestCase {
    private var b = LedgerBook()
    private var ledger = "", bank = ""
    private let today = CivilDate(year: 2026, month: 12, day: 10)

    override func setUpWithError() throws {
        b = LedgerBook()
        ledger = try b.addLedger(name: "個人").id
        bank = try b.addAccount(ledgerId: ledger, name: "華南", openingMinor: 100_000).id
    }

    private let tables = [[["交易日期", "摘要", "支出金額", "存入金額", "餘額"],
                           ["2026/12/01", "提款", "100", "", "900"],
                           ["2026/12/02", "轉入", "", "50", "950"]]]

    func testAvailableBalanceBesideItsLabelOrInItsColumn() {
        XCTAssertEqual(BankRow.availableBalance(tables: [[["帳面餘額", "1,000"], ["可用餘額", "900"]]], account: "1"), 90_000)
        let list = [["帳號", "帳面餘額", "可用餘額"], ["111-22-333", "1,000", "900"], ["444-55-666", "70", "60"]]
        XCTAssertEqual(BankRow.availableBalance(tables: [list], account: "44455666"), 6_000)
        XCTAssertNil(BankRow.availableBalance(tables: [list], account: "999"))
        XCTAssertNil(BankRow.availableBalance(tables: tables, account: "1"))
    }

    func testCardRefundIsTiedToItsPurchaseAndBookedOnce() throws {
        let rows = [BankRow(id: "bank-hncb-buy", dayKey: "2026-12-01", amountMinor: -5_000, summary: "刷卡 店"),
                    BankRow(id: "bank-hncb-back", dayKey: "2026-12-03", amountMinor: 5_000, summary: "簽帳退款 店")]
        var other = b
        _ = try other.autoImportBankRows(rows, ledgerId: ledger, accountId: bank)
        _ = try b.importBankRows(rows, ledgerId: ledger, accountId: bank)
        for var book in [b, other] {
            let buy = "bank-hncb-buy-" + bank
            XCTAssertEqual(book.refund(of: buy)?.amountMinor, 5_000)
            XCTAssertEqual(book.transactions.count, 2)
            XCTAssertEqual(book.balance(accountId: bank), 100_000)
            XCTAssertEqual(try book.importBankRows(rows, ledgerId: ledger, accountId: bank), 0)
        }
    }

    func testAccountAdvanceLinesAreNeitherBookedNorListed() throws {
        let line = BankRow(id: "bank-hncb-adv", dayKey: "2026-12-03", amountMinor: -5_000, summary: "簽帳扣 店")
        XCTAssertEqual(try b.autoImportBankRows([line], ledgerId: ledger, accountId: bank).added, 0)
        var pending = PendingImports()
        pending.add([line], accountId: bank, book: b)
        XCTAssertEqual(pending.count + pending.excludedCount, 0)
    }

    func testDepositMarkedAsClaimPaymentIsTakenOverByTheSheet() throws {
        try b.createClaim(id: "c", ledgerId: ledger, title: "出差", transactionIds: [],
                          lines: [ClaimLine(id: "l", title: "車資", amountMinor: 5_000)], day: "2026-12-01")
        let line = BankRow(id: "bank-hncb-in", dayKey: "2026-12-03", amountMinor: 5_000, summary: "轉入")
        _ = try b.importBankRows([line], ledgerId: ledger, accountId: bank)
        try b.receiveClaim(claimId: "c", byImport: "bank-hncb-in-" + bank)
        XCTAssertEqual(b.balance(accountId: bank), 105_000)
        XCTAssertEqual(b.claimRemaining(b.claims![0]), 0)
        XCTAssertEqual(try b.importBankRows([line], ledgerId: ledger, accountId: bank), 0)
    }

    func testCoverageJoinsOnlyTouchingRanges() throws {
        func day(_ d: String) -> CivilDate { CivilDate(dayKey: d)! }
        let map = ["n": bank]
        let range = DayRange(start: day("2026-12-01"), end: day("2026-12-31"))
        var records = BankRecords()
        XCTAssertFalse(records.covers(range, accountIds: [bank], mapping: map, today: day("2027-01-01")))
        records.cover(bankAccount: "n", accountId: bank, from: day("2026-12-01"), to: day("2026-12-10"))
        records.cover(bankAccount: "n", accountId: bank, from: day("2026-12-11"), to: day("2027-01-01"))
        XCTAssertTrue(records.covers(range, accountIds: [bank], mapping: map, today: day("2027-01-01")))
        records.cover(bankAccount: "n", accountId: bank, from: day("2027-01-05"), to: day("2027-01-06"))
        XCTAssertFalse(records.covers(range, accountIds: [bank], mapping: map, today: day("2027-01-06")))
        let again = try JSONDecoder().decode(BankRecords.self, from: JSONEncoder().encode(records))
        XCTAssertEqual(again, records)
    }

    func testCardRecordBooksThePurchaseWhenTheStatementDoesNot() throws {
        let advance = BankRow(id: "bank-hncb-a", dayKey: "2026-12-20", amountMinor: -700, summary: "簽帳扣 店")
        let record = BankRow(id: "bank-hncb-r", dayKey: "2026-12-23", amountMinor: -700, summary: "簽章金融卡交易", isCardRecord: true)
        XCTAssertEqual(try b.autoImportBankRows([advance, record], ledgerId: ledger, accountId: bank).added, 1)
        let swipe = BankRow(id: "bank-hncb-s", dayKey: "2026-12-20", amountMinor: -700, summary: "刷卡 店")
        XCTAssertEqual(try b.autoImportBankRows([swipe], ledgerId: ledger, accountId: bank).added, 0)
        XCTAssertEqual(b.balance(accountId: bank), 99_300)
    }

    func testStatementWinsOverTheCardRecordInOneBatch() throws {
        let rows = [BankRow(id: "bank-hncb-a", dayKey: "2026-12-20", amountMinor: -700, summary: "簽帳扣 店"),
                    BankRow(id: "bank-hncb-r", dayKey: "2026-12-23", amountMinor: -700, summary: "簽章金融卡交易", isCardRecord: true),
                    BankRow(id: "bank-hncb-s", dayKey: "2026-12-20", amountMinor: -700, summary: "刷卡 店")]
        XCTAssertEqual(try b.autoImportBankRows(rows, ledgerId: ledger, accountId: bank).added, 1)
        XCTAssertEqual(b.transactions.last?.note, "刷卡 店")
    }

    func testTwoEqualRefundsAreBothBookedAndStay() throws {
        let buys = [BankRow(id: "bank-hncb-1", dayKey: "2026-12-01", amountMinor: -100, summary: "刷卡 甲"),
                    BankRow(id: "bank-hncb-2", dayKey: "2026-12-02", amountMinor: -100, summary: "刷卡 乙")]
        _ = try b.autoImportBankRows(buys, ledgerId: ledger, accountId: bank)
        let backs = [BankRow(id: "bank-hncb-3", dayKey: "2026-12-05", amountMinor: 100, summary: "刷卡 甲退貨"),
                     BankRow(id: "bank-hncb-4", dayKey: "2026-12-05", amountMinor: 100, summary: "刷卡 乙退貨")]
        XCTAssertEqual(try b.autoImportBankRows(backs, ledgerId: ledger, accountId: bank).added, 2)
        XCTAssertEqual(b.balance(accountId: bank), 100_000)
        // Deleting a wrong one gives its line back.
        let refund = b.transactions.first { $0.id.hasPrefix("refund-") }!
        try b.deleteTransaction(id: refund.id)
        XCTAssertEqual(b.balance(accountId: bank), 100_000)
    }

    func testReversedTransferIsNotACardRefund() throws {
        _ = try b.autoImportBankRows([BankRow(id: "bank-hncb-1", dayKey: "2026-12-01", amountMinor: -100, summary: "刷卡 甲")],
                                     ledgerId: ledger, accountId: bank)
        let back = BankRow(id: "bank-hncb-2", dayKey: "2026-12-03", amountMinor: 100, summary: "轉帳沖正")
        XCTAssertEqual(try b.autoImportBankRows([back], ledgerId: ledger, accountId: bank).added, 0)
    }

    func testRemovingAClaimReceiptGivesTheDepositBack() throws {
        try b.createClaim(id: "c", ledgerId: ledger, title: "出差", transactionIds: [],
                          lines: [ClaimLine(id: "l", title: "車資", amountMinor: 5_000)], day: "2026-12-01")
        let line = BankRow(id: "bank-hncb-in", dayKey: "2026-12-03", amountMinor: 5_000, summary: "轉入")
        _ = try b.importBankRows([line], ledgerId: ledger, accountId: bank)
        try b.receiveClaim(claimId: "c", byImport: "bank-hncb-in-" + bank)
        try b.deleteClaim(id: "c")
        XCTAssertEqual(b.balance(accountId: bank), 105_000)
        XCTAssertEqual(b.transactions.map(\.id), ["bank-hncb-in-" + bank])
    }

    func testTopUpAdvanceKeepsItsTransferWhenTheRecordPostsLate() throws {
        let card = try b.addAccount(ledgerId: ledger, name: "悠遊", openingMinor: 0).id
        b.append(Transaction(id: "card-easycard-1", ledgerId: ledger, accountId: bank, categoryId: "", kind: .transfer,
                             amountMinor: 500, dayKey: "2026-12-10", note: "加值", peerAccountId: card))
        let rows = [BankRow(id: "bank-hncb-a", dayKey: "2026-12-10", amountMinor: -500, summary: "簽帳扣 悠遊卡加值"),
                    BankRow(id: "bank-hncb-r", dayKey: "2026-12-14", amountMinor: -500, summary: "簽章金融卡交易", isCardRecord: true)]
        XCTAssertEqual(try b.autoImportBankRows(rows, ledgerId: ledger, accountId: bank).added, 0)
        XCTAssertEqual(try b.autoImportBankRows(rows, ledgerId: ledger, accountId: bank).added, 0)
        XCTAssertEqual(b.balance(accountId: bank), 99_500)
    }

    func testDeletingAPurchaseAndItsRefundTogetherLeavesNothing() throws {
        _ = try b.autoImportBankRows([BankRow(id: "bank-hncb-1", dayKey: "2026-12-01", amountMinor: -100, summary: "刷卡 甲")],
                                     ledgerId: ledger, accountId: bank)
        _ = try b.autoImportBankRows([BankRow(id: "bank-hncb-2", dayKey: "2026-12-03", amountMinor: 100, summary: "簽帳退款")],
                                     ledgerId: ledger, accountId: bank)
        XCTAssertEqual(b.transactions.count, 2)
        XCTAssertEqual(b.deleteTransactions(ids: Set(b.transactions.map(\.id))), 0)
        XCTAssertEqual(b.transactions, [])
        try b.restoreImports(ids: ["bank-hncb-1-" + bank])
        XCTAssertEqual(b.balance(accountId: bank), 100_000)
    }

    func testRefundWithNoPurchaseWaits() throws {
        let row = BankRow(id: "bank-hncb-back", dayKey: "2026-12-03", amountMinor: 5_000, summary: "簽帳退款 店")
        XCTAssertEqual(try b.autoImportBankRows([row], ledgerId: ledger, accountId: bank).added, 0)
        XCTAssertTrue(b.transactions.isEmpty)
    }

    func testMismatchSkipAndMute() throws {
        var records = BankRecords()
        records.note(bankAccount: "123", accountId: bank, minor: 95_000, today: today)
        let mapping = ["123": bank]
        let found = records.mismatches(book: b, mapping: mapping, today: today)
        XCTAssertEqual(found.map(\.bookMinor), [100_000])
        // Yesterday's figure says nothing about today.
        XCTAssertEqual(records.mismatches(book: b, mapping: mapping, today: today.adding(days: 1)), [])
        records.skip(found[0])
        XCTAssertEqual(records.mismatches(book: b, mapping: mapping, today: today), [])
        records.note(bankAccount: "123", accountId: bank, minor: 90_000, today: today)
        XCTAssertEqual(records.mismatches(book: b, mapping: mapping, today: today).count, 1)
        records.mute(bank)
        XCTAssertEqual(records.mismatches(book: b, mapping: mapping, today: today), [])
    }

    func testAuditFileCarriesTheBankLinesAndOffersTheMissingOnes() throws {
        var records = BankRecords()
        let rows = BankRow.huaNan(tables: tables)
        records.keep(rows, accountId: bank, today: today)
        records.keep(rows, accountId: bank, today: today)
        XCTAssertEqual(records.lines.count, 2)
        _ = try b.importBankRows([rows[0]], ledgerId: ledger, accountId: bank)
        let export = try b.auditExport(ledgerId: ledger,
                                       range: DayRange(start: CivilDate(year: 2026, month: 12, day: 1), end: today),
                                       pending: PendingImports(), today: today, bankRecords: records, id: "X")
        XCTAssertTrue(export.text.contains("銀行原始明細"))
        XCTAssertEqual(export.session.bank.count, 1)
        XCTAssertEqual(export.session.bank["b1"]?.row.id, rows[1].id)
    }

    func testThrownAwayLinesAreNotOfferedToTheAudit() throws {
        var records = BankRecords()
        let rows = BankRow.huaNan(tables: tables)
        records.keep(rows, accountId: bank, today: today)
        var pending = PendingImports()
        pending.add(rows, accountId: bank, book: b)
        pending.discard(bank: [rows[0].id + "-" + bank], invoices: [])
        pending.discard(bank: [], invoices: [])
        var empty = PendingImports()
        empty.discard(bank: [rows[0].id + "-" + bank], invoices: [])
        let export = try b.auditExport(ledgerId: ledger,
                                       range: DayRange(start: CivilDate(year: 2026, month: 12, day: 1), end: today),
                                       pending: empty, today: today, bankRecords: records, id: "X")
        XCTAssertEqual(export.session.bank.values.map(\.row.id), [rows[1].id])
    }
}
