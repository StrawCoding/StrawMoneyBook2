import XCTest
@testable import StrawCore

final class CustomBankTests: XCTestCase {
    func testDomainAndHost() {
        let bank = CustomBank(name: "x", url: "https://ebank.example.com.tw/login?a=1")
        XCTAssertEqual(bank.domain, "example.com.tw")
        XCTAssertTrue(bank.owns(host: "m.example.com.tw"))
        XCTAssertFalse(bank.owns(host: "example.com.tw.evil.com"))
        XCTAssertFalse(bank.owns(host: "evilexample.com.tw"))
        XCTAssertNil(CustomBank(name: "x", url: "http://example.com").domain)
        XCTAssertNil(CustomBank(name: "x", url: "https://192.168.0.1").domain)
    }

    func testOnlyLookingUpIsPressedAgain() {
        for label in ["帳戶查詢", "交易明細", "存款總覽"] { XCTAssertTrue(CustomBank.isSafeStep(label), label) }
        for label in ["轉帳查詢", "繳費明細", "約定帳戶查詢", "確認", "登出", ""] { XCTAssertFalse(CustomBank.isSafeStep(label), label) }
    }

    func testRowsHaveTheBanksOwnIds() {
        let bank = CustomBank(id: "b1", name: "x", url: "https://a.com")
        let rows = bank.rows(tables: [[["交易日", "摘要", "支出", "存入"], ["115/12/01", "測試", "100", ""]]])
        XCTAssertEqual(rows.map(\.amountMinor), [-10000])
        XCTAssertTrue(rows[0].id.hasPrefix("bank-b1-"))
    }
}
