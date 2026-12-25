import XCTest
@testable import StrawCore

final class EInvoiceTests: XCTestCase {
    func testReadsThePlatformShapes() {
        let json = """
        {"code":200,"data":{"content":[
          {"invoiceNumber":"AB12345678","totalAmount":"1,250","invoiceDate":"2026/12/01","sellerName":"全家"},
          {"invNum":"CD12345678","invAmount":80,"invDate":{"year":115,"month":12,"date":2}},
          {"invoiceNumber":"EF12345678","amount":30,"invoiceDate":"20261203"},
          {"invoiceNumber":"AB12345678","totalAmount":"1,250","invoiceDate":"2026/12/01"},
          {"invoiceNumber":"GH12345678","totalAmount":0,"invoiceDate":"2026/12/01"}
        ]}}
        """
        let list = EInvoice.parse(json: json)
        XCTAssertEqual(list.map(\.number), ["AB12345678", "CD12345678", "EF12345678"])
        XCTAssertEqual(list.map(\.amount), [1250, 80, 30])
        XCTAssertEqual(list.map(\.dayKey), ["2026-12-01", "2026-12-02", "2026-12-03"])
        XCTAssertEqual(EInvoice.parse(json: "not json"), [])
    }

    func testImportsOnce() throws {
        var b = LedgerBook()
        _ = try b.addLedger(id: "L", name: "個人")
        try b.saveAccount(id: "cash", ledgerId: "L", profile: AccountProfile(name: "現金"))
        _ = try b.addCategory(ledgerId: "L", name: "雜支", kind: .expense, id: "c")
        let list = [EInvoice(number: "AB12345678", amount: 100, dayKey: "2026-12-01", merchant: "全家")]
        XCTAssertEqual(try b.importInvoices(list, ledgerId: "L", accountId: "cash", categoryId: "c").imported, 1)
        XCTAssertEqual(b.balance(accountId: "cash"), -10_000)
        try b.deleteTransaction(id: "einvoice-AB12345678")
        XCTAssertEqual(try b.importInvoices(list, ledgerId: "L", accountId: "cash", categoryId: "c").skipped, 1)
    }
}
