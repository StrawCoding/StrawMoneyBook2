import Foundation
import XCTest
@testable import StrawCore

let today = CivilDate(dayKey: "2026-12-15")!

let smbBackup = """
{"tables":{
"ledgers":[{"id":"L","name":"SMB帳","budget_period_mode":"pay_cycle","budget_pay_day":5}],
"account_groups":[{"id":"g1","name":"銀行","sort_order":2},{"id":"g2","name":"現金","sort_order":1}],
"accounts":[{"id":"a1","name":"玉山","group_id":"g1","opening_balance_minor":500000,"account_kind":"cash","sort_order":2,"icon":"fa-solid fa-building-columns"},
 {"id":"a2","name":"錢包","group_id":"g2","opening_balance_minor":10000,"account_kind":"cash","sort_order":1},
 {"id":"a3","name":"卡","account_kind":"credit","statement_close_day":10,"payment_due_day":25},
 {"id":"a4","name":"美元","currency_code":"usd","opening_balance_minor":20000},
 {"id":"a5","name":"筒","opening_balance_minor":0}],
"category_groups":[{"id":"cg","name":"生活"}],
"categories":[{"id":"c1","name":"餐飲","kind":"expense","group_id":"cg","icon":"fa-utensils"},{"id":"c2","name":"交通","kind":"expense","group_id":"cg"},{"id":"c3","name":"投資損益","kind":"both"},{"id":"c4","name":"退款","kind":"income"}],
"counterparties":[{"id":"p","name":"小明"}],
"loans":[{"id":"ln","direction":"lend","principal_minor":100000,"start_date":"2026-11-01","counterparty_id":"p","interest_rule_json":"{\\"presetInterestMinor\\":5000}","status":"active"}],
"loan_payments":[{"id":"lp","loan_id":"ln","paid_at":"2026-12-01","principal_component_minor":30000,"interest_component_minor":1000,"account_id":"a1","generated_tx_id":"t8","generated_interest_tx_id":"t9"}],
"securities":[{"id":"s","symbol":"0050","name":"台灣50","manual_price_minor":20000,"settlement_account_id":"a1"}],
"security_transactions":[{"id":"st","security_id":"s","type":"buy","quantity":10,"price_minor":15000,"fee_minor":2000,"cash_account_id":"a1","occurred_at":"2026-11-05","principal_minor":150000,"cash_principal_tx_id":"t10","settlement_status":"settled"}],
"budgets":[{"id":"b","period_key":"2026-12"}],
"budget_items":[{"budget_id":"b","scope_type":"category","category_id":"c1","amount_minor":300000},{"budget_id":"b","scope_type":"category","category_id":"c2","amount_minor":1000,"amount_mode":"daily_average","day_rule_unit":"weekday","day_rule_values_json":"[1,2,3]","budget_container_id":"ct"}],
"budget_containers":[{"id":"ct","budget_id":"b","name":"通勤","amount_minor":50000,"surplus_mode":"save"}],
"savings_jars":[{"account_id":"a5","target_amount_minor":100000,"auto_save_source_account_id":"a1","auto_save_amount_minor":1000,"auto_save_start_date":"2026-12-01","auto_save_interval_unit":"week"}],
"app_settings":[{"key":"subscription_tracker.items","value_json":"[{\\"name\\":\\"影音\\",\\"accountId\\":\\"a1\\",\\"categoryId\\":\\"c1\\",\\"amountMinor\\":39000,\\"startDate\\":\\"2026-10-31\\"}]"},
 {"key":"ai_bookkeeping.auto_fill_rules","value_json":"[{\\"keyword\\":\\"午餐\\",\\"categoryId\\":\\"c1\\",\\"accountId\\":\\"a2\\",\\"amountMajor\\":100}]"}],
"reimbursements":[{"id":"r1","title":"出差","status":"paid","paid_at":"2026-12-10","created_at":"2026-12-02","counterparty_id":"p"}],
"reimbursement_items":[{"reimbursement_id":"r1","transaction_id":"t2","amount_minor":0},{"reimbursement_id":"r1","description":"雜支","amount_minor":3000}],
"reimbursement_payments":[{"id":"rp","reimbursement_id":"r1","paid_at":"2026-12-10","account_id":"a1","amount_minor":15000,"generated_tx_id":"t11"}],
"transactions":[
 {"id":"t1","type":"expense","account_id":"a2","category_id":"c1","amount_minor":-8000,"occurred_at":"2026-12-03 12:30","note":"午餐便當","origin_type":"manual"},
 {"id":"t2","type":"expense","account_id":"a1","category_id":"c2","amount_minor":-12000,"occurred_at":"2026-12-04T01:00:00.000Z","note":"高鐵","is_reimbursable":1},
 {"id":"t3","type":"transfer","account_id":"a1","amount_minor":-20500,"occurred_at":"2026-12-05","transfer_group_id":"tg"},
 {"id":"t4","type":"transfer","account_id":"a2","amount_minor":20000,"occurred_at":"2026-12-05","transfer_group_id":"tg"},
 {"id":"t5","type":"income","account_id":"a1","category_id":"c3","amount_minor":5000,"occurred_at":"2026-12-06"},
 {"id":"t6","type":"income","account_id":"a1","category_id":"c4","amount_minor":2000,"occurred_at":"2026-12-07","note":"退款：午餐","external_ref_id":"t1"},
 {"id":"t7","type":"expense","account_id":"a4","category_id":"c1","amount_minor":-1000,"occurred_at":"2026-12-08"},
 {"id":"t8","type":"income","account_id":"a1","amount_minor":30000,"occurred_at":"2026-12-01","origin_type":"loan_payment","external_ref_id":"ln"},
 {"id":"t9","type":"income","account_id":"a1","amount_minor":1000,"occurred_at":"2026-12-01"},
 {"id":"t10","type":"expense","account_id":"a1","amount_minor":-152000,"occurred_at":"2026-11-05"},
 {"id":"t11","type":"income","account_id":"a1","amount_minor":15000,"occurred_at":"2026-12-10"}
]}}
"""

