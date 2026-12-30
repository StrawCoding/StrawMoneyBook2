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

    private func applyDefaults(_ book: inout LedgerBook, _ result: AuditPlan) throws {
        try book.applyAudit(result, picked: Set(result.changes.filter(\.preselected).map(\.id)), today: today)
    }

    func testDeletionAndItsReplacementGoTogether() throws {
        var (book, _) = try fixture()
        let session = try export(book).session
        let before = book
        let result = try plan(book, """
            {"op":"delete","ref":"t1"},
            {"op":"add","kind":"expense","date":"2026-12-02","amount":100,"account":"a1","note":"新的"}
            """, session: session)
        XCTAssertEqual(result.changes[0].group, result.changes[1].group)
        XCTAssertNotNil(result.changes[0].group)
        try applyDefaults(&book, result)
        XCTAssertEqual(book, before)
        XCTAssertThrowsError(try book.applyAudit(result, picked: [1], today: today))
        try book.applyAudit(result, picked: [0, 1], today: today)
        XCTAssertEqual(book.balance(accountId: "A"), before.balance(accountId: "A"))
    }

    func testMergingTwoEntriesIntoATransferIsOneChoice() throws {
        var (book, _) = try fixture()
        _ = try book.addCategory(ledgerId: "L", name: "收入", kind: .income, id: "I")
        _ = try book.addTransaction(ledgerId: "L", accountId: "B", categoryId: "I", kind: .income,
                                    amountMajor: 100, dayKey: "2026-12-02", id: "in")
        let session = try export(book).session
        let ref = try XCTUnwrap(session.entries.first { $0.value.id == "in" }?.key)
        let result = try plan(book, """
            {"op":"edit","ref":"t1","kind":"transfer","to":"a2"},{"op":"delete","ref":"\(ref)"}
            """, session: session)
        XCTAssertEqual(result.changes.map(\.preselected), [false, false])
        try book.applyAudit(result, picked: [0, 1], today: today)
        XCTAssertEqual(book.balance(accountId: "B"), 10_000)
    }

    func testBankLineKeepsTheBanksFacts() throws {
        let (book, _) = try fixture()
        let session = try export(book).session
        for wrong in [#""amount":5"#, #""date":"2026-01-01""#, #""account":"a2""#, #""kind":"income""#,
                      #""kind":"transfer","account":"a2","to":"a1""#] {
            let result = try plan(book, "{\"op\":\"add\",\"bank\":\"b1\",\(wrong)}", session: session)
            XCTAssertNotNil(result.changes[0].problem, wrong)
        }
        var copy = book
        let result = try plan(book, #"{"op":"add","bank":"b1","kind":"transfer","to":"a2"}"#, session: session)
        try applyDefaults(&copy, result)
        XCTAssertEqual(copy.balance(accountId: "B"), 25_000)
        XCTAssertEqual(copy.importLog?.count, 1)
    }

    func testWaitingTopUpBecomesATransferNotIncome() throws {
        var (book, _) = try fixture()
        var waiting = PendingImports()
        var row = BankRow(id: "card-easycard-1", dayKey: "2026-12-08", amountMinor: 50_000, summary: "加值")
        row.transferFrom = "A"
        waiting.add([row], accountId: "B", book: book)
        let session = try book.auditExport(ledgerId: "L", range: range, pending: waiting, today: today, id: "ID1").session
        let result = try plan(book, #"{"op":"add","bank":"b1"}"#, session: session)
        let total = book.balance(accountId: "A")! + book.balance(accountId: "B")!
        try applyDefaults(&book, result)
        XCTAssertEqual(book.balance(accountId: "B"), 50_000)
        XCTAssertEqual(book.balance(accountId: "A")! + book.balance(accountId: "B")!, total)
        XCTAssertEqual(book.importLog?.count, 1)
    }

    func testOwnTransferSeenByBothBanksIsBookedOnce() throws {
        let (book, _) = try fixture()
        var waiting = PendingImports()
        waiting.add([BankRow(id: "bank-out", dayKey: "2026-12-09", amountMinor: -50_000, summary: "轉出")],
                    accountId: "A", book: book)
        waiting.add([BankRow(id: "bank-in", dayKey: "2026-12-09", amountMinor: 50_000, summary: "轉入")],
                    accountId: "B", book: book)
        let session = try book.auditExport(ledgerId: "L", range: range, pending: waiting, today: today, id: "ID1").session
        let out = try XCTUnwrap(session.bank.first { $0.value.accountId == "A" }?.key)
        let into = try XCTUnwrap(session.bank.first { $0.value.accountId == "B" }?.key)
        let asTransfer = "{\"op\":\"add\",\"bank\":\"\(out)\",\"kind\":\"transfer\",\"to\":\"a2\"}"
        for second in ["{\"op\":\"add\",\"bank\":\"\(into)\",\"kind\":\"transfer\",\"account\":\"a1\"}",
                       "{\"op\":\"add\",\"bank\":\"\(into)\"}"] {
            for changes in ["\(asTransfer),\(second)", "\(second),\(asTransfer)"] {
                var copy = book
                try applyDefaults(&copy, try plan(book, changes, session: session))
                XCTAssertTrue([0, 50_000].contains(copy.balance(accountId: "B")!), changes)
            }
        }
        var copy = book
        try applyDefaults(&copy, try plan(book, asTransfer, session: session))
        XCTAssertEqual(copy.balance(accountId: "B"), 50_000)
        XCTAssertTrue(copy.newBankRows([session.bank[into]!.row], accountId: "B").isEmpty)
    }

    func testTransferWarnsAboutTheOtherSideADayLater() throws {
        var (book, _) = try fixture()
        _ = try book.addCategory(ledgerId: "L", name: "收入", kind: .income, id: "I")
        _ = try book.addTransaction(ledgerId: "L", accountId: "B", categoryId: "I", kind: .income,
                                    amountMajor: 100, dayKey: "2026-12-03", id: "in")
        let session = try export(book).session
        let result = try plan(book, #"{"op":"edit","ref":"t1","kind":"transfer","to":"a2"}"#, session: session)
        XCTAssertTrue(result.changes[0].possibleDuplicate)
    }

    func testDamagedLinkAndDeepNestingGiveNothing() throws {
        let draft = #"{"audit":"ID1","changes":[{"op":"delete","ref":"t1"}]}"#
        XCTAssertNil(LedgerBook.auditReply("草稿 \(draft)\nstrawmb2://audit?data=%7B%22au"))
        let deep = String(repeating: #"{"a":"#, count: 480) + "1" + String(repeating: "}", count: 480)
        let start = Date()
        XCTAssertNil(LedgerBook.auditReply(String(repeating: deep, count: 90)))
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    func testOneDeletionDoesNotExcuseASecondAddition() throws {
        var (book, _) = try fixture()
        let session = try export(book).session
        let add = #"{"op":"add","kind":"expense","date":"2026-12-02","amount":100,"account":"a1"}"#
        let result = try plan(book, "{\"op\":\"delete\",\"ref\":\"t1\"},\(add),\(add)", session: session)
        XCTAssertEqual(result.changes.map(\.preselected), [false, false, false])
        let before = book
        try applyDefaults(&book, result)
        XCTAssertEqual(book, before)
    }

    func testTransferReplacingBothSidesIsOneChoice() throws {
        var (book, _) = try fixture()
        _ = try book.addCategory(ledgerId: "L", name: "收入", kind: .income, id: "I")
        _ = try book.addTransaction(ledgerId: "L", accountId: "B", categoryId: "I", kind: .income,
                                    amountMajor: 100, dayKey: "2026-12-02", id: "in")
        let session = try export(book).session
        let ref = try XCTUnwrap(session.entries.first { $0.value.id == "in" }?.key)
        let result = try plan(book, """
            {"op":"delete","ref":"t1"},{"op":"delete","ref":"\(ref)"},
            {"op":"add","kind":"transfer","date":"2026-12-02","amount":100,"account":"a1","to":"a2"}
            """, session: session)
        XCTAssertEqual(Set(result.changes.map(\.group)).count, 1)
        XCTAssertNotNil(result.changes[0].group)
        try book.applyAudit(result, picked: [0, 1, 2], today: today)
        XCTAssertEqual(book.balance(accountId: "B"), 10_000)
    }

    func testTransferDoesNotSwallowAnotherPaymentIn() throws {
        var (book, _) = try fixture()
        _ = try book.saveTransaction(id: "bank-1-A", ledgerId: "L", kind: .transfer, accountId: "A",
                                     peerAccountId: "B", amountMajor: 500, dayKey: "2026-12-09")
        let mine = BankRow(id: "bank-2", dayKey: "2026-12-09", amountMinor: 50_000, summary: "轉入")
        let other = BankRow(id: "bank-3", dayKey: "2026-12-09", amountMinor: 50_000, summary: "別人轉入")
        XCTAssertTrue(book.newBankRows([mine], accountId: "B").isEmpty)
        _ = try book.addCategory(ledgerId: "L", name: "收入", kind: .income, id: "I")
        _ = try book.saveTransaction(id: "bank-2-B", ledgerId: "L", kind: .income, accountId: "B", categoryId: "I",
                                     amountMajor: 500, dayKey: "2026-12-09")
        XCTAssertEqual(book.newBankRows([mine, other], accountId: "B").map(\.id), ["bank-3"])
        try book.deleteTransaction(id: "bank-2-B")
        XCTAssertEqual(book.newBankRows([mine, other], accountId: "B").map(\.id), ["bank-3"])
    }

    func testAddonLineSurvivesANewNote() throws {
        var (book, _) = try fixture()
        _ = try book.saveTransaction(id: "x1", ledgerId: "L", kind: .expense, accountId: "A", categoryId: "C",
                                     amountMajor: 130, dayKey: "2026-12-02",
                                     extras: TransactionExtras(note: "外送\n【附加項目】運費+30"))
        let session = try export(book).session
        let result = try plan(book, #"{"op":"edit","ref":"t1","note":"晚餐外送 【附加項目】運費+30"}"#, session: session)
        XCTAssertEqual(result.changes[0].after?.note, "晚餐外送\n【附加項目】運費+30")
    }

    func testAwkwardLinksAndMasks() throws {
        let json = #"{"audit":"ID1","changes":[{"op":"delete","ref":"t2","reason":"a b"}]}"#
        let strict = try XCTUnwrap(json.addingPercentEncoding(withAllowedCharacters: .alphanumerics))
        let plus = strict.replacingOccurrences(of: "%20", with: "+")
        let twice = try XCTUnwrap(strict.addingPercentEncoding(withAllowedCharacters: .alphanumerics))
        let draft = json.replacingOccurrences(of: "t2", with: "t1")
        for input in ["strawmb2://audit?data=\(plus)", "strawmb2://audit?data=\(twice)",
                      "草稿 \(draft)\nstrawmb2://audit?data=\(strict)", json.replacingOccurrences(of: "\"", with: "“")] {
            let reply = try XCTUnwrap(LedgerBook.auditReply(input), input)
            XCTAssertEqual(((reply["changes"] as? [[String: Any]])?.first)?["ref"] as? String, "t2", input)
        }
        let (book, _) = try fixture()
        XCTAssertNil(LedgerBook.auditReply(try export(book).text))
        XCTAssertNil(LedgerBook.auditReply(String(repeating: "{\"", count: 50_000)))
        for secret in ["0912-345-678", "3782 822463 10005", "0001234-0123456", "013-1234-5678901", "１２３４５６７８９", "a.b@c.com"] {
            XCTAssertEqual(LedgerBook.auditText("給 \(secret)"), "給 ＊＊＊＊", secret)
        }
        XCTAssertEqual(LedgerBook.auditText("2026-12-07 買 3 個 1200 元"), "2026-12-07 買 3 個 1200 元")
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
        try book.applyAudit(result, picked: [], today: today)
        XCTAssertEqual(book, original)
        try book.applyAudit(result, picked: [0, 1, 2, 3], today: today)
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
