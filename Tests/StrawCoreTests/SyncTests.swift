import XCTest
@testable import StrawCore

final class SyncTests: XCTestCase {
    func testMergeKeepsBothSidesAndAppliesBack() throws {
        var a = LedgerBook()
        _ = try a.addLedger(id: "L", name: "家")
        _ = try a.saveAccount(id: "A", ledgerId: "L", profile: AccountProfile(name: "現金"))
        let food = try a.addCategory(ledgerId: "L", name: "飲食", kind: .expense).id
        func spend(_ book: inout LedgerBook, _ id: String, _ amount: Double) throws {
            try book.saveTransaction(id: id, ledgerId: "L", kind: .expense, accountId: "A", categoryId: food,
                                     amountMajor: amount, dayKey: "2027-03-01")
        }
        try spend(&a, "old", 10)
        let base = a.syncItems(ledgerId: "L")
        var b = LedgerBook()
        b.applySync(base, ledgerId: "L")
        XCTAssertEqual(b.syncItems(ledgerId: "L"), base)

        try spend(&a, "mine", 20)
        try spend(&b, "theirs", 30)
        try b.deleteTransaction(id: "old")
        let merged = LedgerSync.merge(base: base, local: a.syncItems(ledgerId: "L"), remote: b.syncItems(ledgerId: "L"))
        a.applySync(merged, ledgerId: "L")
        XCTAssertEqual(a.transactions.map(\.id), ["mine", "theirs"])
        XCTAssertEqual(a.balance(accountId: "A"), -5_000)
    }

    func testSMBIconNames() {
        XCTAssertEqual(SMBIcon.name("fa-solid fa-utensils"), "fa-utensils")
        XCTAssertNil(SMBIcon.name("fa-solid fa-unknown"))
        for item in LedgerDefaults.categories { XCTAssertNotNil(FAIcons.data[item.icon], item.icon) }
    }

    func testEveryBundledIconParsesInsideItsBox() {
        for (name, icon) in FAIcons.data {
            guard let path = SVGPath.parse(icon.path), !path.isEmpty else { XCTFail(name); continue }
            for case .line(let p) in path {
                XCTAssertTrue(p.x >= -32 && p.x <= icon.width + 32 && p.y >= -64 && p.y <= icon.height + 64, name)
            }
        }
        XCTAssertEqual(SVGPath.parse("M0 0a10 10 0 0120 0z")?.count, 4)
    }

    func testEditBeatsDeleteAndRemoteWinsConflicts() {
        let base = ["x": "1", "y": "1"]
        XCTAssertEqual(LedgerSync.merge(base: base, local: ["y": "2"], remote: ["x": "3", "y": "3"]),
                       ["x": "3", "y": "3"])
        XCTAssertEqual(LedgerSync.merge(base: base, local: ["x": "2", "y": "1"], remote: ["y": "1"]), ["x": "2", "y": "1"])
    }
}
