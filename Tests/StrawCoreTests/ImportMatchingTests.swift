import Foundation
import XCTest
@testable import StrawCore

final class ImportMatchingTests: XCTestCase {
    private var b = LedgerBook()
    private var ledger = "", bank = "", wallet = "", food = "", daily = ""

    override func setUpWithError() throws {
        b = LedgerBook()
        ledger = try b.addLedger(name: "個人").id
        bank = try b.addAccount(ledgerId: ledger, name: "華南", openingMinor: 0).id
        wallet = try b.addAccount(ledgerId: ledger, name: "現金", openingMinor: 0).id
        food = try b.addCategory(ledgerId: ledger, name: "飲食", kind: .expense).id
        daily = try b.addCategory(ledgerId: ledger, name: "生活用品", kind: .expense).id
    }

    private func row(_ id: String, _ day: String, _ amount: Int, _ summary: String = "刷卡 XX") -> BankRow {
        BankRow(id: "bank-hncb-" + id, dayKey: day, amountMinor: MinorAmount(-amount * 100), summary: summary)
    }

    private func invoice(_ number: String, _ day: String, _ amount: Int64, _ merchant: String) -> EInvoice {
        EInvoice(number: number, amount: amount, dayKey: day, merchant: merchant)
    }

    private func typed(_ day: String, _ amount: Double, account: String, id: String = UUID().uuidString) throws {
        _ = try b.saveTransaction(id: id, ledgerId: ledger, kind: .expense, accountId: account, categoryId: food,
                                  amountMajor: amount, dayKey: day)
    }

    // MARK: - Already recorded

    func testRecordedLinesAreSetAsideAndCanBeTakenBack() throws {
        try typed("2026-12-01", 110, account: bank)
        var pending = PendingImports()
        pending.add([row("a", "2026-12-01", 110), row("b", "2026-12-02", 90)], accountId: bank, book: b)
        pending.add([invoice("AB00000001", "2026-12-02", 110, "店")], book: b)
        XCTAssertEqual(pending.bank.map(\.row.id), ["bank-hncb-b"])
        XCTAssertEqual(pending.recordedBank?.map(\.line.row.id), ["bank-hncb-a"])
        XCTAssertEqual(pending.invoices, [])
        XCTAssertEqual(pending.recordedInvoices?.map(\.id), ["AB00000001"])
        XCTAssertEqual(pending.count, 1)

        pending.force(bank: ["bank-hncb-a-" + bank], invoices: ["AB00000001"], book: b)
        XCTAssertEqual(pending.count, 3)
        XCTAssertNil(pending.recordedBank)
        XCTAssertNil(pending.recordedInvoices)
        XCTAssertEqual(try b.importBankRows(pending.rows(accountId: bank), ledgerId: ledger, accountId: bank,
                                            force: ["bank-hncb-a"]), 2)
    }

    func testDeletingTheRecordBringsTheLineBack() throws {
        try typed("2026-12-01", 110, account: bank, id: "mine")
        var pending = PendingImports()
        pending.add([row("a", "2026-12-01", 110)], accountId: bank, book: b)
        XCTAssertEqual(pending.count, 0)
        try b.deleteTransaction(id: "mine")
        pending.prune(book: b)
        XCTAssertEqual(pending.count, 1)
        XCTAssertNil(pending.recordedBank)
    }

    /// The list is pruned whenever it changes: a second prune must leave it alone.
    func testPruningTwiceChangesNothing() throws {
        try typed("2026-12-01", 110, account: bank)
        var pending = PendingImports()
        pending.add([row("b", "2026-12-01", 110), row("a", "2026-12-01", 110), row("c", "2026-11-30", 5)],
                    accountId: bank, book: b)
        let once = pending
        pending.prune(book: b)
        XCTAssertEqual(pending, once)
        XCTAssertEqual(pending.count, 2)
    }

    func testOneRecordAccountsForOneInvoice() throws {
        try typed("2026-12-01", 50, account: wallet)
        let found = b.recordedInvoices([invoice("AB00000001", "2026-12-01", 50, "甲"), invoice("AB00000002", "2026-12-01", 50, "乙")])
        XCTAssertEqual(found.count, 1)
    }

