import XCTest
@testable import StrawCore

final class CardSyncTests: XCTestCase {
    private let today = CivilDate(year: 2026, month: 12, day: 27)
    private let header = ["No.", "消費日", "入帳日", "消費明細", "消費明細", "國別", "幣別", "外幣金額", "新臺幣金額", "卡別/末四碼"]

    private func page(_ lines: [(String, String, String)], posted: String = "") -> [[[String]]] {
        [[header] + lines.enumerated().map { i, line in
            ["\(i + 1)", line.0, posted, line.1, line.1, "TW", "TWD", "", line.2, "1234"]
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

    func testNewPeriodReadsUnpostedAndCurrent() {
        func day(_ y: Int, _ m: Int, _ d: Int) -> CivilDate { CivilDate(year: y, month: m, day: d) }
        let today = day(2027, 1, 2)
        XCTAssertEqual(CardSync.ranges(picked: [0], lastRead: day(2026, 12, 31), today: today), [0, 1])
        XCTAssertEqual(CardSync.ranges(picked: [0], lastRead: day(2027, 1, 1), today: today), [0, 1])
        XCTAssertEqual(CardSync.ranges(picked: [0], lastRead: nil, today: today), [0, 1])
        XCTAssertEqual(CardSync.ranges(picked: [2], lastRead: day(2026, 12, 31), today: today), [0, 1, 2])
        // Read once in this period: only what was picked.
        XCTAssertEqual(CardSync.ranges(picked: [0], lastRead: today, today: day(2027, 1, 31)), [0])
        XCTAssertEqual(CardSync.ranges(picked: [0], lastRead: today, today: day(2027, 2, 1)), [0])
        XCTAssertEqual(CardSync.ranges(picked: [0], lastRead: day(2027, 1, 31), today: day(2027, 2, 2)), [0, 1])
        XCTAssertEqual(CardSync.periodStart(on: day(2027, 1, 1)), day(2026, 12, 2))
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
        // Two periods, two posting days: two purchases.
        let pages = [page([coffee], posted: "115/12/22"), page([coffee], posted: "115/12/23")]
        let rows = sync(pages)
        XCTAssertEqual(Set(rows.map(\.id)).count, 2)
        XCTAssertEqual(rows.compactMap(\.maybeRepeat), [])
        XCTAssertEqual(try b.importBankRows(rows, ledgerId: ledger, accountId: account), 2)
        XCTAssertEqual(try b.importBankRows(sync(pages), ledgerId: ledger, accountId: account), 0)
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
        // An unposted and a posted one: the pages cannot say whether that is one or two, so the
        // one not yet booked waits for the user.
        let rows = sync([page([coffee]), page([coffee], posted: "115/12/22")])
        XCTAssertEqual(b.newBankRows(rows, accountId: account).map(\.maybeRepeat), [true])
        XCTAssertEqual(try b.importBankRows(rows, ledgerId: ledger, accountId: account,
                                            skip: Set(rows.filter { $0.maybeRepeat == true }.map(\.id))), 0)
    }

    func testDeletedPurchaseStaysOutAndItsTwinComesIn() throws {
        var (b, ledger, account) = try newBook()
        try b.importBankRows(sync([page([coffee])]), ledgerId: ledger, accountId: account)
        try b.revokeImports(ids: Set(b.transactions.map(\.id)))
        XCTAssertEqual(b.newBankRows(sync([page([coffee])]), accountId: account), [])
        let pages = [page([coffee], posted: "115/12/22"), page([coffee], posted: "115/12/23")]
        XCTAssertEqual(b.newBankRows(sync(pages), accountId: account).count, 1)
    }

    /// An unavailable period answered with the page of another one.
    func testTheSamePageForTwoPeriodsIsReadOnce() throws {
        for posted in ["", "115/12/22"] {
            let same = page([coffee, coffee], posted: posted)
            XCTAssertEqual(sync([same, same]).map(\.id), sync([same]).map(\.id))
            XCTAssertEqual(sync([same, same]).compactMap(\.maybeRepeat), [])
        }
        // Booked by a released version from one page: nothing is added.
        var (b, ledger, account) = try newBook()
        let same = page([coffee, coffee], posted: "115/12/22")
        try b.importBankRows(BankRow.huaNan(tables: same, today: today), ledgerId: ledger, accountId: account)
        XCTAssertEqual(b.newBankRows(sync([same, same]), accountId: account), [])
    }

    func testOverlappingPeriodsCountSharedLinesOnce() {
        let first = page([books, coffee], posted: "115/12/22")
        // The same coffee under another number, and one more line.
        let second = page([coffee, ("115/12/23", "某超商", "40")], posted: "115/12/22")
        XCTAssertEqual(sync([first, second]).map(\.summary), ["刷卡 某書店", "刷卡 某咖啡", "刷卡 某超商"])
    }

    func testPurchasePostedBetweenTwoQueriesIsNotBookedTwice() throws {
        var (b, ledger, account) = try newBook()
        // Two purchases; one posts after the unposted page was read and shows again.
        let rows = sync([page([coffee, coffee]), page([coffee], posted: "115/12/22")])
        XCTAssertEqual(rows.compactMap(\.maybeRepeat), [true])
        XCTAssertEqual(rows.last?.maybeRepeat, true)
        XCTAssertEqual(try b.importBankRows(rows, ledgerId: ledger, accountId: account,
                                            skip: Set(rows.filter { $0.maybeRepeat == true }.map(\.id))), 2)
        var pending = PendingImports()
        pending.add(rows.filter { $0.maybeRepeat == true }, accountId: account, book: b)
        XCTAssertEqual(pending.bank.map(\.row.maybeRepeat), [true])
    }

    func testLastPeriodLeavesNothingBehind() {
        let t = Date(timeIntervalSince1970: 1_000)
        var card = CardSync(ranges: [0, 1])
        for range in [0, 1] {
            XCTAssertEqual(card.range, range)
            card.begin(now: t)
            XCTAssertTrue(card.retry(now: t))
            card.opened()
            card.sent(now: t)
            card.step()
            card.pageAlreadyShown()
            card.hold(now: t)
            XCTAssertEqual(card.take(page([coffee]), today: today), range == 0)
            XCTAssertFalse(card.submitted)
            XCTAssertFalse(card.busy)
            XCTAssertFalse(card.reload)
            XCTAssertEqual([card.tries, card.opens, card.retries], [0, 0, 0])
            XCTAssertNil(card.started)
            XCTAssertFalse(card.reloadShown())
        }
        // The next send of a new period restarts the wait again.
        card.begin(now: t)
        card.sent(now: t + 20)
        XCTAssertEqual(card.started, t + 20)
    }

    func testStateAfterARetry() {
        let t = Date(timeIntervalSince1970: 1_000)
        var card = CardSync(ranges: [0])
        card.begin(now: t)
        card.opened()
        card.sent(now: t + 1)
        card.step()
        card.pageAlreadyShown()
        card.hold(now: t + 2)
        XCTAssertTrue(card.retry(now: t + 40))
        XCTAssertFalse(card.submitted)
        XCTAssertFalse(card.busy)
        XCTAssertTrue(card.reload)
        XCTAssertEqual([card.tries, card.opens, card.retries], [0, 0, 1])
        XCTAssertEqual(card.started, t + 40)
        XCTAssertFalse(card.reloadShown())
        card.sent(now: t + 60)
        XCTAssertEqual(card.started, t + 60)
    }

    func testBeginningAgainAndAgainStillRunsOut() {
        let t = Date(timeIntervalSince1970: 1_000)
        var card = CardSync(ranges: [0])
        for second in 0...31 { card.begin(now: t + Double(second)) }
        XCTAssertEqual(card.started, t)
        XCTAssertTrue(card.overdue(now: t + 31))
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
