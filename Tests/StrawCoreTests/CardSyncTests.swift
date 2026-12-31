import XCTest
@testable import StrawCore

final class CardSyncTests: XCTestCase {
    private let today = CivilDate(year: 2026, month: 12, day: 27)
    private let header = ["No.", "消費日", "入帳日", "消費明細", "消費明細", "國別", "幣別", "外幣金額", "新臺幣金額", "卡別/末四碼"]

    private func page(_ lines: [(String, String, String)]) -> [[[String]]] {
        [[header] + lines.enumerated().map { i, line in
            ["\(i + 1)", line.0, "", line.1, line.1, "TW", "TWD", "", line.2, "1234"]
        }]
    }

    private let coffee = ("115/12/20", "某咖啡", "65")
    private let books = ("115/12/21", "某書店", "300")

    private func sync(_ pages: [[[[String]]]]) -> [BankRow] {
        var card = CardSync(ranges: Array(0..<pages.count))
        for tables in pages { _ = card.take(tables, today: today) }
        return card.rows(since: "", today: today)
    }

    private func newBook() throws -> (LedgerBook, String, String) {
        var b = LedgerBook()
        let ledger = try b.addLedger(name: "個人").id
        let account = try b.addAccount(ledgerId: ledger, name: "華南", openingMinor: 0).id
        return (b, ledger, account)
    }

    /// Ids as the released versions made them: one parse per period.
    func testIdsOfEarlierVersionsAreKept() {
        XCTAssertEqual(sync([page([coffee, coffee, books])]).map(\.id),
                       BankRow.huaNan(tables: page([coffee, coffee, books]), today: today).map(\.id))
        // Written down so that a change of the id formula cannot pass unnoticed.
        XCTAssertEqual(sync([page([coffee, coffee])]).map(\.id),
                       ["bank-hncb-cf6c28ed38cd1ed3", "bank-hncb-cf6c27ed38cd1d20"])
    }

    func testEqualPurchasesInTwoPeriodsAreTwo() throws {
        var (b, ledger, account) = try newBook()
        let rows = sync([page([coffee]), page([coffee])])
        XCTAssertEqual(Set(rows.map(\.id)).count, 2)
        XCTAssertEqual(try b.importBankRows(rows, ledgerId: ledger, accountId: account), 2)
        XCTAssertEqual(try b.importBankRows(sync([page([coffee]), page([coffee])]), ledgerId: ledger, accountId: account), 0)
    }

    func testPurchaseBookedEarlierIsNotBookedAgain() throws {
        var (b, ledger, account) = try newBook()
        // Booked by a released version while unposted.
        let old = BankRow.huaNan(tables: page([coffee]), today: today)
        try b.importBankRows(old, ledgerId: ledger, accountId: account)
        // Posted since: now in the current period.
        XCTAssertEqual(b.newBankRows(sync([page([]), page([coffee])]), accountId: account), [])
        // The same period read again.
        XCTAssertEqual(b.newBankRows(sync([page([coffee])]), accountId: account), [])
        // It posted and another like it is unposted: exactly one is new.
        XCTAssertEqual(try b.importBankRows(sync([page([coffee]), page([coffee])]), ledgerId: ledger, accountId: account), 1)
        XCTAssertEqual(b.transactions.count, 2)
    }

    func testDeletedPurchaseStaysOutAndItsTwinComesIn() throws {
        var (b, ledger, account) = try newBook()
        try b.importBankRows(sync([page([coffee])]), ledgerId: ledger, accountId: account)
        try b.revokeImports(ids: Set(b.transactions.map(\.id)))
        XCTAssertEqual(b.newBankRows(sync([page([coffee])]), accountId: account), [])
        XCTAssertEqual(b.newBankRows(sync([page([coffee]), page([coffee])]), accountId: account).count, 1)
    }

    func testPeriodsAreAskedInOrderAndReadOnesAreKept() {
        var card = CardSync(ranges: [0, 2, 3])
        XCTAssertEqual(card.range, 0)
        XCTAssertTrue(card.take(page([coffee]), today: today))
        XCTAssertEqual(card.range, 2)
        XCTAssertTrue(card.take(page([]), today: today))
        XCTAssertEqual(card.range, 3)
        // Given up here: what was read is still there.
        XCTAssertEqual(card.rows(since: "", today: today).count, 1)
        XCTAssertFalse(card.take(page([books]), today: today))
        XCTAssertEqual(card.rows(since: "2026-12-21", today: today).map(\.summary), ["刷卡 某書店"])
    }

    func testTwoReloadsPerPeriodThenGiveUp() {
        let t = Date(timeIntervalSince1970: 1_000)
        var card = CardSync(ranges: [0, 1])
        XCTAssertFalse(card.overdue(now: t))
        card.begin(now: t)
        XCTAssertFalse(card.overdue(now: t + 30))
        XCTAssertTrue(card.overdue(now: t + 31))
        XCTAssertTrue(card.retry(now: t))
        XCTAssertTrue(card.reload)
        XCTAssertTrue(card.retry(now: t))
        XCTAssertFalse(card.retry(now: t))
        XCTAssertTrue(card.take([], today: today))
        XCTAssertEqual(card.retries, 0)
        XCTAssertNil(card.started)
    }

    func testBusyHostIsAskedAgainSoon() {
        let t = Date(timeIntervalSince1970: 1_000)
        var card = CardSync(ranges: [0])
        card.begin(now: t)
        card.hold(now: t)
        XCTAssertTrue(card.busy)
        XCTAssertFalse(card.overdue(now: t + 4))
        XCTAssertTrue(card.overdue(now: t + 6))
        XCTAssertTrue(card.retry(now: t + 6))
        XCTAssertFalse(card.busy)
    }

    /// The background request is given up after 25 s and the page is submitted the ordinary way;
    /// that submission gets a wait of its own.
    func testOrdinarySubmitAfterTimeoutGetsAFullWait() {
        let t = Date(timeIntervalSince1970: 1_000)
        var card = CardSync(ranges: [0])
        card.begin(now: t)
        card.sent(now: t + 26)
        XCTAssertTrue(card.submitted)
        XCTAssertFalse(card.overdue(now: t + 55))
        XCTAssertTrue(card.overdue(now: t + 57))
    }

    func testRepeatedRefusalStillRunsOutOfTime() {
        let t = Date(timeIntervalSince1970: 1_000)
        var card = CardSync(ranges: [0])
        card.begin(now: t)
        for second in stride(from: 0.0, through: 30, by: 10) {
            card.sent(now: t + second)
            card.pageAlreadyShown()
            XCTAssertTrue(card.reloadShown())
        }
        XCTAssertTrue(card.overdue(now: t + 31))
    }

    func testShownPeriodIsLoadedAfresh() {
        var card = CardSync(ranges: [0])
        XCTAssertFalse(card.reloadShown())
        card.opened()
        card.sent()
        card.pageAlreadyShown()
        XCTAssertTrue(card.reloadShown())
        XCTAssertTrue(card.reload)
        XCTAssertFalse(card.submitted)
        XCTAssertEqual(card.opens, 0)
    }
}
