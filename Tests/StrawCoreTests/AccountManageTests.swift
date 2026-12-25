import XCTest
@testable import StrawCore

final class AccountManageTests: XCTestCase {
    func testDeleteUnusedAndUsedAccounts() throws {
        var b = LedgerBook()
        try b.addLedger(id: "L", name: "L")
        _ = try b.addAccount(ledgerId: "L", name: "A", openingMinor: 1_000, id: "A")
        _ = try b.addAccount(ledgerId: "L", name: "B", id: "B")
        b.seedDefaults(ledgerId: "L")
        let food = b.categories.first { $0.kind == .expense }!.id
        try b.saveTransaction(id: "t", ledgerId: "L", kind: .expense, accountId: "A", categoryId: food,
                              amountMajor: 1, dayKey: "2027-03-01")
        try b.deleteAccount(id: "B")
        XCTAssertNil(b.accounts.first { $0.id == "B" })
        try b.deleteAccount(id: "A")
        XCTAssertEqual(b.accounts.first?.deleted, true)
        XCTAssertEqual(b.accounts.first?.isArchived, true)
        XCTAssertEqual(b.transactions.count, 1)
    }

    func testGroupOrderAndRename() throws {
        var b = LedgerBook()
        try b.addLedger(id: "L", name: "L")
        for (id, group) in [("1", "x"), ("2", "y"), ("3", "x")] {
            var profile = AccountProfile(name: id, group: group)
            profile.currency = "TWD"
            _ = try b.saveAccount(id: id, ledgerId: "L", profile: profile)
        }
        b.setAccountGroupOrder(ledgerId: "L", ["y", "x"])
        XCTAssertEqual(b.orderedAccounts(ledgerId: "L").map(\.id), ["2", "1", "3"])
        try b.renameAccountGroup(ledgerId: "L", from: "y", to: "z")
        XCTAssertEqual(b.orderedAccounts(ledgerId: "L").map(\.id), ["2", "1", "3"])
    }
}
