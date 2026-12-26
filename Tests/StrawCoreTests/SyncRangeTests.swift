import XCTest
@testable import StrawCore

final class SyncRangeTests: XCTestCase {
    private func day(_ key: String) -> CivilDate { CivilDate(dayKey: key)! }
    private func keys(_ ranges: [DayRange]) -> [String] { ranges.map { "\($0.start)~\($0.end)" } }

    func testSplitCoversEveryDayOnce() {
        XCTAssertEqual(keys(SyncRange.split(from: day("2026-01-01"), to: day("2026-04-10"), days: 89)),
                       ["2026-01-01~2026-03-30", "2026-03-31~2026-04-10"])
        XCTAssertEqual(keys(SyncRange.split(from: day("2026-12-26"), to: day("2026-12-26"), days: 89)),
                       ["2026-12-26~2026-12-26"])
    }

    func testMonths() {
        XCTAssertEqual(keys(SyncRange.months(from: day("2026-11-20"), to: day("2026-12-26"))),
                       ["2026-11-20~2026-11-30", "2026-12-01~2026-12-26"])
    }
}
