import XCTest
@testable import StrawCore

final class SMBRulesTests: XCTestCase {
    private func book() throws -> (LedgerBook, String) {
        var b = LedgerBook()
        _ = try b.addLedger(id: "L", name: "t")
        _ = try b.saveAccount(id: "A", ledgerId: "L", profile: AccountProfile(name: "現金"))
        let food = try b.addCategory(ledgerId: "L", name: "飲食", kind: .expense).id
        return (b, food)
    }

    func testRefundOnceAndFollowsSource() throws {
        var (b, food) = try book()
        try b.saveTransaction(id: "t", ledgerId: "L", kind: .expense, accountId: "A", categoryId: food,
                              amountMajor: 100, dayKey: "2027-03-01")
        XCTAssertThrowsError(try b.addRefund(of: "t", amountMinor: 10_001, dayKey: "2027-03-02"))
        try b.addRefund(of: "t", amountMinor: 4_000, dayKey: "2027-03-02")
        XCTAssertEqual(b.balance(accountId: "A"), -6_000)
        XCTAssertThrowsError(try b.addRefund(of: "t", dayKey: "2027-03-02"))
        try b.deleteTransaction(id: "t")
        XCTAssertEqual(b.balance(accountId: "A"), 0)
    }

    func testJarAcceptsOnlyTransfers() throws {
        var (b, food) = try book()
        try b.saveJar(SavingsJar(id: "J", ledgerId: "L"), name: "旅遊")
        XCTAssertThrowsError(try b.saveTransaction(id: "t", ledgerId: "L", kind: .expense, accountId: "J",
            categoryId: food, amountMajor: 1, dayKey: "2027-03-01"))
        XCTAssertNoThrow(try b.saveTransaction(id: "u", ledgerId: "L", kind: .transfer, accountId: "A",
            peerAccountId: "J", amountMajor: 1, dayKey: "2027-03-01"))
    }

    func testPartialClaimPayment() throws {
        var (b, food) = try book()
        try b.saveTransaction(id: "t", ledgerId: "L", kind: .expense, accountId: "A", categoryId: food,
                              amountMajor: 100, dayKey: "2027-03-01", extras: TransactionExtras(isReimbursable: true))
        try b.createClaim(id: "c", ledgerId: "L", title: "x", transactionIds: ["t"], day: "2027-03-01")
        try b.payClaim(id: "c", accountId: "A", day: "2027-03-02", amountMinor: 3_000)
        XCTAssertEqual(b.unreimbursedMinor(ledgerId: "L"), 0)   // SMB: any receipt marks it reimbursed
        XCTAssertEqual(b.claimRemaining(b.claims![0]), 7_000)
        XCTAssertThrowsError(try b.setClaimStatus(id: "c", to: "rejected"))
        try b.payClaim(id: "c", accountId: "A", day: "2027-03-03")
        XCTAssertEqual(b.balance(accountId: "A"), 0)
        XCTAssertNotNil(b.claims![0].paidDay)
        try b.deleteClaim(id: "c")
        XCTAssertEqual(b.balance(accountId: "A"), -10_000)
    }
}
