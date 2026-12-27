import XCTest
@testable import StrawCore

final class TextEntryTests: XCTestCase {
    private let today = CivilDate(year: 2027, month: 3, day: 10)

    private func book() throws -> LedgerBook {
        var b = LedgerBook()
        _ = try b.addLedger(id: "L", name: "個人")
        try b.saveAccount(id: "cash", ledgerId: "L", profile: AccountProfile(name: "現金"))
        try b.saveAccount(id: "bank", ledgerId: "L", profile: AccountProfile(name: "玉山2號"))
        for (id, name, kind) in [("lunch", "午餐", CategoryKind.expense), ("bus", "交通", .expense),
                                 ("other", "其他", .expense), ("pay", "薪資", .income)] {
            _ = try b.addCategory(ledgerId: "L", name: name, kind: kind, id: id)
        }
        return b
    }

    func testParsesDateAmountAccountAndCategory() throws {
        let drafts = try book().parseEntries("昨天午餐120元 現金；3/1 捷運 35+20\n薪水 30,000 玉山2號\n只有文字", ledgerId: "L", today: today)
        XCTAssertEqual(drafts.map(\.amountMinor), [12_000, 5_500, 3_000_000])
        XCTAssertEqual(drafts.map(\.dayKey), ["2027-03-09", "2027-03-01", "2027-03-10"])
        XCTAssertEqual(drafts.map(\.categoryId), ["lunch", "bus", "pay"])
        XCTAssertEqual(drafts.map(\.accountId), ["cash", "cash", "bank"])
        XCTAssertEqual(drafts[2].kind, .income)
    }

    func testReimbursementAndRecordWords() throws {
        let drafts = try book().parseEntries(
            "午餐120 報銷\n交通50 請款\n午餐80 不報銷\n午餐90\n午餐70 報帳 計入預算\n午餐60 不計入收支\n薪水100 報銷",
            ledgerId: "L", today: today)
        XCTAssertEqual(drafts.map(\.isReimbursable), [true, true, false, false, true, false, false])
        XCTAssertEqual(drafts.map(\.includeInBudget), [false, false, true, true, true, true, true])
        XCTAssertEqual(drafts.map(\.includeInAnalysis), [false, false, true, true, false, false, true])
    }

    func testNoteLeavesOutWhatBecameFields() throws {
        let drafts = try book().parseEntries("午餐 牛肉麵 120 可報銷\n交通：計程車 250元 不計入預算 要請款\n午餐80",
                                             ledgerId: "L", today: today)
        XCTAssertEqual(drafts.map(\.note), ["牛肉麵", "計程車", ""])
    }

    func testTransferBetweenTwoNamedAccounts() throws {
        let draft = try book().parseEntries("從玉山2號轉500到現金", ledgerId: "L", today: today)[0]
        XCTAssertEqual(draft.kind, .transfer)
        XCTAssertEqual(draft.accountId, "bank")
        XCTAssertEqual(draft.peerAccountId, "cash")
        XCTAssertEqual(draft.amountMinor, 50_000)
    }

    func testBatchAndLedgerOperations() throws {
        var b = try book()
        try b.saveTransaction(id: "t", ledgerId: "L", kind: .expense, accountId: "cash", categoryId: "lunch",
                              amountMajor: 1, dayKey: "2027-03-01")
        XCTAssertEqual(try b.recategorize(ids: ["t"], categoryId: "pay"), 1)
        XCTAssertEqual(try b.recategorize(ids: ["t"], categoryId: "bus"), 0)
        XCTAssertEqual(b.deleteTransactions(ids: ["t"]), 0)
        XCTAssertThrowsError(try b.deleteLedger(id: "L"))
        _ = try b.addLedger(id: "M", name: "二")
        try b.deleteLedger(id: "L")
        XCTAssertTrue(b.accounts.isEmpty)
    }
}
