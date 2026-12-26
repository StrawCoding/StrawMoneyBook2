import XCTest
@testable import StrawCore

final class LearningTests: XCTestCase {
    func testLearnsWhatIsClaimedBack() throws {
        var b = LedgerBook()
        let ledger = try b.addLedger(name: "個人").id
        let account = try b.addAccount(ledgerId: ledger, name: "華南", openingMinor: 0).id
        let ride = try b.addCategory(ledgerId: ledger, name: "交通", kind: .expense).id
        let food = try b.addCategory(ledgerId: ledger, name: "飲食", kind: .expense).id
        for i in 0..<12 {
            var claimed = Transaction(id: "r\(i)", ledgerId: ledger, accountId: account, categoryId: ride, kind: .expense,
                                      amountMinor: -16000, dayKey: "2026-11-02", note: "高鐵車票")
            claimed.isReimbursable = true
            b.append(claimed)
            b.append(Transaction(id: "f\(i)", ledgerId: ledger, accountId: account, categoryId: food, kind: .expense,
                                 amountMinor: -9000, dayKey: "2026-11-03", note: "麥當勞"))
        }
        let rows = BankRow.huaNan(tables: [[
            ["交易日期", "摘要", "支出金額"],
            ["115/12/01", "高鐵車票", "160"],
            ["115/12/01", "麥當勞", "90"],
        ]])
        try b.importBankRows(rows, ledgerId: ledger, accountId: account)
        XCTAssertEqual(b.transactions.suffix(2).map { $0.isReimbursable == true }, [true, false])
    }

    func testClaimSheetsHaveAFreeLimit() {
        XCTAssertEqual(MembershipFeature.claimSheet.freeLimit, 5)
    }
}
