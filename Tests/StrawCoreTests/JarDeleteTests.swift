import XCTest
@testable import StrawCore

final class JarDeleteTests: XCTestCase {
    func testOnlyAnEmptyJarIsDeleted() throws {
        var b = LedgerBook()
        let ledger = try b.addLedger(name: "個人").id
        let account = try b.addAccount(ledgerId: ledger, name: "旅行", openingMinor: 100).id
        try b.saveJar(SavingsJar(id: account, ledgerId: ledger), name: "旅行", includeInAssets: true)
        XCTAssertThrowsError(try b.deleteJar(id: account))
        XCTAssertEqual(b.jars?.count, 1)
        let empty = try b.addAccount(ledgerId: ledger, name: "空筒", openingMinor: 0).id
        try b.saveJar(SavingsJar(id: empty, ledgerId: ledger), name: "空筒", includeInAssets: true)
        try b.deleteJar(id: empty)
        XCTAssertEqual(b.jars?.map(\.id), [account])
        XCTAssertFalse(b.accounts.contains { $0.id == empty })
    }
}
