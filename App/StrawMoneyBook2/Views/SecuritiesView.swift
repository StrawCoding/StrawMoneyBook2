import SwiftUI
import StrawCore

/// 證券持股。價格手動輸入，不抓報價。
struct SecuritiesView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false
    @State private var trading: Holding?
    @State private var pricing: Holding?
    @State private var deleting: Holding?

    var body: some View {
        NavigationView {
            List {
                if store.holdings.isEmpty { Text("還沒有持股").foregroundColor(.secondary) }
                ForEach(store.holdings) { holding in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("\(holding.symbol) \(holding.name)")
                            Spacer()
                            Text(MoneyFormat.text(holding.marketValueMinor)).monospacedDigit()
                        }
                        Text("持有 \(holding.quantity.formatted()) · 成本 \(MoneyFormat.text(holding.costMinor)) · 損益 \(MoneyFormat.text(holding.marketValueMinor - holding.costMinor, signed: true))")
                            .font(.caption).foregroundColor(.secondary)
                        Text(holding.priceMajor.map { "價格 \($0.formatted())（\(holding.priceDay ?? "")）" } ?? "尚未設定價格")
                            .font(.caption).foregroundColor(.secondary)
                        HStack {
                            Button("買賣") { trading = holding }
                            Spacer()
                            Button("更新價格") { pricing = holding }
                            Spacer()
                            Button("刪除", role: .destructive) { deleting = holding }
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            .navigationTitle("證券")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("關閉") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("新增持股")
                }
            }
            .sheet(isPresented: $adding) { HoldingForm() }
            .sheet(item: $trading) { TradeForm(holding: $0) }
            .sheet(item: $pricing) { PriceForm(holding: $0) }
            .confirmationDialog("刪除持股？買賣產生的金流紀錄會一併刪除。",
                                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button("刪除", role: .destructive) { if let id = deleting?.id { store.deleteHolding(id: id) } }
            }
        }
        .navigationViewStyle(.stack)
    }
}

struct HoldingForm: View {
    @EnvironmentObject private var store: BookStore
    @State private var symbol = ""
    @State private var name = ""

    var body: some View {
        SheetForm(title: "新增持股", save: { store.formResult(store.addHolding(symbol: symbol, name: name)) }) {
            TextField("代號", text: $symbol)
            TextField("名稱（選填）", text: $name)
        }
    }
}

struct TradeForm: View {
    let holding: Holding

    @EnvironmentObject private var store: BookStore
    @State private var isBuy = true
    @State private var quantity = ""
    @State private var price = ""
    @State private var fee = ""
    @State private var accountId = ""
    @State private var date = Date()

    var body: some View {
        SheetForm(title: "\(holding.symbol) 買賣", save: save) {
            Picker("類型", selection: $isBuy) {
                Text("買入").tag(true)
                Text("賣出").tag(false)
            }
            .pickerStyle(.segmented)
            TextField("數量", text: $quantity).keyboardType(.decimalPad)
            TextField("每股價格", text: $price).keyboardType(.decimalPad)
            TextField("手續費與稅（選填）", text: $fee).keyboardType(.decimalPad)
            AccountPicker(title: "交割帳戶", selection: $accountId)
            DatePicker("日期", selection: $date, displayedComponents: .date)
        }
    }

    private func save() -> String? {
        guard let q = Double(quantity), let p = Double(price) else { return "數量或價格格式錯誤" }
        guard let feeMinor = fee.isEmpty ? 0 : positiveMinor(fee) else { return "手續費格式錯誤" }
        guard !accountId.isEmpty else { return "請選擇帳戶" }
        return store.formResult(store.trade(holdingId: holding.id, isBuy: isBuy, quantity: q, price: p, fee: feeMinor,
                                            day: DayKeys.key(for: date), accountId: accountId))
    }
}

struct PriceForm: View {
    let holding: Holding

    @EnvironmentObject private var store: BookStore
    @State private var price = ""

    var body: some View {
        SheetForm(title: "更新價格", save: {
            guard let value = Double(price) else { return "價格格式錯誤" }
            return store.formResult(store.setPrice(holdingId: holding.id, price: value))
        }) {
            TextField("目前價格", text: $price).keyboardType(.decimalPad)
        }
    }
}
