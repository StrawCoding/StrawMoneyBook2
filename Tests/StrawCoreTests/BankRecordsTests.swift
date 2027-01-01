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

    func testBalanceIsTheOneAfterTheNewestLineWhicheverWayThePageRuns() {
        let rows = BankRow.huaNan(tables: tables)
        XCTAssertEqual(BankRecords.latestBalance(rows), 95_000)
        XCTAssertEqual(BankRecords.latestBalance(rows.reversed()), 95_000)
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