final class Gen: XCTestCase {
    func build() throws -> LedgerBook {
        var b = LedgerBook()
        _ = try b.addLedger(id: "L", name: "日常")
        b.seedDefaults(ledgerId: "L", categories: false)
        for (id, name, open) in [("bank", "華南", 1_000_000), ("cash", "現金", 50_000), ("easy", "悠遊卡", 3_000), ("jar", "旅費筒", 0)] {
            _ = try b.addAccount(ledgerId: "L", name: name, openingMinor: MinorAmount(open), id: id)
        }
        var card = AccountProfile(name: "信用卡", kind: .credit, group: "卡片", openingMinor: 0)
        card.closeDay = 10; card.dueDay = 25; card.creditLimitMinor = 5_000_000
        try b.saveAccount(id: "card", ledgerId: "L", profile: card)
        var usd = AccountProfile(name: "美元", kind: .cash, group: "外幣", openingMinor: 10_000)
        usd.currency = "USD"
        try b.saveAccount(id: "usd", ledgerId: "L", profile: usd)
        try b.setRate(currency: "USD", rate: 31.5)
        for (id, name, kind) in [("food", "飲食", CategoryKind.expense), ("move", "交通", .expense), ("fun", "娛樂", .expense), ("pay", "薪資", .income), ("misc", "其他", .income)] {
            _ = try b.addCategory(ledgerId: "L", name: name, kind: kind, id: id)
        }
        let entries: [(String, TransactionKind, String, String?, String, Double, String, String)] = [
            ("e1", .expense, "cash", nil, "food", 85, "2026-12-01", "早餐 蛋餅"),
            ("e2", .expense, "cash", nil, "food", 120, "2026-12-02", "午餐便當"),
            ("e3", .expense, "bank", nil, "move", 1490, "2026-12-03", "高鐵 台北"),
            ("e4", .expense, "card", nil, "fun", 330, "2026-12-04", "電影票"),
            ("e5", .income, "bank", nil, "pay", 42000, "2026-12-05", "薪水"),
            ("e6", .transfer, "bank", "cash", "", 2000, "2026-12-06", "提款"),
            ("e7", .expense, "usd", nil, "fun", 9.99, "2026-12-07", "Steam"),
            ("e8", .expense, "cash", nil, "food", 95, "2026-11-20", "晚餐 麵"),
            ("e9", .expense, "card", nil, "food", 660, "2026-11-28", "聚餐"),
            ("e10", .expense, "bank", nil, "move", 300, "2026-12-10", "加油"),
        ]
        for (id, kind, account, peer, category, major, day, note) in entries {
            var extras = TransactionExtras()
            extras.note = note; extras.time = "12:00"
            if id == "e3" { extras.isReimbursable = true }
            try b.saveTransaction(id: id, ledgerId: "L", kind: kind, accountId: account, peerAccountId: peer, categoryId: category, amountMajor: major, dayKey: day, extras: extras)
        }
        try b.addRefund(of: "e4", amountMinor: 10_000, dayKey: "2026-12-08")
        try b.addLoan(id: "loanA", ledgerId: "L", counterparty: "阿華", isLend: true, principalMinor: 100_000, presetInterestMinor: 2_000, dayKey: "2026-12-02", accountId: "bank")
        try b.repayLoan(loanId: "loanA", amountMinor: 30_000, dayKey: "2026-12-09", accountId: "cash", id: "payA")
        try b.addLoan(id: "loanB", ledgerId: "L", counterparty: "銀行", isLend: false, principalMinor: 500_000, dayKey: "2026-11-02", accountId: "bank")
        try b.addAdvance(id: "adv1", ledgerId: "L", accountId: "bank", amountMinor: 20_000, day: "2026-12-01", note: "公司代墊")
        try b.createClaim(id: "claim1", ledgerId: "L", title: "十二月出差", transactionIds: ["e3"], lines: [ClaimLine(id: "line1", title: "津貼", amountMinor: 50_000)], day: "2026-12-05", counterparty: "公司")
        try b.setClaimStatus(id: "claim1", to: "submitted")
        try b.payClaim(id: "claim1", accountId: "bank", day: "2026-12-11", amountMinor: 80_000, advanceIds: ["adv1"], paymentId: "cp1")
        try b.saveHolding(id: "h1", ledgerId: "L", symbol: "0050", name: "元大台灣50", priceMajor: 200, priceDay: "2026-12-14", settlementAccountId: "bank")
        try b.addTrade(holdingId: "h1", TradeInput(isBuy: true, quantity: 100, priceMajor: 180, dayKey: "2026-12-01", accountId: "bank"), today: today, id: "buy1")
        try b.addTrade(holdingId: "h1", TradeInput(isBuy: false, quantity: 30, priceMajor: 195, sourceBuyId: "buy1", dayKey: "2026-12-09", accountId: "bank"), today: today, id: "sell1")
        try b.saveSubscription(Subscription(id: "sub1", ledgerId: "L", name: "音樂", amountMinor: 14900, accountId: "card", categoryId: "fun", rule: Recurrence(startDay: "2026-10-31")))
        try b.saveJar(SavingsJar(id: "jar", ledgerId: "L", targetMinor: 1_000_000, autoSourceAccountId: "bank", autoAmountMinor: 50_000, autoRule: Recurrence(startDay: "2026-11-01", unit: "week")), name: "旅費筒")
        try b.saveBudgetItem(BudgetItem(id: "bi1", ledgerId: "L", periodKey: "2026-12", categoryId: "food", amountMinor: 600_000))
        try b.saveBudgetItem(BudgetItem(id: "bi2", ledgerId: "L", periodKey: "2026-12", categoryId: "move", amountMinor: 10_000, isDaily: true, ruleUnit: .weekday, ruleValues: [1, 2, 3, 4, 5]))
        try b.saveBudgetPool(BudgetPool(id: "pool1", ledgerId: "L", periodKey: "2026-12", name: "玩樂", amountMinor: 200_000, categoryIds: ["fun"]))
        b.runDue(today: today)
        return b
    }

