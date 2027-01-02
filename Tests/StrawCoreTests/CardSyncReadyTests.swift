import XCTest
@testable import StrawCore

final class CardSyncReadyTests: XCTestCase {
    private let header = ["No.", "消費日", "消費明細", "新臺幣金額"]
    private var bare: [[[String]]] { [[header]] }
    private var lines: [[[String]]] { [[header, ["1", "115/12/02", "某超商", "250"]]] }

    func testColumnNamesAloneAreNotAnAnswerYet() {
        var card = CardSync(ranges: [0])
        card.sent()
        for _ in 1..<CardSync.emptyLooks {
            card.step()
            XCTAssertFalse(card.ready(bare, saysEmpty: false))
        }
        card.step()
        XCTAssertTrue(card.ready(bare, saysEmpty: false))
    }

    func testTheBankSayingNothingEndsAtOnce() {
        var card = CardSync(ranges: [0])
        card.sent()
        card.step()
        XCTAssertFalse(card.ready([], saysEmpty: true))
        XCTAssertTrue(card.ready([], saysEmpty: true))
        card.sent()
        card.step()
        card.step()
        XCTAssertTrue(card.ready(bare, saysEmpty: true))
        XCTAssertTrue(CardSync.isClosed(on: CivilDate(year: 2027, month: 2, day: 1)))
        XCTAssertFalse(CardSync.isClosed(on: CivilDate(year: 2027, month: 2, day: 2)))
    }

    func testEmptyMessageGoesOnToTheNextPeriod() {
        XCTAssertTrue(CardSync.saysNothing("查無資料"))
        XCTAssertTrue(CardSync.saysNothing("版權所有\n 查 無 資 料 "))
        XCTAssertTrue(CardSync.saysNothing("查\u{3000}無\u{00a0}資\u{3000}料"))
        XCTAssertTrue(CardSync.saysNothing("查無符合條件之資料！"))
        XCTAssertTrue(CardSync.saysNothing("本期沒有交易"))
        XCTAssertTrue(CardSync.saysNothing("查詢結果：查 無 資 料"))
        XCTAssertFalse(CardSync.saysNothing("若查無資料，請洽客服"))
        XCTAssertFalse(CardSync.saysNothing("如果查無交易明細"))
        XCTAssertFalse(CardSync.saysNothing("交易明細"))
        var card = CardSync(ranges: [0, 1])
        card.begin()
        card.bankSaidEmpty()
        card.sent()
        XCTAssertTrue(card.saidEmpty)
        XCTAssertTrue(card.take([]))
        XCTAssertEqual(card.range, 1)
        XCTAssertFalse(card.saidEmpty)
        // The empty answer's page has no form: loaded again after two looks, once.
        card.withoutForm()
        XCTAssertFalse(card.reload)
        card.withoutForm()
        XCTAssertTrue(card.reload)
        card.opened()
        card.withoutForm()
        card.withoutForm()
        XCTAssertFalse(card.reload)
        XCTAssertFalse(card.take([]))
        XCTAssertFalse(card.failed)
    }

    func testAFailedPeriodDoesNotKeepTheNextFromBeingRead() {
        var card = CardSync(ranges: [0, 1])
        XCTAssertTrue(card.skip())
        XCTAssertEqual(card.range, 1)
        XCTAssertTrue(card.reload)
        XCTAssertTrue(card.failed)
        XCTAssertTrue(card.retry())
        XCTAssertFalse(card.retry())
        XCTAssertFalse(card.take([]))
        XCTAssertTrue(card.failed)
    }

