import XCTest
@testable import StrawCore

final class TextHistoryTests: XCTestCase {
    func testSimilarNoteDecidesCategoryAndLedgerDeletionClearsEverything() throws {
        var book = LedgerBook()
        try book.addLedger(id: "l", name: "帳本")
        try book.addLedger(id: "m", name: "另一本")
        try book.saveAccount(id: "cash", ledgerId: "m", profile: AccountProfile(name: "現金"))
        try book.saveCategory(id: "a", ledgerId: "m", profile: CategoryProfile(name: "甲", kind: .expense))
        try book.saveCategory(id: "b", ledgerId: "m", profile: CategoryProfile(name: "乙", kind: .expense))
        try book.saveTransaction(id: "t", ledgerId: "m", kind: .expense, accountId: "cash", categoryId: "b",
                                 amountMajor: 60, dayKey: "2026-03-01", extras: TransactionExtras(note: "巷口手搖杯"))
        let today = CivilDate(dayKey: "2026-03-05")!
        XCTAssertEqual(book.parseEntries("手搖杯 55", ledgerId: "m", today: today).first?.categoryId, "b")
        try book.addAdvance(ledgerId: "m", accountId: "cash", amountMinor: 100, day: "2026-03-02")
        try book.deleteLedger(id: "m")
        XCTAssertEqual(book.advances?.count, 0)
    }
}
