import XCTest
@testable import StrawCore

final class BankLineStatesTests: XCTestCase {
    private var book = LedgerBook()
    private var ledger = "", account = ""

    override func setUpWithError() throws {
        book = LedgerBook()
        ledger = try book.addLedger(name: "個人").id
        account = try book.addAccount(ledgerId: ledger, name: "銀行", openingMinor: 0).id
    }

    private func row(_ id: String, _ amount: MinorAmount, _ summary: String, day: String = "2026-11-30") -> BankRow {
        BankRow(id: "bank-hncb-" + id, dayKey: day, amountMinor: amount, summary: summary)
    }

    private func states(_ rows: [BankRow], _ pending: PendingImports) -> [BankLineState] {
        book.bankLineStates(rows.map { .init(row: $0, accountId: account) }, pending: pending)
    }

    private func entry(_ id: String, _ amount: MinorAmount, note: String) -> Transaction {
        Transaction(id: id, ledgerId: ledger, accountId: account, categoryId: "", kind: .expense,
                    amountMinor: amount, dayKey: "2026-11-30", note: note)
    }

    func testSaysWhereEveryLineIs() throws {
        let rows = [row("a", -100, "ATM轉"), row("b", -200, "ATM轉"), row("c", -300, "ATM轉"), row("d", -400, "ATM轉"),
                    row("e", -500, "ATM轉"), row("f", -600, "簽帳扣 店"), row("g", -700, "ATM轉")]
        book.append(entry("mine", -300, note: "手記"))
        try book.importBankRows([rows[0], rows[4]], ledgerId: ledger, accountId: account)
        try book.revokeImports(ids: [rows[4].id + "-" + account])
        var pending = PendingImports()
        pending.add(Array(rows.prefix(6)), accountId: account, book: book)
        pending.discard(bank: [rows[3].id + "-" + account], invoices: [])
        XCTAssertEqual(states(rows, pending), [
            .booked(rows[0].id + "-" + account), .waiting, .recorded("mine"), .discarded,
            .removed(rows[4].id + "-" + account), .awaitingCard, .missing])
    }

    func testTakenBackLineWaitsAndOutlivesTheStartDay() {
        let rows = [row("c", -300, "ATM轉"), row("d", -400, "ATM轉"), row("x", -900, "ATM轉")]
        book.append(entry("mine", -300, note: "手記"))
        var pending = PendingImports()
        pending.add(rows, accountId: account, book: book)
        pending.discard(bank: [rows[1].id + "-" + account], invoices: [])
        XCTAssertEqual(pending.takeBack(bank: rows.prefix(2).map { .init(row: $0, accountId: account) }, invoices: [], book: book), 0)
        pending.dropBank(before: "2026-12-01")
        pending.prune(book: book)
        XCTAssertEqual(pending.bank.map(\.row.id), rows.prefix(2).map(\.id))
        // The next sync of the same days changes nothing.
        pending.add(rows, accountId: account, book: book)
        pending.dropBank(before: "2026-12-01")
        XCTAssertEqual(pending.bank.map(\.row.id), rows.prefix(2).map(\.id))
    }

    func testAnInvoiceDoesNotStandForATransfer() {
        book.append(entry("einvoice-AB12345678", -300, note: "店"))
        XCTAssertEqual(book.newBankRows([row("c", -300, "ATM轉")], accountId: account).count, 1)
        // A purchase paid from the account is still that invoice's.
        XCTAssertEqual(book.newBankRows([row("p", -300, "消費扣 店")], accountId: account).count, 0)
    }

    func testATransferLeavesTheInvoiceToThePurchase() {
        book.append(entry("einvoice-AB12345678", -300, note: "店"))
        let rows = [row("c", -300, "ATM轉"), row("p", -300, "消費扣 店")]
        XCTAssertEqual(book.newBankRows(rows, accountId: account).map(\.id), [rows[0].id])
    }

