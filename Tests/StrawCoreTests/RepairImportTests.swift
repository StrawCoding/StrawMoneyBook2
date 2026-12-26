import XCTest
@testable import StrawCore

final class RepairImportTests: XCTestCase {
    private let backup = Data("""
    {"tables":{
      "ledgers":[{"id":"l","name":"個人"}],
      "accounts":[{"id":"a","name":"現金","opening_balance_minor":100000}],
      "categories":[{"id":"c","name":"飲食","kind":"expense","default_include_in_analysis":0}],
      "transactions":[
        {"id":"t1","type":"expense","account_id":"a","category_id":"c","amount_minor":-5000,"occurred_at":"2026-12-01","note":"午餐"},
        {"id":"t2","type":"expense","account_id":"a","category_id":"c","amount_minor":-5000,"occurred_at":"2026-12-01","note":"晚餐"},
        {"id":"t3","type":"expense","account_id":"a","category_id":"c","amount_minor":-20000,"occurred_at":"2026-12-02"}
      ],
      "loans":[{"id":"n","counterparty_id":"p","direction":"lend","principal_minor":30000,"start_date":"2026-12-03"}],
      "counterparties":[{"id":"p","name":"小明"}]
    }}
    """.utf8)

    func testAddsOnlyWhatIsMissing() throws {
        var b = LedgerBook()
        _ = try b.importSMBBackup(backup)
        let ledger = b.ledgers[0].id
        let same = b
        XCTAssertTrue(try b.repairSMBBackup(backup, into: ledger).isEmpty)
        XCTAssertEqual(b.transactions.count, same.transactions.count)

        // One of two look-alike entries is gone, one was edited, and the loan is gone.
        try b.deleteTransaction(id: try XCTUnwrap(b.transactions.first { $0.note == "晚餐" }).id)
        let third = try XCTUnwrap(b.transactions.firstIndex { $0.dayKey == "2026-12-02" })
        b.transactions[third].note = "改過"
        b.loans = []
        b.categories[0].defaultInAnalysis = nil
        let report = try b.repairSMBBackup(backup, into: ledger)
        XCTAssertEqual(report.added, ["tx": 1, "loan": 1])
        XCTAssertEqual(report.filled, 1)
        XCTAssertEqual(b.categories[0].defaultInAnalysis, false)
        XCTAssertEqual(b.transactions.filter { $0.note == "晚餐" }.count, 1)
        XCTAssertEqual(b.transactions.filter { $0.note == "改過" }.count, 1)
        XCTAssertEqual(b.transactions.count, same.transactions.count)
        XCTAssertEqual(b.loans?.count, 1)
        XCTAssertEqual(b.accounts.count, 1)
        XCTAssertTrue(try b.repairSMBBackup(backup, into: ledger).isEmpty)
    }

    func testCSVSkipsRowsAlreadyThere() throws {
        var b = LedgerBook()
        _ = try b.importSMBBackup(backup)
        let ledger = b.ledgers[0].id
        let csv = b.exportCSV(ledgerId: ledger)
        XCTAssertTrue(try b.repairCSV(csv, ledgerId: ledger).isEmpty)
        let before = b.transactions.count
        try b.deleteTransaction(id: try XCTUnwrap(b.transactions.first { $0.note == "午餐" }).id)
        XCTAssertEqual(try b.repairCSV(csv, ledgerId: ledger).added, ["tx": 1])
        XCTAssertEqual(b.transactions.count, before)
    }

    func testRenamedAccountIsNotAddedAgain() throws {
        var b = LedgerBook()
        _ = try b.importSMBBackup(backup)
        let ledger = b.ledgers[0].id
        let csv = b.exportCSV(ledgerId: ledger)
        b.accounts[0].name = "錢包"
        let balance = b.balance(accountId: b.accounts[0].id)
        XCTAssertTrue(try b.repairSMBBackup(backup, into: ledger).isEmpty)
        XCTAssertTrue(try b.repairCSV(csv, ledgerId: ledger).isEmpty)
        XCTAssertEqual(b.accounts.count, 1)
        XCTAssertEqual(b.balance(accountId: b.accounts[0].id), balance)
    }

    func testReportListsBalanceChanges() throws {
        var b = LedgerBook()
        _ = try b.importSMBBackup(backup)
        let ledger = b.ledgers[0].id
        let account = b.accounts[0].id
        let balance = try XCTUnwrap(b.balance(accountId: account))
        try b.deleteTransaction(id: try XCTUnwrap(b.transactions.first { $0.note == "午餐" }).id)
        let report = try b.repairSMBBackup(backup, into: ledger)
        XCTAssertEqual(report.balances, [.init(name: "現金", before: balance + 5000, after: balance)])
        XCTAssertEqual(report.entries.map(\.note), ["午餐"])
    }

    func testTwoAccountsWithOneNameNeverSwap() throws {
        let twins = Data("""
        {"tables":{
          "ledgers":[{"id":"l","name":"個人"}],
          "accounts":[{"id":"a","name":"華南","opening_balance_minor":1000},{"id":"b","name":"華南"}],
          "categories":[{"id":"c","name":"飲食","kind":"expense"}],
          "transactions":[
            {"id":"t1","type":"expense","account_id":"a","category_id":"c","amount_minor":-100,"occurred_at":"2026-12-01"},
            {"id":"t2","type":"expense","account_id":"a","category_id":"c","amount_minor":-200,"occurred_at":"2026-12-02"}
          ]
        }}
        """.utf8)
        // The pairing order follows random ids, so one run proves little.
        for _ in 0..<40 {
            var b = LedgerBook()
            _ = try b.importSMBBackup(twins)
            XCTAssertTrue(try b.repairSMBBackup(twins, into: b.ledgers[0].id).isEmpty)
        }
    }
}
