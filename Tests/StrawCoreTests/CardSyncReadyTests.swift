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
        XCTAssertTrue(card.ready([], saysEmpty: true))
        card.sent()
        card.step()
        XCTAssertFalse(card.ready(bare, saysEmpty: true))
        card.step()
        XCTAssertFalse(card.ready(bare, saysEmpty: true))
        card.step()
        XCTAssertTrue(card.ready(bare, saysEmpty: true))
        XCTAssertTrue(CardSync.isClosed(on: CivilDate(year: 2027, month: 2, day: 1)))
        XCTAssertFalse(CardSync.isClosed(on: CivilDate(year: 2027, month: 2, day: 2)))
    }

    func testEmptyMessageGoesOnToTheNextPeriod() {
        XCTAssertTrue(CardSync.saysNothing("查無資料"))
        XCTAssertTrue(CardSync.saysNothing("查無符合條件之資料！"))
        XCTAssertTrue(CardSync.saysNothing("本期沒有交易"))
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