    let tables: [[[String]]] = [
        [["華南銀行"], ["交易日期", "交易時間", "摘要", "支出金額", "存入金額", "餘額", "備註"],
         ["115/12/01", "08:11:02", "跨行提款", "1,000", "", "9,000", ""],
         ["115/12/02", "2026/12/01 19:00", "簽帳扣", "330", "", "8,670", ""],
         ["2026/12/03", "", "薪資轉帳", "", "42,000.00", "50,670", ""],
         ["2026/12/03", "", "悠遊卡加值", "500", "", "50,170", ""],
         ["小計", "", "", "1,830", "42,000", "", ""]],
        [["No.", "消費日", "入帳日", "消費明細", "新臺幣金額"],
         ["1", "12/01", "12/03", "全聯", "330"], ["2", "115/12/05", "115/12/07", "星巴克", "150"], ["", "", "", "上期", "999"], ["3", "12/06", "", "退款", "-50"]],
    ]
    let transit: [[[String]]] = [[["交易時間", "交易類別", "交易金額", "交易場所", "餘額"],
        ["2026/12/02 08:00", "扣款", "25", "捷運", "300"], ["2026/12/02 18:00", "扣款", "25", "捷運", "275"],
        ["2026/12/03 09:00", "自動加值", "500", "超商", "775"], ["2026/12/04 09:00", "扣款取消", "25", "公車", "800"]]]
    let invoiceJSON = """
    {"payload":{"list":[{"invNum":"AB12345678","invDate":{"year":115,"month":12,"date":2},"amount":"85","sellerName":"早餐店"},
     {"invoiceNumber":"CD12345678","invoiceDate":1765600000000,"totalAmount":1490,"merchantName":"高鐵"},
     {"invoiceNumber":"EF12345678","invoiceDate":"20261203","totalAmount":"60","invoiceStatus":"作廢"}]}}
    """
    let texts = ["昨天午餐 便當 120", "12/3 高鐵 1490元 報帳", "華南轉現金 2000", "薪水 4.2萬", "咖啡2杯 110 不計入預算", "只有文字"]

