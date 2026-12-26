import XCTest
@testable import StrawCore

final class BackupFilesTests: XCTestCase {
    private let names = ["StrawMB-latest.json", "StrawMB-2026-12-26.json", "StrawMB-2026-12-26-090000.json",
                         "StrawMB-2026-12-26-080000.json", "StrawMB-2026-12-27-070000.json",
                         "StrawMB-2026-12-25-230000.json", "notes.json"]

    func testNewestFirst() {
        XCTAssertEqual(BackupFiles.sorted(names), [
            "StrawMB-2026-12-27-070000.json", "StrawMB-2026-12-26-090000.json", "StrawMB-2026-12-26-080000.json",
            "StrawMB-2026-12-26.json", "StrawMB-2026-12-25-230000.json", "StrawMB-latest.json"])
    }

    func testOnlyStampedFilesExpire() {
        XCTAssertEqual(BackupFiles.expired(names, keep: 3), ["StrawMB-2026-12-25-230000.json"])
        XCTAssertEqual(BackupFiles.expired(names, keep: 1).count, 3)
        XCTAssertEqual(BackupFiles.expired(names, keep: 10), [])
    }
}