    func testLateCardRecordBookedFirstHoldsTheInvoice() throws {
        _ = try b.autoImportBankRows([row("a", "2026-12-10", 100, "簽章金融卡交易")], ledgerId: ledger, accountId: bank)
        let late = invoice("AB00000001", "2026-12-04", 100, "店")
        let result = try b.autoImportInvoices([late], ledgerId: ledger, accountId: wallet)
        XCTAssertEqual(result.added, 0)
        XCTAssertEqual(b.transactions.count, 1)
        let match = try XCTUnwrap(b.recordedInvoices([late], ledgerId: ledger)["AB00000001"])
        XCTAssertEqual(try b.autoImportInvoices([late], ledgerId: ledger, accountId: nil, into: match).merged, 1)
        XCTAssertEqual(b.transactions.count, 1)
    }

    func testDailyInvoicesPairWithEarlierBankEntries() throws {
        let days = ["2026-12-01", "2026-12-02", "2026-12-03"]
        _ = try b.autoImportBankRows(days.enumerated().map { row("\($0.offset)", $0.element, 50) },
                                     ledgerId: ledger, accountId: bank)
        let result = try b.autoImportInvoices(days.enumerated().map { invoice("AB0000000\($0.offset)", $0.element, 50, "店") },
                                              ledgerId: ledger, accountId: wallet)
        XCTAssertEqual(result.merged, 3)
        XCTAssertEqual(b.transactions.count, 3)
    }

    func testMergeSurvivesAConfirmationOnAnotherDevice() throws {
        _ = try b.autoImportInvoices([invoice("AB00000001", "2026-12-01", 80, "店")], ledgerId: ledger, accountId: wallet)
        let base = b.syncItems(ledgerId: ledger)
        var other = b
        try other.confirmImport(id: "einvoice-AB00000001", categoryId: daily)
        _ = try b.autoImportBankRows([row("a", "2026-12-01", 80)], ledgerId: ledger, accountId: bank)
        let mine = b.syncItems(ledgerId: ledger), theirs = other.syncItems(ledgerId: ledger)
        for (local, remote) in [(mine, theirs), (theirs, mine)] {
            var device = b
            device.applySync(LedgerSync.merge(base: base, local: local, remote: remote), ledgerId: ledger)
            XCTAssertEqual(device.transactions.map(\.id), ["bank-hncb-a-" + bank])
            XCTAssertEqual(device.transactions.first?.categoryId, daily)
        }
    }

    func testAPlaceNameIsNoReasonForACategory() {
        func entry(_ text: String) -> CategoryModel.Entry {
            CategoryModel.Entry(text: text, amountMinor: -10000, dayKey: "2026-12-01")
        }
        let model = CategoryModel([("a", entry("台南牛肉湯")), ("a", entry("台南米糕")), ("b", entry("加油站"))])
        XCTAssertNil(model.guess(entry("大同醫院台南分院")))
    }

    func testDeletedAdvanceLineKeepsTheStatementLineOut() throws {
        let rows = [row("a", "2026-12-01", 100, "簽帳扣款"), row("s", "2026-12-01", 100, "刷卡 店")]
        _ = try b.importBankRows([rows[0]], ledgerId: ledger, accountId: bank)
        try b.deleteTransaction(id: "bank-hncb-a-" + bank)
        XCTAssertEqual(try b.importBankRows(rows, ledgerId: ledger, accountId: bank), 0)
    }

    func testOneSideFromEachDeviceIsJoinedBySync() throws {
        let base = b.syncItems(ledgerId: ledger)
        var other = b
        _ = try other.autoImportInvoices([invoice("AB00000001", "2026-12-01", 80, "店")], ledgerId: ledger, accountId: wallet)
        _ = try b.autoImportBankRows([row("a", "2026-12-02", 80)], ledgerId: ledger, accountId: bank)
        let merged = LedgerSync.merge(base: base, local: b.syncItems(ledgerId: ledger),
                                      remote: other.syncItems(ledgerId: ledger))
        for var device in [b, other] {
            device.applySync(merged, ledgerId: ledger)
            XCTAssertEqual(device.transactions.map(\.id), ["bank-hncb-a-" + bank])
            XCTAssertEqual(device.transactions.first?.dayKey, "2026-12-01")
        }
    }

