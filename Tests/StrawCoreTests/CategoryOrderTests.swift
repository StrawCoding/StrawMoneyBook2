import XCTest
@testable import StrawCore

final class CategoryOrderTests: XCTestCase {
    func testReorderMoveAndRenameGroup() throws {
        var b = LedgerBook()
        let ledger = try b.addLedger(name: "個人").id
        for id in ["a", "b", "c"] { try b.addCategory(ledgerId: ledger, name: id, kind: .expense, id: id) }
        try b.addCategory(ledgerId: ledger, name: "薪水", kind: .income, id: "i")
        b.arrangeCategories(ledgerId: ledger, [(id: "c", group: "生活"), (id: "a", group: ""), (id: "b", group: "生活")])
        XCTAssertEqual(b.categories(ledgerId: ledger, kind: .expense).map(\.id), ["c", "a", "b"])
        XCTAssertEqual(b.categories(ledgerId: ledger, kind: .expense).map(\.group), ["生活", nil, "生活"])
        XCTAssertEqual(b.categories.count, 4)
        b.renameCategoryGroup(ledgerId: ledger, kind: .expense, from: "生活", to: " 日常 ")
        XCTAssertEqual(b.categories(ledgerId: ledger, kind: .expense).map(\.group), ["日常", nil, "日常"])
    }
}
