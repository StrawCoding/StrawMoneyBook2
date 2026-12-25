import Foundation
import XCTest
@testable import StrawCore

final class HomeFeedTests: XCTestCase {
    private func d(_ key: String) -> CivilDate { CivilDate(dayKey: key)! }

    private func book() throws -> LedgerBook {
        var b = LedgerBook()
        _ = try b.addLedger(id: "L", name: "個人")
        _ = try b.addAccount(ledgerId: "L", name: "現金", openingMinor: 10_000, id: "A")
        _ = try b.addAccount(ledgerId: "L", name: "銀行", id: "B")
        _ = try b.addCategory(ledgerId: "L", name: "飲食", kind: .expense, id: "C")
        return b
    }

    func testRangesAndSteps() {
        let jan31 = d("2027-01-31")
        XCTAssertEqual(HomeFeed.range(.month, anchor: jan31, payDay: nil), DayRange(start: d("2027-01-01"), end: jan31))
        XCTAssertEqual(HomeFeed.step(.month, anchor: jan31, payDay: nil, by: 1), d("2027-02-01"))
        XCTAssertEqual(HomeFeed.range(.month, anchor: d("2027-03-03"), payDay: 5), DayRange(start: d("2027-02-05"), end: d("2027-03-04")))
        XCTAssertEqual(HomeFeed.step(.month, anchor: d("2027-03-03"), payDay: 5, by: -1), d("2027-02-04"))
        XCTAssertEqual(HomeFeed.step(.year, anchor: d("2028-02-29"), payDay: nil, by: 1), d("2029-02-28"))
        XCTAssertEqual(HomeFeed.step(.day, anchor: d("2027-03-01"), payDay: nil, by: -1), d("2027-02-28"))
        XCTAssertEqual(HomeFeed.title(.month, anchor: jan31, payDay: nil), "2027 年 1 月")
        XCTAssertEqual(HomeFeed.title(.month, anchor: d("2027-03-03"), payDay: 5), "2027-02-05–2027-03-04")
    }

    func testTransferMovesBalanceButIsNotIncomeOrExpense() throws {
        var b = try book()
        try b.saveTransaction(id: "t", ledgerId: "L", kind: .transfer, accountId: "A", peerAccountId: "B",
                              amountMajor: 30, dayKey: "2027-03-01")
        XCTAssertEqual(b.balance(accountId: "A"), 7_000)
        XCTAssertEqual(b.balance(accountId: "B"), 3_000)
        let all = HomeFeed.range(.all, anchor: d("2027-03-01"), payDay: nil)
        XCTAssertEqual(b.summary(ledgerId: "L", in: all).netMinor, 0)
        XCTAssertEqual(HomeFeed.groups(b.transactions(ledgerId: "L", in: all), in: b).first?.expenseMinor, 0)
        XCTAssertThrowsError(try b.saveTransaction(ledgerId: "L", kind: .transfer, accountId: "A", peerAccountId: "A",
                                                   amountMajor: 1, dayKey: "2027-03-01"))
    }

    func testEditKeepsIdAndGroupsSortByTime() throws {
        var b = try book()
        try b.saveTransaction(id: "late", ledgerId: "L", kind: .expense, accountId: "A", categoryId: "C",
                              amountMajor: 1, dayKey: "2027-03-01", extras: TransactionExtras(time: "20:00"))
        try b.saveTransaction(id: "early", ledgerId: "L", kind: .expense, accountId: "A", categoryId: "C",
                              amountMajor: 2, dayKey: "2027-03-01", extras: TransactionExtras(time: "07:30"))
        try b.saveTransaction(id: "late", ledgerId: "L", kind: .expense, accountId: "B", categoryId: "C",
                              amountMajor: 5, dayKey: "2027-03-01", extras: TransactionExtras(time: "21:00"))
        let rows = b.transactions(ledgerId: "L", in: HomeFeed.range(.day, anchor: d("2027-03-01"), payDay: nil))
        XCTAssertEqual(rows.map(\.id), ["late", "early"])
        XCTAssertEqual(b.transactions.count, 2)
        XCTAssertEqual(HomeFeed.groups(rows, in: b)[0].expenseMinor, 700)
    }

    /// A file written by build 1.1 (version 1, no optional fields) must still load.
    func testVersionOneFileStillLoads() throws {
        let json = #"{"version":1,"ledgers":[{"id":"L","name":"個人"}],"accounts":[{"id":"A","ledgerId":"L","name":"現金","openingMinor":0}],"categories":[{"id":"C","ledgerId":"L","name":"餐飲","kind":"expense"}],"transactions":[{"id":"x","ledgerId":"L","accountId":"A","categoryId":"C","kind":"expense","amountMinor":-100,"dayKey":"2026-12-25","note":""}]}"#
        let old = try JSONDecoder().decode(LedgerBook.self, from: Data(json.utf8))
        XCTAssertEqual(old.transactions.first?.kind, .expense)
        XCTAssertNil(old.transactions.first?.time)
    }
}
