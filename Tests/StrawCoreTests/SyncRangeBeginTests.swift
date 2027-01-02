import XCTest
@testable import StrawCore

final class SyncRangeBeginTests: XCTestCase {
    private func day(_ key: String) -> CivilDate { CivilDate(dayKey: key)! }

    func testContinuesALittleBeforeTheLastSyncButNeverBeforeTheChosenDay() {
        XCTAssertEqual(SyncRange.begin(chosen: day("2027-01-01"), synced: nil), day("2027-01-01"))
        XCTAssertEqual(SyncRange.begin(chosen: day("2027-01-01"), synced: day("2027-01-02")), day("2027-01-01"))
        XCTAssertEqual(SyncRange.begin(chosen: day("2027-01-01"), synced: day("2027-02-20")), day("2027-01-23"))
    }
}
