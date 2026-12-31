import Foundation
import XCTest
@testable import StrawCore

final class PendingImportsTests: XCTestCase {
    func testHoldsEachLineOnceUntilBookedOrDiscarded() throws {
        var b = LedgerBook()
        let ledger = try b.addLedger(name: "個人").id
        let account = try b.addAccount(ledgerId: ledger, name: "華南", openingMinor: 0).id
        let rows = BankRow.huaNan(tables: [[
            ["交易日期", "摘要", "支出金額"],
            ["115/12/01", "甲", "110"],
            ["115/12/02", "乙", "90"],
        ]])
        var pending = PendingImports()
        pending.add(rows, accountId: account, book: b)
        pending.add(rows, accountId: account, book: b)
        pending.add([EInvoice(number: "AB12345678", amount: 50, dayKey: "2026-12-01", merchant: "店")], book: b)
        XCTAssertEqual(pending.count, 3)
        try b.importBankRows([rows[0]], ledgerId: ledger, accountId: account)
        pending.prune(book: b)
        XCTAssertEqual(pending.bank.map(\.row.summary), ["乙"])
        pending.discard(bank: [pending.bank[0].id], invoices: ["AB12345678"])
        XCTAssertEqual(pending.count, 0)
    }
}

final class PendingFileTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    func testNoFileIsAnEmptyList() {
        let result = PendingImports.load(from: folder.appendingPathComponent("pending.json"))
        XCTAssertEqual(result.items, PendingImports())
        XCTAssertNil(result.setAside)
    }

    func testBrokenFileIsKeptAside() throws {
        let url = folder.appendingPathComponent("pending.json")
        try Data("{half".utf8).write(to: url)
        let result = PendingImports.load(from: url, now: Date(timeIntervalSince1970: 5))
        XCTAssertEqual(result.items, PendingImports())
        XCTAssertEqual(result.setAside?.lastPathComponent, "pending.json.broken-5")
        XCTAssertEqual(try String(contentsOf: XCTUnwrap(result.setAside), encoding: .utf8), "{half")
    }

    func testUnreadableFileIsNotReplacedByAnEmptyList() throws {
        // A folder in the file's place cannot be read, whoever runs the test.
        let url = folder.appendingPathComponent("pending.json")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        XCTAssertNil(PendingImports.load(from: url).items)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    func testLinesFromMemoryJoinTheListReadLater() throws {
        var book = LedgerBook()
        let ledger = try book.addLedger(name: "個人").id
        let account = try book.addAccount(ledgerId: ledger, name: "華南", openingMinor: 0).id
        func line(_ id: String) -> BankRow { BankRow(id: id, dayKey: "2026-12-01", amountMinor: -100, summary: id) }
        var disk = PendingImports(), memory = PendingImports()
        disk.add([line("a"), line("b"), line("c")], accountId: account, book: book)
        disk.discard(bank: ["gone-" + account], invoices: [])
        memory.add([line("b"), line("d"), line("gone")], accountId: account, book: book)
        memory.discard(bank: ["c-" + account], invoices: [])
        disk.merge(memory)
        XCTAssertEqual(disk.bank.map(\.row.id), ["a", "b", "d"])
        XCTAssertEqual(disk.discarded, ["gone-" + account, "c-" + account])
    }

    func testSavedListComesBack() throws {
        let url = folder.appendingPathComponent("pending.json")
        var items = PendingImports()
        items.discard(bank: ["x"], invoices: [])
        try JSONEncoder().encode(items).write(to: url)
        XCTAssertEqual(PendingImports.load(from: url).items, items)
    }
}