    func testNothingIsConcludedWhileThePageLoads() {
        var card = CardSync(ranges: [0])
        let begin = Date(timeIntervalSince1970: 0)
        card.begin(now: begin)
        card.sent(now: begin)
        // 45 s of loading, with the column names and even "no data" showing.
        for look in 0..<30 {
            let now = begin.addingTimeInterval(Double(look) * 1.5)
            XCTAssertFalse(card.ready(bare, saysEmpty: true, loading: true, now: now))
            XCTAssertFalse(card.overdue(now: now))
        }
        // Some lines are there, others still on their way.
        for _ in 0..<5 { XCTAssertFalse(card.ready(lines, saysEmpty: false, loading: true, now: begin.addingTimeInterval(45))) }
        let late = begin.addingTimeInterval(46)
        XCTAssertFalse(card.ready(lines, saysEmpty: false, now: late))
        XCTAssertFalse(card.ready(lines, saysEmpty: false, now: late))
        XCTAssertTrue(card.ready(lines, saysEmpty: false, now: late))
    }

    func testAPageThatNeverStopsLoadingIsGivenUp() {
        var card = CardSync(ranges: [0])
        card.begin()
        var looks = 0
        while card.stillLoading() { looks += 1 }
        XCTAssertEqual(looks, 40)
        for _ in 0..<20 { XCTAssertFalse(card.ready(bare, saysEmpty: false, loading: true)) }
        XCTAssertTrue(card.overdue(now: Date().addingTimeInterval(31)))
    }

    func testOnlyLinesProveTheCurrentPeriodWasRead() {
        var empty = CardSync(ranges: [0, 1])
        _ = empty.take(lines)
        _ = empty.take([])
        XCTAssertFalse(empty.currentReached(""))
        var found = CardSync(ranges: [0, 1])
        _ = found.take([])
        _ = found.take(lines)
        XCTAssertTrue(found.currentReached(""))
    }

    /// The first day is 1 January and the period only shows December: both periods are asked for again.
    func testACurrentPeriodWithOnlyOlderLinesIsNotSettled() {
        let header = ["No.", "消費日", "入帳日", "消費明細", "新臺幣金額"]
        let december = [[header, ["1", "115/12/30", "115/12/31", "某店", "100"]]]
        let january = [[header, ["1", "115/12/30", "115/12/31", "某店", "100"], ["2", "116/01/01", "116/01/04", "某店", "50"]]]
        var card = CardSync(ranges: [0, 1])
        _ = card.take([])
        _ = card.take(december)
        XCTAssertFalse(card.currentReached("2027-01-01"))
        XCTAssertTrue(card.currentReached("2026-12-30"))
        XCTAssertEqual(card.rows(since: "2027-01-01").count, 0)
        XCTAssertEqual(card.rows(since: "").count, 1)
        card = CardSync(ranges: [0, 1])
        _ = card.take([])
        _ = card.take(january)
        XCTAssertTrue(card.currentReached("2027-01-01"))
        XCTAssertEqual(card.rows(since: "2027-01-01").map(\.dayKey), ["2027-01-01"])
    }

    func testLinesCountOnceTheyStopArriving() {
        var card = CardSync(ranges: [0])
        card.sent()
        card.step()
        XCTAssertFalse(card.ready(bare, saysEmpty: false))
        card.step()
        XCTAssertFalse(card.ready(lines, saysEmpty: false))
        card.step()
        XCTAssertFalse(card.ready(lines, saysEmpty: false))
        card.step()
        XCTAssertTrue(card.ready(lines, saysEmpty: false))
    }

    func testASlowAnswerStillGetsItsWholeWait() {
        var card = CardSync(ranges: [0])
        let begin = Date(timeIntervalSince1970: 0)
        card.begin(now: begin)
        card.sent(now: begin)
        for _ in 0..<14 {
            card.step()
            XCTAssertFalse(card.ready([], saysEmpty: false, now: begin))
        }
        let late = begin.addingTimeInterval(21)
        for _ in 1..<CardSync.emptyLooks {
            card.step()
            XCTAssertFalse(card.ready(bare, saysEmpty: false, now: late))
        }
        XCTAssertFalse(card.overdue(now: late.addingTimeInterval(12)))
        card.step()
        XCTAssertTrue(card.ready(bare, saysEmpty: false, now: late))
    }
}
