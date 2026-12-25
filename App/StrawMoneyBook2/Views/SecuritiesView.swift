import SwiftUI
import StrawCore

/// 有價證券，依 SMB `SecuritiesListPage.vue`：投資摘要、持倉。價格手動輸入。
struct SecuritiesView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false

    private var costMode: Bool { store.book.securitiesCostMode ?? false }

    var body: some View {
        let positions = store.holdings.map { ($0, $0.position(includeScheduled: true, costMode: costMode)) }
        let invested = positions.reduce(0) { $0 + $1.1.investedMinor }
        let market = positions.reduce(0) { $0 + $1.1.displayValueMinor }
        let included = store.book.includedSecuritiesMinor(ledgerId: store.activeLedgerId)

        NavigationView {
            List {
                Section("投資摘要") {
                    Picker("未實現顯示", selection: Binding(
                        get: { costMode },
                        set: { on in store.run { $0.setSecuritiesCostMode(on) } }
                    )) {
                        Text("市值估價").tag(false)
                        Text("只認成本").tag(true)
                    }
                    .pickerStyle(.segmented)
                    line("總投入", invested)
                    line("市值", market)
                    if !costMode { line("市值與投入差額", market - invested, signed: true) }
                    line("計入總資產", included)
                }
                Section {
                    if positions.isEmpty { Text("尚未新增有價證券").foregroundColor(.secondary) }
                    ForEach(positions, id: \.0.id) { holding, position in
                        NavigationLink(destination: HoldingDetailView(holdingId: holding.id)) {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text("\(holding.symbol) \(holding.name)")
                                    Text("\(position.quantity.formatted()) 股 · 投入 \(MoneyFormat.text(position.investedMinor))")
                                        .font(.caption).foregroundColor(.secondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing) {
                                    Text(MoneyFormat.text(position.displayValueMinor))
                                    if !costMode {
                                        Text(MoneyFormat.text(position.deltaMinor, signed: true))
                                            .font(.caption).foregroundColor(position.deltaMinor < 0 ? .red : .green)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("有價證券")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("關閉") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("新增標的")
                }
            }
            .sheet(isPresented: $adding) { HoldingForm(holding: nil) }
        }
        .navigationViewStyle(.stack)
    }

    private func line(_ title: String, _ minor: MinorAmount, signed: Bool = false) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(MoneyFormat.text(minor, signed: signed)).monospacedDigit()
        }
    }
}

/// 證券明細（SMB `SecurityDetailPage.vue`）。
struct HoldingDetailView: View {
    let holdingId: String

    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var trading: Bool?
    @State private var rescheduling: SecurityTrade?
    @State private var confirming = false

    var body: some View {
        if let holding = store.holdings.first(where: { $0.id == holdingId }) {
            let position = holding.position(includeScheduled: true, costMode: store.book.securitiesCostMode ?? false)
            List {
                Section {
                    info("持有股數", "\(position.quantity.formatted()) 股")
                    info("總投入", MoneyFormat.text(position.investedMinor))
                    info("市值", MoneyFormat.text(position.displayValueMinor))
                    info("市值與投入差額", MoneyFormat.text(position.deltaMinor, signed: true))
                    info("手動市價", holding.priceMajor.map { "\($0.formatted())（\(holding.priceDay ?? "")）" } ?? "未設定，以均價估")
                    info("交割帳戶", holding.settlementAccountId.map { store.name(ofAccount: $0) } ?? "未設定")
                    info("列入資產", holding.countsInAssets ? "是" : "否")
                    Button("編輯標的／更新市價") { editing = true }
                }
                Section {
                    Button("買入") { trading = true }
                    Button("賣出／回收") { trading = false }
                }
                Section("買賣／交割紀錄") {
                    if holding.trades.isEmpty { Text("尚無買賣紀錄").foregroundColor(.secondary) }
                    ForEach(holding.trades.sorted { $0.dayKey > $1.dayKey }) { trade in row(holding, trade) }
                }
                Section {
                    Button("刪除標的", role: .destructive) { confirming = true }
                }
            }
            .navigationTitle("\(holding.symbol) \(holding.name)")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $editing) { HoldingForm(holding: holding) }
            .sheet(isPresented: Binding(get: { trading != nil }, set: { if !$0 { trading = nil } })) {
                TradeForm(holding: holding, isBuy: trading ?? true)
            }
            .sheet(item: $rescheduling) { RescheduleForm(holdingId: holdingId, trade: $0) }
            .confirmationDialog("確定刪除此標的與其流水？已入帳交割會一併回滾。", isPresented: $confirming,
                                titleVisibility: .visible) {
                Button("刪除", role: .destructive) {
                    if store.run({ $0.deleteHolding(id: holdingId) }) { dismiss() }
                }
            }
        } else {
            Text("找不到證券標的").foregroundColor(.secondary)
        }
    }

    private func row(_ holding: Holding, _ trade: SecurityTrade) -> some View {
        let status = [TradeStatus.scheduled: "排程中", .confirmed: "已入帳", .cancelled: "已取消"][trade.status] ?? ""
        let amount = trade.isBuy ? trade.buyPrincipalMinor : (trade.proceedsMinor ?? 0)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("\(trade.isBuy ? "買入" : "賣出") \(trade.fundsOnly ? "（只記資金）" : "\(trade.quantity.formatted()) 股 @ \(trade.priceMajor.formatted())")")
                Spacer()
                Text(MoneyFormat.text(amount))
            }
            Text("\(trade.dayKey) · 交割 \(trade.settleDay ?? trade.dayKey) · \(status)")
                .font(.caption).foregroundColor(.secondary)
            HStack {
                if trade.status == .scheduled {
                    Button("提前確認") {
                        let day = store.today.description
                        store.run { try $0.confirmTrade(holdingId: holding.id, tradeId: trade.id, day: day) }
                    }
                    Button("改期") { rescheduling = trade }
                }
                Spacer()
                if trade.status != .cancelled {
                    Button("取消交割") { store.run { try $0.cancelTrade(holdingId: holding.id, tradeId: trade.id) } }
                }
                Button("刪除", role: .destructive) {
                    store.run { try $0.deleteTrade(holdingId: holding.id, tradeId: trade.id) }
                }
            }
            .font(.caption)
            .buttonStyle(.borderless)
        }
    }

    private func info(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundColor(.secondary)
            Spacer()
            Text(value)
        }
    }
}

