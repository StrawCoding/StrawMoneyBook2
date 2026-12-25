import XCTest
@testable import StrawCore

final class MembershipTests: XCTestCase {
    func testFreeLimitsBlockOnlyNewItems() throws {
        var b = LedgerBook()
        _ = try b.addLedger(id: "L", name: "個人")
        for i in 0..<3 { _ = try b.addAccount(ledgerId: "L", name: "帳戶\(i)") }
        var next = b
        _ = try next.addAccount(ledgerId: "L", name: "第四個")
        XCTAssertEqual(b.exceededLimit(by: next), .account)
        var renamed = next
        _ = try renamed.addCategory(ledgerId: "L", name: "飲食", kind: .expense)
        XCTAssertNil(next.exceededLimit(by: renamed))
        var second = b
        _ = try second.addLedger(id: "M", name: "公司")
        XCTAssertEqual(b.exceededLimit(by: second), .ledger)
    }
}