    func testOneCorrectionIsRememberedForTheSameShop() throws {
        try typed("2026-12-01", 30, account: wallet)
        _ = try b.saveTransaction(id: "x", ledgerId: ledger, kind: .expense, accountId: wallet, categoryId: daily,
                                  amountMajor: 60, dayKey: "2026-12-02")
        b.transactions[b.transactions.count - 1].note = "巷口小店"
        XCTAssertEqual(b.rememberedCategory(ledgerId: ledger, kind: .expense, text: "巷口小店"), daily)
        XCTAssertNil(b.rememberedCategory(ledgerId: ledger, kind: .expense, text: "刷卡"))
    }

    func testJoiningAcrossDevicesKeepsWhatTheUserChose() throws {
        let base = b.syncItems(ledgerId: ledger)
        var other = b
        _ = try other.autoImportInvoices([invoice("AB00000001", "2026-12-01", 80, "巷口小店")], ledgerId: ledger, accountId: wallet)
        other.transactions[0].categoryId = daily
        other.transactions[0].includeInBudget = false
        _ = try b.autoImportBankRows([row("a", "2026-12-01", 80)], ledgerId: ledger, accountId: bank)
        b.applySync(LedgerSync.merge(base: base, local: b.syncItems(ledgerId: ledger),
                                     remote: other.syncItems(ledgerId: ledger)), ledgerId: ledger)
        XCTAssertEqual(b.transactions.count, 1)
        XCTAssertEqual(b.transactions[0].categoryId, daily)
        XCTAssertEqual(b.transactions[0].includeInBudget, false)
        XCTAssertEqual(b.rememberedCategory(ledgerId: ledger, kind: .expense, text: "巷口小店"), daily)
    }

    func testSharedLedgersAndDailyPurchasesAcrossDevices() throws {
        let base = b.syncItems(ledgerId: ledger)
        var other = b
        let days = ["2026-12-01", "2026-12-02"]
        _ = try other.autoImportInvoices(days.enumerated().map { invoice("AB0000000\($0.offset)", $0.element, 80, "店") },
                                         ledgerId: ledger, accountId: wallet)
        _ = try b.autoImportBankRows(days.enumerated().map { row("\($0.offset)", $0.element, 80) },
                                     ledgerId: ledger, accountId: bank)
        let merged = LedgerSync.merge(base: base, local: b.syncItems(ledgerId: ledger),
                                      remote: other.syncItems(ledgerId: ledger))
        var shared = b
        shared.applySync(merged, ledgerId: ledger, joinSides: false)
        XCTAssertEqual(shared.transactions.count, 4)
        b.applySync(merged, ledgerId: ledger)
        XCTAssertEqual(b.transactions.count, 2)
    }

    func testSetAsideLinesLeaveTheViewButStayKnown() throws {
        try typed("2026-12-01", 110, account: bank, id: "mine")
        var pending = PendingImports()
        let rows = [row("a", "2026-12-01", 110)]
        pending.add(rows, accountId: bank, book: b)
        pending.stampRecorded(today: "2026-12-01")
        XCTAssertEqual(pending.recentRecorded(today: "2026-12-07").bank.count, 1)
        XCTAssertEqual(pending.recentRecorded(today: "2026-12-08").bank.count, 0)
        pending.dismissRecorded(invoices: false)
        pending.add(rows, accountId: bank, book: b)
        pending.stampRecorded(today: "2026-12-02")
        XCTAssertEqual(pending.recentRecorded(today: "2026-12-02").bank.count, 0)
        XCTAssertEqual(pending.count, 0)
        try b.deleteTransaction(id: "mine")
        pending.prune(book: b)
        XCTAssertEqual(pending.count, 1)
    }