struct HoldingForm: View {
    let holding: Holding?

    @EnvironmentObject private var store: BookStore
    @State private var symbol = ""
    @State private var name = ""
    @State private var assetClass = "stock"
    @State private var price = ""
    @State private var accountId = ""
    @State private var include = true
    @State private var loaded = false

    var body: some View {
        SheetForm(title: holding == nil ? "新增標的" : "編輯標的", save: save) {
            TextField("代碼", text: $symbol)
            TextField("名稱", text: $name)
            Picker("類型", selection: $assetClass) {
                Text("股票").tag("stock")
                Text("ETF").tag("etf")
            }
            .pickerStyle(.segmented)
            TextField("手動市價（選填）", text: $price).keyboardType(.decimalPad)
            AccountPicker(title: "交割帳戶", selection: $accountId)
            Toggle("列入資產", isOn: $include)
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            guard let holding else { return }
            symbol = holding.symbol
            name = holding.name
            assetClass = holding.assetClass ?? "stock"
            price = holding.priceMajor.map { "\($0)" } ?? ""
            accountId = holding.settlementAccountId ?? ""
            include = holding.countsInAssets
        }
    }

    private func save() -> String? {
        var value: Double?
        if !price.isEmpty {
            guard let parsed = Double(price) else { return "價格格式錯誤" }
            value = parsed
        }
        let ledgerId = store.activeLedgerId, day = store.today.description
        let id = holding?.id ?? UUID().uuidString
        return store.formResult(store.run {
            try $0.saveHolding(id: id, ledgerId: ledgerId, symbol: symbol, name: name, assetClass: assetClass,
                               priceMajor: value, priceDay: day, includeInAssets: include,
                               settlementAccountId: accountId.isEmpty ? nil : accountId)
        })
    }
}

struct TradeForm: View {
    let holding: Holding
    let isBuy: Bool

    @EnvironmentObject private var store: BookStore
    @State private var funds = false
    @State private var quantity = ""
    @State private var price = ""
    @State private var fee = ""
    @State private var principal = ""
    @State private var gross = ""
    @State private var lotId = ""
    @State private var intoCost: Bool?
    @State private var accountId = ""
    @State private var date = Date()
    @State private var settle = Date()

