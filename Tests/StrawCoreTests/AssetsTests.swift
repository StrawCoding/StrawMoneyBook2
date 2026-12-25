import XCTest
@testable import StrawCore

final class AssetsTests: XCTestCase {
    private func book() throws -> LedgerBook {
        var b = LedgerBook()
        _ = try b.addLedger(id: "L", name: "個人")
        try b.saveAccount(id: "cash", ledgerId: "L", profile: AccountProfile(name: "現金", openingMinor: 10_000))
        try b.saveAccount(id: "card", ledgerId: "L", profile: AccountProfile(name: "卡", kind: .credit, openingMinor: 3_000))
        try b.saveAccount(id: "over", ledgerId: "L", profile: AccountProfile(name: "透支", openingMinor: -500))
        try b.saveAccount(id: "hidden", ledgerId: "L", profile: AccountProfile(name: "不列入", openingMinor: 9_999, includeInAssets: false))
        _ = try b.addCategory(ledgerId: "L", name: "飲食", kind: .expense, id: "C")
        return b
    }

    func testSummaryFollowsSMB() throws {
        let b = try book()
        // Same as SMB calculateAssetSummary: liabilities are not subtracted from the total.
        XCTAssertEqual(b.assetSummary(ledgerId: "L"), AssetSummary(totalMinor: 10_000, disposableMinor: 10_000, liabilityMinor: 3_500))
    }

    func testHistoryRunningBalanceIncludesTransfers() throws {
        var b = try book()
        try b.saveTransaction(id: "pay", ledgerId: "L", kind: .transfer, accountId: "cash", peerAccountId: "card",
                              amountMajor: 30, dayKey: "2027-03-02")
        try b.saveTransaction(id: "eat", ledgerId: "L", kind: .expense, accountId: "cash", categoryId: "C",
                              amountMajor: 10, dayKey: "2027-03-01")
        XCTAssertEqual(b.history(accountId: "cash").map(\.id), ["pay", "eat"])
        XCTAssertEqual(b.history(accountId: "cash").map(\.balanceAfterMinor), [6_000, 9_000])
        XCTAssertEqual(b.history(accountId: "card").map(\.changeMinor), [3_000])
        XCTAssertEqual(b.balance(accountId: "card"), 0)
    }

    func testEditKeepsArchiveAndRoundTripsProfile() throws {
        var b = try book()
        try b.setArchived(true, accountId: "card")
        var profile = b.accounts.first { $0.id == "card" }!.profile
        XCTAssertEqual(profile.openingMinor, 3_000)
        profile.closeDay = 25
        try b.saveAccount(id: "card", ledgerId: "L", profile: profile)
        XCTAssertTrue(b.accounts.first { $0.id == "card" }!.isArchived)
        XCTAssertEqual(b.assetSummary(ledgerId: "L").liabilityMinor, 500)
        profile.closeDay = 40
        XCTAssertThrowsError(try b.saveAccount(id: "card", ledgerId: "L", profile: profile))
    }
}
