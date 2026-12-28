import XCTest
@testable import StrawCore

final class TransitCardTests: XCTestCase {
    private var b = LedgerBook()
    private var ledger = ""
    private var bank = ""
    private var card = ""

    override func setUpWithError() throws {
        b = LedgerBook()
        ledger = try b.addLedger(name: "個人").id
        bank = try b.addAccount(ledgerId: ledger, name: "銀行", openingMinor: 1_000_000).id
        card = try b.addAccount(ledgerId: ledger, name: "悠遊卡", openingMinor: 0).id
    }

    private let header = ["交易時間", "交易類別", "交易場所", "交易金額", "餘額", "服務業者"]
    private var page: [[[String]]] {
        [[header, ["2026/12/01 08:10", "扣款", "台北車站", "20", "480", "捷運"],
          ["2026/12/01 18:30", "扣款", "台北車站", "20", "460", "捷運"],
          ["2026/12/02 09:00", "加值", "超商", "500", "960", ""],
          ["2026/12/02 09:05", "扣款", "超商", "0", "960", ""],
          ["2026/12/03 10:00", "退款", "超商", "-35", "995", ""]],
         // A later page without the header row.
         [["2026/12/04 07:00", "扣款", "公車", "15", "980", "客運"]]]
    }

    func testSignsZeroRowsAndLaterPages() {
        let rows = TransitCard.easycard.rows(tables: page)
        XCTAssertEqual(rows.map(\.amountMinor), [-2000, -2000, 50000, 3500, -1500])
        XCTAssertEqual(rows.map(\.isTopUp), [false, false, true, false, false])
        XCTAssertEqual(rows.first?.time, "08:10")
        XCTAssertEqual(Set(rows.map(\.id)).count, 5)
        XCTAssertEqual(rows, TransitCard.easycard.rows(tables: page))
    }

    func testTopUpIsATransferAndImportsOnce() throws {
        var rows = TransitCard.easycard.rows(tables: page)
        for i in rows.indices where rows[i].isTopUp { rows[i].transferFrom = bank }
        XCTAssertEqual(try b.importBankRows(rows, ledgerId: ledger, accountId: card), 5)
        let top = try XCTUnwrap(b.transactions.first { $0.kind == .transfer })
        XCTAssertEqual([top.accountId, top.peerAccountId, "\(top.amountMinor)"], [bank, card, "50000"])
        XCTAssertEqual(try b.importBankRows(rows, ledgerId: ledger, accountId: card), 0)
        // The bank statement's line for the same top-up is already covered.
        let debit = BankRow(id: "bank-x", dayKey: "2026-12-02", amountMinor: -50000, summary: "自動加值")
        XCTAssertTrue(b.newBankRows([debit], accountId: bank).isEmpty)
    }

    func testEqualRideSeenLaterIsStillNew() throws {
        let rows = TransitCard.easycard.rows(tables: page)
        _ = try b.importBankRows([rows[0]], ledgerId: ledger, accountId: card)
        XCTAssertEqual(b.newBankRows(rows, accountId: card).filter { $0.amountMinor == -2000 }.count, 1)
    }
}