    func testArchivedLinesAreKeptAndCanComeBack() throws {
        let line = PendingImports.BankLine(row: row("a", -300, "ATM轉"), accountId: account)
        let invoice = EInvoice(number: "AB12345678", amount: 50, dayKey: "2026-11-30", merchant: "店")
        var pending = PendingImports()
        pending.add([line.row], accountId: account, book: book)
        pending.add([invoice], book: book)
        pending.discard(bank: [line.id], invoices: [invoice.number])
        pending.add([line.row], accountId: account, book: book)
        pending.add([invoice], book: book)
        XCTAssertEqual(pending.count, 0)
        pending = try JSONDecoder().decode(PendingImports.self, from: JSONEncoder().encode(pending))
        XCTAssertEqual(pending.archivedBank, [line])
        XCTAssertEqual(pending.archivedInvoices, [invoice])
        XCTAssertEqual(pending.takeBack(bank: [line], invoices: [invoice], book: book), 0)
        XCTAssertEqual(pending.bank, [line])
        XCTAssertEqual(pending.invoices, [invoice])
        XCTAssertNil(pending.archivedBank)
        XCTAssertNil(pending.archivedInvoices)
    }

    func testLinesThrownAwayByEarlierVersionsJoinTheArchiveWhenReadAgain() {
        let found = row("a", -300, "ATM轉")
        let invoice = EInvoice(number: "AB12345678", amount: 50, dayKey: "2026-11-30", merchant: "店")
        var pending = PendingImports()
        pending.discard(bank: [found.id + "-" + account], invoices: [invoice.number])
        XCTAssertNil(pending.archivedBank)
        pending.add([found], accountId: account, book: book)
        pending.add([invoice], book: book)
        XCTAssertEqual(pending.count, 0)
        XCTAssertEqual(pending.archivedBank?.map(\.row), [found])
        XCTAssertEqual(pending.archivedInvoices, [invoice])
    }

    func testManyArchivedLinesAreAllKept() {
        let invoices = (0..<1500).map { EInvoice(number: "AB\(10_000_000 + $0)", amount: 50, dayKey: "2026-11-30", merchant: "店") }
        var pending = PendingImports()
        pending.add(invoices, book: book)
        pending.discard(bank: [], invoices: Set(invoices.map(\.number)))
        pending.add(invoices, book: book)
        XCTAssertEqual(pending.count, 0)
        XCTAssertEqual(pending.archivedInvoices?.count, 1500)
        XCTAssertEqual(pending.takeBack(bank: [], invoices: invoices, book: book), 0)
        XCTAssertEqual(pending.invoices.count, 1500)
    }

    func testAnArchivedLineThatIsBookedByItsCardRecordStaysArchived() throws {
        var record = row("r", -300, "金融卡 店")
        record.isCardRecord = true
        let statement = row("s", -300, "刷卡 店")
        var pending = PendingImports()
        pending.add([record], accountId: account, book: book)
        let line = PendingImports.BankLine(row: record, accountId: account)
        pending.discard(bank: [line.id], invoices: [])
        try book.importBankRows([statement], ledgerId: ledger, accountId: account)
        let before = pending
        XCTAssertEqual(pending.takeBack(bank: [line], invoices: [], book: book), 1)
        XCTAssertEqual(pending, before)
        XCTAssertEqual(states([row("f", -300, "簽帳扣 店")], pending), [.cardLine])
    }

    func testATopUpDebitNamesItsTransfer() throws {
        let card = try book.addAccount(ledgerId: ledger, name: "悠遊卡", openingMinor: 0).id
        book.append(Transaction(id: "card-1", ledgerId: ledger, accountId: account, categoryId: "", kind: .transfer,
                                amountMinor: 500, dayKey: "2026-11-30", note: "加值", peerAccountId: card))
        XCTAssertEqual(states([row("t", -500, "悠遊卡加值")], PendingImports()), [.paired("card-1")])
    }

    func testArchivedSetAsideLineOutlivesAnotherStartDay() {
        book.append(entry("mine", -300, note: "手記"))
        var pending = PendingImports()
        pending.add([row("c", -300, "ATM轉")], accountId: account, book: book)
        pending.stampRecorded(today: "2026-12-01")
        pending.dismissRecorded(invoices: false)
        pending.dropBank(before: "2026-12-01")
        XCTAssertEqual(pending.hiddenRecorded(today: "2026-12-01").bank.count, 1)
        let line = pending.hiddenRecorded(today: "2026-12-01").bank[0].line
        XCTAssertEqual(pending.takeBack(bank: [line], invoices: [], book: book), 0)
        XCTAssertEqual(pending.bank, [line])
    }
}