    func json<T: Encodable>(_ v: T) throws -> Any {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(v), options: .fragmentsAllowed)
    }
    func name(_ b: LedgerBook, _ id: String) -> String { b.accounts.first { $0.id == id }?.name ?? "" }
    func amounts(_ b: LedgerBook) -> [[Any]] {
        b.transactions.map { [$0.dayKey, $0.amountMinor, $0.kind.rawValue, name(b, $0.accountId), $0.note] as [Any] }
            .sorted { "\($0)" < "\($1)" }
    }

    func testGenerate() throws {
        let b = try build()
        var out: [String: Any] = [:]
        let range = DayRange(period: PayCycle.calendarMonth(year: 2026, month: 12))!
        out["balances"] = Dictionary(uniqueKeysWithValues: b.accounts.map { ($0.id, b.balance(accountId: $0.id)!) })
        let s = b.summary(ledgerId: "L", in: range)
        out["summary"] = [s.incomeMinor, s.expenseMinor]
        let a = b.assetSummary(ledgerId: "L")
        out["assets"] = [a.totalMinor, a.disposableMinor, a.liabilityMinor]
        let h = b.homeTotals(b.transactions(ledgerId: "L", in: range))
        out["homeTotals"] = [h.incomeMinor, h.expenseMinor]
        for (key, kind) in [("expenseShares", CategoryKind.expense), ("incomeShares", .income)] {
            let r = b.breakdown(ledgerId: "L", kind: kind, range: range)
            out[key] = [r.total] + r.shares.map { [$0.categoryId, $0.amountMinor, $0.count] as [Any] }.sorted { "\($0)" < "\($1)" } as [Any]
        }
        let o = b.budgetOverview(ledgerId: "L", periodKey: "2026-12", range: range)
        out["budget"] = [o.budgetMinor, o.spentMinor]
        out["reserved"] = [b.reservedMinor(ledgerId: "L", periodKey: "2026-12", range: range, day: today, includeDay: true),
                           b.reservedMinor(ledgerId: "L", periodKey: "2026-12", range: range, day: today, includeDay: false)]
        let lt = b.loanTotals(ledgerId: "L")
        out["loanTotals"] = [lt.receivable, lt.payable]
        out["claims"] = (b.claims ?? []).map { [b.claimTotal($0), b.claimPaid($0), b.claimRemaining($0)] }
        out["history"] = b.history(accountId: "bank").map { [$0.transaction.id, $0.changeMinor, $0.balanceAfterMinor] as [Any] }
        out["csv"] = b.exportCSV(ledgerId: "L")
        out["syncKeys"] = b.syncItems(ledgerId: "L").keys.sorted()
        out["search"] = b.search(ledgerId: "L", keyword: "餐").map(\.id).sorted()
        out["text"] = texts.map { t in
            b.parseEntries(t, ledgerId: "L", today: today).map { [$0.kind.rawValue, $0.amountMinor, $0.dayKey, $0.accountId, $0.peerAccountId ?? "", $0.categoryId, $0.note, $0.includeInBudget, $0.includeInAnalysis, $0.isReimbursable] as [Any] }
        }
        let bankRows = BankRow.huaNan(tables: tables, today: today)
        out["bankRows"] = try json(bankRows)
        out["transitRows"] = try json(TransitCard.easycard.rows(tables: transit))
        out["invoices"] = try json(EInvoice.parse(json: invoiceJSON))
        out["layout"] = BankRow.layout(tables: tables)
        var imported = b
        out["newRows"] = imported.newBankRows(bankRows, accountId: "bank").map(\.id)
        _ = try imported.importBankRows(bankRows, ledgerId: "L", accountId: "bank", batch: "2026-12-15 00:00:00")
        _ = try imported.importBankRows(TransitCard.easycard.rows(tables: transit), ledgerId: "L", accountId: "easy", batch: "2026-12-15 00:00:01")
        _ = try imported.importInvoices(EInvoice.parse(json: invoiceJSON), ledgerId: "L", accountId: "cash", categoryId: "food", batch: "2026-12-15 00:00:02")
        out["importedEntries"] = amounts(imported).map { $0 }
        out["importedCategories"] = imported.transactions.filter { $0.id.hasPrefix("bank-") || $0.id.hasPrefix("einvoice-") }.map { "\($0.id)=\($0.categoryId)" }.sorted()
        var pending = PendingImports()
        pending.add(bankRows, accountId: "bank", book: b)
        out["audit"] = try b.auditExport(ledgerId: "L", range: range, pending: pending, today: today, id: "ABCD1234").text
        var smb = LedgerBook()
        let report = try smb.importSMBBackup(Data(smbBackup.utf8), timeZone: TimeZone(identifier: "Asia/Taipei")!)
        out["smbReport"] = report.summary
        out["smbEntries"] = amounts(smb)
        out["smbBalances"] = Dictionary(uniqueKeysWithValues: smb.accounts.map { ($0.name, smb.balance(accountId: $0.id)!) })
        let sl = smb.loanTotals(ledgerId: smb.ledgers[0].id)
        out["smbLoans"] = [sl.receivable, sl.payable]
        let counts: [Int] = [smb.categories.count, smb.budgetItems?.count ?? 0, smb.budgetPools?.count ?? 0, smb.subscriptions?.count ?? 0]
        let more: [Int] = [smb.jars?.count ?? 0, smb.claims?.count ?? 0, smb.holdings?.count ?? 0, smb.autoRules?.count ?? 0]
        out["smbCounts"] = counts + more

        let dir = ProcessInfo.processInfo.environment["OUT"]!
        let encoder = JSONEncoder()
        try encoder.encode(b).write(to: URL(fileURLWithPath: dir + "/swift-book.json"))
        try encoder.encode(imported).write(to: URL(fileURLWithPath: dir + "/swift-imported.json"))
        out["inputs"] = ["tables": tables, "transit": transit, "invoiceJSON": invoiceJSON, "texts": texts, "smb": smbBackup] as [String: Any]
        try JSONSerialization.data(withJSONObject: out, options: [.sortedKeys, .prettyPrinted]).write(to: URL(fileURLWithPath: dir + "/swift-expected.json"))
    }
}
