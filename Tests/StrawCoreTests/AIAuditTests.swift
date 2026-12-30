import XCTest
@testable import StrawCore

final class AIAuditTests: XCTestCase {
    private let today = CivilDate(year: 2026, month: 12, day: 30)
    private let range = DayRange(start: CivilDate(year: 2026, month: 12, day: 1),
                                 end: CivilDate(year: 2026, month: 12, day: 31))

    private func fixture() throws -> (LedgerBook, String) {
        var book = LedgerBook()
        let ledger = try book.addLedger(id: "L", name: "日常")
        _ = try book.addAccount(ledgerId: ledger.id, name: "銀行 123456789012", openingMinor: 100_000, id: "A")
        _ = try book.addAccount(ledgerId: ledger.id, name: "現金", id: "B")
        _ = try book.addCategory(ledgerId: ledger.id, name: "餐飲", kind: .expense, id: "C")
        _ = try book.addTransaction(ledgerId: "L", accountId: "A", categoryId: "C", kind: .expense,
                                    amountMajor: 100, dayKey: "2026-12-02", note: "午餐|便當", id: "x1")
        _ = try book.addTransaction(ledgerId: "L", accountId: "A", categoryId: "C", kind: .expense,
                                    amountMajor: 100, dayKey: "2026-12-03", note: "重複", id: "x2")
        _ = try book.addTransaction(ledgerId: "L", accountId: "A", categoryId: "C", kind: .expense,
                                    amountMajor: 9, dayKey: "2026-11-30", note: "上個月", id: "old")
        return (book, ledger.id)
    }

    private func pending(_ book: LedgerBook) -> PendingImports {
        var pending = PendingImports()
        pending.add([BankRow(id: "bank-hncb-1", dayKey: "2026-12-05", amountMinor: -25_000, summary: "超市")],
                    accountId: "A", book: book)
        return pending
    }

    private func export(_ book: LedgerBook) throws -> AuditExport {
        try book.auditExport(ledgerId: "L", range: range, pending: pending(book), today: today, id: "ID1")
    }

    private func plan(_ book: LedgerBook, _ changes: String, session: AuditSession) throws -> AuditPlan {
        let reply = try XCTUnwrap(LedgerBook.auditReply("{\"audit\":\"ID1\",\"changes\":[\(changes)]}"))
        return try book.auditPlan(reply, session: session, today: today)
    }

    func testExportListsOnlyThePeriodAndMasksNumbers() throws {
        let (book, _) = try fixture()
        let out = try export(book)
        XCTAssertEqual(out.session.entries.count, 2)
        XCTAssertEqual(out.session.bank.count, 1)
        XCTAssertFalse(out.text.contains("上個月"))
        XCTAssertFalse(out.text.contains("123456789012"))
        XCTAssertTrue(out.text.contains("午餐／便當"))
        XCTAssertTrue(out.text.contains("b1|2026-12-05|-250|a1|超市"))
    }

    func testLargeAmountsAndDatesAreNotMasked() throws {
        var (book, _) = try fixture()
        _ = try book.saveTransaction(id: "big", ledgerId: "L", kind: .expense, accountId: "B", categoryId: "C",
                                     amountMajor: 12_345_678, dayKey: "2026-12-07",
                                     extras: TransactionExtras(note: "2026-12-07 卡 4000-1234-5678-9010"))
        let text = try export(book).text
        XCTAssertTrue(text.contains("|12345678|"))
        XCTAssertTrue(text.contains("|2026-12-07 卡 ＊＊＊＊|"))
    }

    func testReplyIsReadFromLinkCodeBlockAndChat() throws {
        let json = #"{"audit":"ID1","changes":[{"op":"delete","ref":"t2","reason":"重複 50% {x}"}]}"#
        let encoded = try XCTUnwrap(json.addingPercentEncoding(withAllowedCharacters: .alphanumerics))
        for input in [json, "strawmb2://audit?data=\(encoded)",
                      "折扣 50% 喔\n```\nstrawmb2://audit?data=\(encoded)\n```", "strawmb2://audit?data=\(json)",
                      "範例 {\"audit\":\"ID1\",\"changes\":[]}\n答案：\n```json\n\(json)\n```"] {
            let reply = try XCTUnwrap(LedgerBook.auditReply(input), input)
            XCTAssertEqual((reply["changes"] as? [Any])?.count, 1, input)
        }
        XCTAssertNil(LedgerBook.auditReply("沒有問題"))
    }

