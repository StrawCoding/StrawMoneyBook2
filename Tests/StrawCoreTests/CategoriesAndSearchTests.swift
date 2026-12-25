import XCTest
@testable import StrawCore

final class CategoriesAndSearchTests: XCTestCase {
    private func book() throws -> LedgerBook {
        var b = LedgerBook()
        _ = try b.addLedger(id: "L", name: "個人")
        _ = try b.addAccount(ledgerId: "L", name: "現金", id: "A")
        try b.saveCategory(id: "C", ledgerId: "L", profile: CategoryProfile(name: "飲食", kind: .expense, group: "吃"))
        try b.saveTransaction(id: "t", ledgerId: "L", kind: .expense, accountId: "A", categoryId: "C",
                              amountMajor: 12.05, dayKey: "2027-03-02", extras: TransactionExtras(note: "Lunch 便當"))
        return b
    }

    func testSearch() throws {
        let b = try book()
        for word in ["", "便當", "lunch", "飲食", "現金", "12.05"] {
            XCTAssertEqual(b.search(ledgerId: "L", keyword: word).map(\.id), ["t"], word)
        }
        XCTAssertTrue(b.search(ledgerId: "L", keyword: "晚餐").isEmpty)
        XCTAssertTrue(b.search(ledgerId: "L", keyword: "", from: CivilDate(year: 2027, month: 3, day: 3)).isEmpty)
        XCTAssertTrue(b.search(ledgerId: "X", keyword: "").isEmpty)
    }

    func testCategoryEditKeepsKindAndArchive() throws {
        var b = try book()
        try b.setArchived(true, categoryId: "C")
        try b.saveCategory(id: "C", ledgerId: "L", profile: CategoryProfile(name: "吃飯", kind: .expense))
        XCTAssertTrue(b.categories[0].isArchived)
        XCTAssertNil(b.categories[0].group)
        XCTAssertThrowsError(try b.saveCategory(id: "C", ledgerId: "L", profile: CategoryProfile(name: "x", kind: .income)))
    }

    func testCalendarCells() {
        // 2027-03-01 is a Monday; March has 31 days.
        let cells = CalendarGrid.cells(year: 2027, month: 3)
        XCTAssertNil(cells[0])
        XCTAssertEqual(cells[1], CivilDate(year: 2027, month: 3, day: 1))
        XCTAssertEqual(cells.count, 35)
        XCTAssertEqual(cells.compactMap { $0 }.count, 31)
    }
}