    func testDiscardAndRestore() throws {
        var pending = PendingImports()
        pending.add([row("a", "2026-12-01", 110)], accountId: bank, book: b)
        let line = pending.bank[0]
        pending.discard(bank: [line.id], invoices: [])
        XCTAssertEqual(pending.count, 0)
        pending.restore(bank: [line], invoices: [], book: b)
        XCTAssertEqual(pending.bank, [line])
        XCTAssertNil(pending.discarded)
    }

    // MARK: - Bank and invoice of one purchase

    func testBankRowTakesOverTheInvoiceEntry() throws {
        _ = try b.importInvoices([invoice("AB00000001", "2026-12-01", 120, "麥當勞")], ledgerId: ledger,
                                 accountId: wallet, categoryId: "")
        let result = try b.autoImportBankRows([row("a", "2026-12-02", 120)], ledgerId: ledger, accountId: bank)
        XCTAssertEqual(result.merged, 1)
        XCTAssertEqual(result.added, 0)
        XCTAssertEqual(b.transactions.count, 1)
        let entry = b.transactions[0]
        XCTAssertEqual(entry.accountId, bank)
        XCTAssertEqual(entry.categoryId, food)
        XCTAssertEqual(entry.note, "刷卡 XX 麥當勞")
        XCTAssertEqual(entry.dayKey, "2026-12-01")
        XCTAssertTrue(b.hasInvoice("AB00000001"))
        // The next sync of the same days adds nothing.
        let again = try b.autoImportBankRows([row("a", "2026-12-02", 120)], ledgerId: ledger, accountId: bank)
        XCTAssertEqual(again, AutoImportResult())
        XCTAssertEqual(b.transactions.count, 1)
    }

    func testWaitingInvoiceIsBookedWithTheBankRow() throws {
        let paper = invoice("AB00000001", "2026-12-01", 120, "麥當勞")
        let result = try b.autoImportBankRows([row("a", "2026-12-01", 120)], ledgerId: ledger, accountId: bank,
                                              waiting: [paper], invoiceLedgerId: ledger)
        XCTAssertEqual(result.merged, 1)
        XCTAssertEqual(b.transactions.map(\.accountId), [bank])
        XCTAssertEqual(b.transactions[0].categoryId, food)
        var pending = PendingImports()
        pending.add([paper], book: b)
        XCTAssertEqual(pending.count, 0)
    }

    func testInvoiceJoinsTheBankEntryAndNamesIt() throws {
        let first = try b.autoImportBankRows([row("a", "2026-12-01", 120)], ledgerId: ledger, accountId: bank)
        XCTAssertEqual(first.review.count, 1)
        let result = try b.autoImportInvoices([invoice("AB00000001", "2026-12-01", 120, "麥當勞")], ledgerId: ledger,
                                              accountId: wallet)
        XCTAssertEqual(result.merged, 1)
        XCTAssertEqual(result.resolved, first.review)
        XCTAssertEqual(b.transactions.count, 1)
        XCTAssertEqual(b.transactions[0].accountId, bank)
        XCTAssertEqual(b.transactions[0].categoryId, food)
        XCTAssertTrue(b.hasInvoice("AB00000001"))
    }

    func testUserCategorySurvivesAMerge() throws {
        _ = try b.autoImportBankRows([row("a", "2026-12-01", 120)], ledgerId: ledger, accountId: bank)
        try b.confirmImport(id: b.transactions[0].id, categoryId: daily)
        _ = try b.autoImportInvoices([invoice("AB00000001", "2026-12-01", 120, "麥當勞")], ledgerId: ledger, accountId: wallet)
        XCTAssertEqual(b.transactions[0].categoryId, daily)
    }

    func testDeletingTheMergedEntryBringsNothingBack() throws {
        _ = try b.importInvoices([invoice("AB00000001", "2026-12-01", 120, "店")], ledgerId: ledger,
                                 accountId: wallet, categoryId: "")
        _ = try b.autoImportBankRows([row("a", "2026-12-01", 120)], ledgerId: ledger, accountId: bank)
        try b.deleteTransaction(id: b.transactions[0].id)
        XCTAssertEqual(b.transactions, [])
        XCTAssertTrue(b.hasInvoice("AB00000001"))
        _ = try b.autoImportBankRows([row("a", "2026-12-01", 120)], ledgerId: ledger, accountId: bank)
        XCTAssertEqual(b.transactions, [])
    }