    private var settlementDefault: Date {
        let day = CivilDate(dayKey: DayKeys.key(for: date)) ?? store.today
        return DayKeys.date(dayKey: LedgerBook.settlementDay(after: day).description, time: nil) ?? date
    }

    var body: some View {
        SheetForm(title: isBuy ? "買入" : "賣出／回收", save: save) {
            Picker("紀錄模式", selection: $funds) {
                Text("完整持倉").tag(false)
                Text("只記資金").tag(true)
            }
            .pickerStyle(.segmented)
            .onChange(of: funds) { _ in lotId = "" }
            if funds {
                if isBuy {
                    TextField("本金", text: $principal).keyboardType(.decimalPad)
                } else {
                    TextField("回收金額", text: $gross).keyboardType(.decimalPad)
                    TextField(lotId.isEmpty ? "對應本金" : "對應本金（空白＝該筆剩餘全部）", text: $principal)
                        .keyboardType(.decimalPad)
                }
            } else {
                TextField("股數", text: $quantity).keyboardType(.decimalPad)
                TextField("單價", text: $price).keyboardType(.decimalPad)
            }
            TextField("手續費", text: $fee).keyboardType(.decimalPad)
            Picker("手續費方式", selection: Binding(get: { intoCost ?? isBuy }, set: { intoCost = $0 })) {
                Text("併入成本").tag(true)
                Text("從回收扣").tag(false)
            }
            if !isBuy {
                Picker("對應買入（可選）", selection: $lotId) {
                    Text("不對應（依平均成本）").tag("")
                    ForEach(holding.openLots(funds: funds), id: \.buy.id) { lot in
                        Text("\(lot.buy.dayKey) · \(funds ? "" : "剩 \(lot.quantity.formatted()) 股 · ")成本 \(MoneyFormat.text(lot.principalMinor))")
                            .tag(lot.buy.id)
                    }
                }
            }
            DatePicker("成交日", selection: $date, displayedComponents: .date)
                .onChange(of: date) { _ in settle = settlementDefault }
            DatePicker("交割日", selection: $settle, displayedComponents: .date)
            AccountPicker(title: "交割帳戶", selection: $accountId)
            Text("交割日到了才扣款或入帳（預設成交後兩個交易日）。").font(.footnote).foregroundColor(.secondary)
        }
        .onAppear {
            if accountId.isEmpty {
                accountId = holding.settlementAccountId ?? ""
                settle = settlementDefault
            }
        }
    }

    private func save() -> String? {
        func optionalMinor(_ text: String) -> MinorAmount?? { text.isEmpty ? .some(nil) : positiveMinor(text).map { $0 } }
        guard let feeMinor = optionalMinor(fee), let principalMinor = optionalMinor(principal),
              let grossMinor = optionalMinor(gross) else { return "金額格式錯誤" }
        guard !accountId.isEmpty else { return "請選擇交割帳戶" }
        var input = TradeInput(isBuy: isBuy, fundsOnly: funds, feeMinor: feeMinor ?? 0, principalMinor: principalMinor,
                               grossMinor: grossMinor, sourceBuyId: lotId.isEmpty ? nil : lotId,
                               dayKey: DayKeys.key(for: date), settleDay: DayKeys.key(for: settle), accountId: accountId)
        input.feeIntoCost = intoCost
        if !funds {
            guard let q = Double(quantity), let p = Double(price) else { return "股數或單價格式錯誤" }
            input.quantity = q
            input.priceMajor = p
        }
        let today = store.today
        return store.formResult(store.run { try $0.addTrade(holdingId: holding.id, input, today: today) })
    }
}

struct RescheduleForm: View {
    let holdingId: String
    let trade: SecurityTrade

    @EnvironmentObject private var store: BookStore
    @State private var date = Date()

    var body: some View {
        SheetForm(title: "改期", save: {
            store.formResult(store.run {
                try $0.rescheduleTrade(holdingId: holdingId, tradeId: trade.id, settleDay: DayKeys.key(for: date))
            })
        }) {
            DatePicker("交割日", selection: $date, displayedComponents: .date)
        }
        .onAppear { date = trade.settleDay.flatMap { DayKeys.date(dayKey: $0, time: nil) } ?? Date() }
    }
}