    func testEditDeleteAndAddApplyTogether() throws {
        var (book, _) = try fixture()
        let session = try export(book).session
        let result = try plan(book, """
            {"op":"edit","ref":"t1","amount":120},
            {"op":"delete","ref":"t2"},
            {"op":"add","bank":"b1","category":"c1"},
            {"op":"add","kind":"transfer","date":"2026-12-06","amount":"50","account":"a1","to":"a2"}
            """, session: session)
        XCTAssertEqual(result.changes.map(\.problem), [nil, nil, nil, nil])
        XCTAssertEqual(result.changes.map(\.preselected), [true, false, true, true])
        let original = book
        try book.applyAudit(result, picked: [])
        XCTAssertEqual(book, original)
        try book.applyAudit(result, picked: [0, 1, 2, 3])
        XCTAssertEqual(book.balance(accountId: "A"), 100_000 - 900 - 12_000 - 25_000 - 5_000)
        XCTAssertEqual(book.balance(accountId: "B"), 5_000)
        XCTAssertEqual(book.transactions.first { $0.id == "x1" }?.note, "午餐|便當")
        // The booked bank line is not offered by the next sync.
        XCTAssertTrue(book.newBankRows([session.bank["b1"]!.row], accountId: "A").isEmpty)
        // A second import of the same answer changes nothing.
        let again = try plan(book, """
            {"op":"edit","ref":"t1","amount":120},{"op":"add","bank":"b1"},
            {"op":"add","kind":"transfer","date":"2026-12-06","amount":"50","account":"a1","to":"a2"}
            """, session: session)
        XCTAssertTrue(again.changes.allSatisfy { $0.problem != nil })
    }

    func testBadAndStaleChangesAreBlocked() throws {
        var (book, _) = try fixture()
        let session = try export(book).session
        _ = try book.saveTransaction(id: "x2", ledgerId: "L", kind: .expense, accountId: "A", categoryId: "C",
                                     amountMajor: 1, dayKey: "2026-12-03")
        let result = try plan(book, """
            {"op":"delete","ref":"t2"},
            {"op":"delete","ref":"t9"},
            {"op":"edit","ref":"t1","amount":-5},
            {"op":"add","kind":"expense","date":"2026-02-30","amount":5,"account":"a1"},
            {"op":"add","kind":"expense","date":"2026-12-01","amount":5,"account":"zz"},
            {"op":"wipe"}
            """, session: session)
        XCTAssertTrue(result.changes.allSatisfy { $0.problem != nil && !$0.preselected })
        XCTAssertThrowsError(try book.auditPlan(["audit": "other", "changes": [1]], session: session, today: today))
    }

    func testLookAlikeAdditionWaitsForTheUser() throws {
        let (book, _) = try fixture()
        let session = try export(book).session
        let result = try plan(book, #"{"op":"add","kind":"expense","date":"2026-12-02","amount":100,"account":"a1"}"#,
                              session: session)
        XCTAssertTrue(result.changes[0].possibleDuplicate)
        XCTAssertFalse(result.changes[0].preselected)
    }

    func testMaskedNoteHandedBackKeepsTheRealOne() throws {
        var (book, _) = try fixture()
        _ = try book.saveTransaction(id: "x1", ledgerId: "L", kind: .expense, accountId: "A", categoryId: "C",
                                     amountMajor: 100, dayKey: "2026-12-02",
                                     extras: TransactionExtras(note: "轉給 123456789012"))
        let session = try export(book).session
        let result = try plan(book, #"{"op":"edit","ref":"t1","amount":101,"note":"轉給 ＊＊＊＊"}"#, session: session)
        XCTAssertEqual(result.changes[0].after?.note, "轉給 123456789012")
    }
}
