import XCTest
@testable import StrawCore

final class TransferTests: XCTestCase {
    private func book() throws -> LedgerBook {
        var b = LedgerBook()
        _ = try b.addLedger(id: "L", name: "個人")
        try b.saveAccount(id: "A", ledgerId: "L", profile: AccountProfile(name: "現金"))
        try b.saveAccount(id: "B", ledgerId: "L", profile: AccountProfile(name: "銀行", openingMinor: 0))
        _ = try b.addCategory(ledgerId: "L", name: "飲食", kind: .expense, id: "C")
        return b
    }

    func testCSVRoundTrip() throws {
        var b = try book()
        try b.saveTransaction(ledgerId: "L", kind: .expense, accountId: "A", categoryId: "C", amountMajor: 120.5,
                              dayKey: "2027-03-01", extras: TransactionExtras(time: "12:30", note: "=1+1, \"便當\"\n加蛋"))
        try b.saveTransaction(ledgerId: "L", kind: .transfer, accountId: "A", peerAccountId: "B",
                              amountMajor: 500, dayKey: "2027-03-02")
        let csv = b.exportCSV(ledgerId: "L")
        var other = LedgerBook()
        _ = try other.addLedger(id: "N", name: "新")
        let report = try other.importCSV(csv, ledgerId: "N")
        XCTAssertEqual(report, ImportReport(ledgers: 0, accounts: 2, transactions: 2, skipped: 0))
        let cash = other.accounts.first { $0.name == "現金" }!.id
        XCTAssertEqual(other.balance(accountId: cash), b.balance(accountId: "A"))
        XCTAssertEqual(other.transactions.first?.note, "'=1+1, \"便當\"\n加蛋")
        XCTAssertThrowsError(try other.importCSV("a,b\n1,2", ledgerId: "N"))
    }

    func testSMBBackupKeepsBalances() throws {
        let json = """
        {"tables":{"ledgers":[{"id":"x","name":"舊帳本"}],
        "account_groups":[{"id":"g","name":"現金"}],
        "accounts":[{"id":"a","group_id":"g","name":"錢包","opening_balance_minor":10000},
                    {"id":"b","group_id":"g","name":"銀行","opening_balance_minor":0}],
        "categories":[{"id":"c","name":"飲食","kind":"expense"}],
        "transactions":[
         {"id":"1","type":"expense","account_id":"a","category_id":"c","amount_minor":-500,"occurred_at":"2027-03-01T17:00:00.000Z"},
         {"id":"2","type":"transfer","transfer_group_id":"t","account_id":"a","amount_minor":-1015,"occurred_at":"2027-03-02T01:00:00Z"},
         {"id":"3","type":"transfer","transfer_group_id":"t","account_id":"b","amount_minor":1000,"occurred_at":"2027-03-02T01:00:00Z"},
         {"id":"4","type":"expense","account_id":"a","category_id":"c","amount_minor":-9,"occurred_at":"2027-03-01T00:00:00Z","deleted_at":"2027-03-02"}]}}
        """
        var b = try book()
        let report = try b.importSMBBackup(Data(json.utf8), timeZone: TimeZone(identifier: "Asia/Taipei")!)
        XCTAssertEqual(report, ImportReport(ledgers: 1, accounts: 2, transactions: 2, skipped: 0))
        let wallet = b.accounts.first { $0.name == "錢包" && $0.ledgerId != "L" }!.id
        let bank = b.accounts.first { $0.name == "銀行" && $0.ledgerId != "L" }!.id
        XCTAssertEqual(b.balance(accountId: wallet), 10_000 - 500 - 1_015)
        XCTAssertEqual(b.balance(accountId: bank), 1_000)
        XCTAssertEqual(b.transactions.first { $0.kind == .expense }?.dayKey, "2027-03-02")
        let before = b
        XCTAssertThrowsError(try b.importSMBBackup(Data("{}".utf8)))
        XCTAssertEqual(b, before)
    }
}