    func testWithdrawalAndAmbiguousPaymentsWait() throws {
        _ = try b.importInvoices([invoice("AB00000001", "2026-12-01", 100, "店")], ledgerId: ledger,
                                 accountId: wallet, categoryId: "")
        var result = try b.autoImportBankRows([row("w", "2026-12-01", 100, "提款")], ledgerId: ledger, accountId: bank)
        XCTAssertEqual(result, AutoImportResult())
        result = try b.autoImportBankRows([row("a", "2026-12-02", 100), row("c", "2026-12-03", 100)],
                                          ledgerId: ledger, accountId: bank)
        XCTAssertEqual(result, AutoImportResult())
        XCTAssertEqual(b.transactions.count, 1)
    }

    func testInvoiceRecordedByHandIsNotBooked() throws {
        try typed("2026-12-01", 75, account: wallet)
        let result = try b.autoImportInvoices([invoice("AB00000001", "2026-12-01", 75, "店")], ledgerId: ledger, accountId: wallet)
        XCTAssertEqual(result, AutoImportResult())
        XCTAssertEqual(b.transactions.count, 1)
    }

    func testUnknownInvoiceIsBookedAndQueued() throws {
        let result = try b.autoImportInvoices([invoice("AB00000001", "2026-12-01", 75, "某某")], ledgerId: ledger, accountId: wallet)
        XCTAssertEqual(result.added, 1)
        XCTAssertEqual(result.review, ["einvoice-AB00000001"])
        var pending = PendingImports()
        pending.queueReview(result.review)
        pending.prune(book: b)
        XCTAssertEqual(pending.review, ["einvoice-AB00000001"])
        pending.finishReview(["einvoice-AB00000001"])
        XCTAssertNil(pending.review)
    }

    /// The shop's name outweighs what the bank line suggests.
    func testMerchantOutweighsSummary() throws {
        for i in 0..<4 {
            _ = try b.saveTransaction(id: "f\(i)", ledgerId: ledger, kind: .expense, accountId: bank, categoryId: food,
                                      amountMajor: 80, dayKey: "2026-11-0\(i + 1)", extras: TransactionExtras(note: "阿明便當"))
            _ = try b.saveTransaction(id: "d\(i)", ledgerId: ledger, kind: .expense, accountId: bank, categoryId: daily,
                                      amountMajor: 80, dayKey: "2026-11-0\(i + 1)", extras: TransactionExtras(note: "刷卡消費"))
        }
        XCTAssertEqual(b.mergedCategory(ledgerId: ledger, amountMinor: -8000, merchant: "阿明便當", summary: "刷卡消費",
                                        dayKey: "2026-12-01", time: nil, accountId: bank, learn: true), food)
        XCTAssertNil(b.mergedCategory(ledgerId: ledger, amountMinor: -8000, merchant: "阿明便當", summary: "刷卡消費",
                                      dayKey: "2026-12-01", time: nil, accountId: bank, learn: false))
    }

    // MARK: - Found by review

    func testOneInvoiceEntryHidesOnlyOnePayment() throws {
        _ = try b.importInvoices([invoice("AB00000001", "2026-12-01", 65, "店")], ledgerId: ledger,
                                 accountId: bank, categoryId: "")
        var pending = PendingImports()
        pending.add([row("a", "2026-12-01", 65), row("b", "2026-12-02", 65)], accountId: bank, book: b)
        XCTAssertEqual(pending.count, 1)
        XCTAssertEqual(pending.recordedBank?.count, 1)
    }

    func testForcedLineIsNotMergedByTheNextSync() throws {
        _ = try b.autoImportInvoices([invoice("AB00000001", "2026-12-01", 65, "店")], ledgerId: ledger, accountId: wallet)
        let result = try b.autoImportBankRows([row("a", "2026-12-01", 65)], ledgerId: ledger, accountId: bank,
                                              forced: ["bank-hncb-a"])
        XCTAssertEqual(result, AutoImportResult())
        XCTAssertEqual(b.transactions.count, 1)
    }

