import XCTest
@testable import StrawCore

final class CardStatementTests: XCTestCase {
    func testRepaymentsSettleTheOldestPeriodFirst() throws {
        var book = LedgerBook()
        try book.addLedger(id: "l", name: "帳本")
        try book.saveAccount(id: "cash", ledgerId: "l", profile: AccountProfile(name: "現金", openingMinor: 1_000_000))
        var card = AccountProfile(name: "卡", kind: .credit)
        card.closeDay = 10
        card.dueDay = 25
        card.openingMinor = 1_000
        try book.saveAccount(id: "card", ledgerId: "l", profile: card)
        try book.saveCategory(id: "food", ledgerId: "l", profile: CategoryProfile(name: "餐", kind: .expense))
        for (id, day, amount) in [("a", "2026-01-05", 30.0), ("b", "2026-02-05", 50.0), ("c", "2026-02-20", 20.0)] {
            try book.saveTransaction(id: id, ledgerId: "l", kind: .expense, accountId: "card", categoryId: "food",
                                     amountMajor: amount, dayKey: day)
        }
        try book.saveTransaction(id: "r", ledgerId: "l", kind: .transfer, accountId: "cash", peerAccountId: "card",
                                 amountMajor: 50, dayKey: "2026-02-22")
        let today = CivilDate(dayKey: "2026-02-28")!
        let list = book.cardStatements(accountId: "card", today: today)
        XCTAssertEqual(list.map(\.closeDay.description), ["2026-03-10", "2026-02-10", "2026-01-10"])
        XCTAssertEqual(list.map(\.remainingMinor), [2_000, 4_000, 0])
        XCTAssertEqual(list.map(\.isOpen), [true, false, false])
        XCTAssertTrue(list[1].isOverdue(today: CivilDate(dayKey: "2026-03-26")!))
        XCTAssertEqual(list.reduce(0) { $0 + $1.remainingMinor }, book.cardStatus(accountId: "card", today: today)?.debtMinor)
    }
}