    func testConfirmedCategorySurvivesAMerge() throws {
        _ = try b.importBankRows([row("a", "2026-12-01", 120)], ledgerId: ledger, accountId: bank,
                                 choices: ["bank-hncb-a": ImportChoice(categoryId: daily, reimbursable: false)])
        b.markConfirmed(ids: [b.transactions[0].id])
        _ = try b.autoImportInvoices([invoice("AB00000001", "2026-12-01", 120, "麥當勞")], ledgerId: ledger, accountId: wallet)
        XCTAssertEqual(b.transactions[0].categoryId, daily)
    }

    func testEntryTheUserMovedIsNotReplaced() throws {
        _ = try b.importInvoices([invoice("AB00000001", "2026-12-01", 65, "店")], ledgerId: ledger,
                                 accountId: wallet, categoryId: "")
        b.transactions[0].note = "付現 早餐"
        let result = try b.autoImportBankRows([row("a", "2026-12-01", 65)], ledgerId: ledger, accountId: bank)
        XCTAssertEqual(result.merged, 0)
        XCTAssertEqual(b.transactions.map(\.note), ["付現 早餐"])
    }

    func testDailyPurchasesPairByDay() throws {
        _ = try b.importInvoices([invoice("AB00000001", "2026-12-01", 65, "店"), invoice("AB00000002", "2026-12-02", 65, "店")],
                                 ledgerId: ledger, accountId: wallet, categoryId: "")
        let result = try b.autoImportBankRows([row("a", "2026-12-01", 65), row("b", "2026-12-02", 65)],
                                              ledgerId: ledger, accountId: bank)
        XCTAssertEqual(result.merged, 2)
        XCTAssertEqual(b.transactions.map(\.accountId), [bank, bank])
    }

    func testAnotherLedgersEntryIsNoRecord() throws {
        let other = try b.addLedger(name: "家用").id
        let cash = try b.addAccount(ledgerId: other, name: "現金", openingMinor: 0).id
        _ = try b.saveTransaction(id: "x", ledgerId: other, kind: .expense, accountId: cash, categoryId: "",
                                  amountMajor: 65, dayKey: "2026-12-01", allowNoCategory: true)
        let result = try b.autoImportInvoices([invoice("AB00000001", "2026-12-01", 65, "某某")], ledgerId: ledger, accountId: wallet)
        XCTAssertEqual(result.added, 1)
    }

    func testMergedInvoiceDoesNotComeBackBySync() throws {
        _ = try b.importInvoices([invoice("AB00000001", "2026-12-01", 65, "店")], ledgerId: ledger,
                                 accountId: wallet, categoryId: "")
        let before = b.transactions[0]
        _ = try b.autoImportBankRows([row("a", "2026-12-01", 65)], ledgerId: ledger, accountId: bank)
        b.transactions.append(before)
        b.applySync(b.syncItems(ledgerId: ledger), ledgerId: ledger)
        XCTAssertEqual(b.transactions.map(\.accountId), [bank])
    }

    func testCompanyFormsAloneNameNothing() throws {
        for i in 0..<4 {
            _ = try b.saveTransaction(id: "f\(i)", ledgerId: ledger, kind: .expense, accountId: bank, categoryId: food,
                                      amountMajor: 80, dayKey: "2026-11-0\(i + 1)",
                                      extras: TransactionExtras(note: "刷卡消費 阿明餐飲股份有限公司"))
            _ = try b.saveTransaction(id: "d\(i)", ledgerId: ledger, kind: .expense, accountId: bank, categoryId: daily,
                                      amountMajor: 300, dayKey: "2026-11-0\(i + 1)",
                                      extras: TransactionExtras(note: "簽帳扣 大家百貨股份有限公司"))
        }
        let model = b.categoryModel(ledgerId: ledger, kind: .expense)
        for text in ["長庚醫院股份有限公司", "刷卡消費", "簽帳扣"] {
            XCTAssertNil(model.guess(CategoryModel.Entry(text: text, amountMinor: -8000, dayKey: "2026-12-01")), text)
        }
    }
}
