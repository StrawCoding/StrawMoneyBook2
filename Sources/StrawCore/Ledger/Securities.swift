import Foundation

// SMB `securities-settlement.js`, `securities-position.js`, `securities-sell-lot.js`, `security.service.js`.

public enum TradeStatus: String { case scheduled, confirmed, cancelled }

public struct SecurityTrade: Codable, Equatable, Identifiable {
    public let id: String
    public var dayKey: String
    public var isBuy: Bool
    /// 0 for "只記資金" rows.
    public var quantity: Double
    public var priceMajor: Double
    public var feeMinor: MinorAmount
    public var accountId: String
    /// Optional so trades written by older builds still load (those are already booked).
    public var isFunds: Bool? = nil
    /// Buy: cash paid. Sell: cost being returned.
    public var principalMinor: MinorAmount? = nil
    /// Sell: cash received, after fees.
    public var proceedsMinor: MinorAmount? = nil
    public var settleDay: String? = nil
    public var statusRaw: String? = nil
    public var sourceBuyId: String? = nil

    public var status: TradeStatus { statusRaw.flatMap(TradeStatus.init) ?? .confirmed }
    public var fundsOnly: Bool { isFunds ?? false }
    public var buyPrincipalMinor: MinorAmount {
        principalMinor ?? (try? Minor.normalize(quantity * priceMajor * 100 + Double(feeMinor))) ?? 0
    }
}

public struct SecurityPosition: Equatable {
    public let quantity: Double
    public let investedMinor: MinorAmount
    public let priceMinor: MinorAmount
    public let marketValueMinor: MinorAmount
    public let displayValueMinor: MinorAmount
    /// Market value minus cost; 0 in cost mode.
    public let deltaMinor: MinorAmount
}

public struct Holding: Codable, Equatable, Identifiable {
    public let id: String
    public let ledgerId: String
    public var symbol: String
    public var name: String
    /// Entered by hand: SMB2 does not fetch quotes.
    public var priceMajor: Double?
    public var priceDay: String?
    public var trades: [SecurityTrade]
    public var assetClass: String? = nil
    public var includeInAssets: Bool? = nil
    public var settlementAccountId: String? = nil

    public var countsInAssets: Bool { includeInAssets ?? true }

    /// `includeScheduled` shows trades waiting for settlement; totals use settled trades only.
    public func position(includeScheduled: Bool, costMode: Bool = false) -> SecurityPosition {
        var quantity = 0.0, invested = 0.0
        let rows = trades.enumerated()
            .filter { $0.element.status == .confirmed || (includeScheduled && $0.element.status == .scheduled) }
            .sorted { ($0.element.dayKey, $0.offset) < ($1.element.dayKey, $1.offset) }
        for (_, trade) in rows {
            if trade.isBuy {
                if !trade.fundsOnly { quantity += trade.quantity }
                invested += Double(trade.buyPrincipalMinor)
            } else {
                if let principal = trade.principalMinor {
                    invested -= Double(principal)
                } else if quantity > 0 {
                    invested -= invested * min(1, trade.quantity / quantity)
                }
                if !trade.fundsOnly { quantity -= trade.quantity }
            }
        }
        quantity = max(0, quantity)
        let cost = (try? Minor.normalize(max(0, invested))) ?? 0
        let average = quantity > 0 ? Double(cost) / quantity : 0
        let manual = (priceMajor ?? 0) * 100
        let price = (try? Minor.normalize(manual > 0 ? manual : average)) ?? 0
        let market = quantity > 0 ? (try? Minor.normalize(quantity * (manual > 0 ? manual : average))) ?? 0 : 0
        let display = costMode || quantity <= 0 || market <= 0 ? cost : market
        return SecurityPosition(quantity: quantity, investedMinor: cost, priceMinor: price, marketValueMinor: market,
                                displayValueMinor: display, deltaMinor: costMode ? 0 : market - cost)
    }

    /// Buys that still have something left to sell, newest first.
    public func openLots(funds: Bool) -> [(buy: SecurityTrade, quantity: Double, principalMinor: MinorAmount)] {
        let live = trades.filter { $0.status != .cancelled }
        return live.filter { $0.isBuy && $0.fundsOnly == funds }.compactMap { buy in
            let sells = live.filter { !$0.isBuy && $0.sourceBuyId == buy.id }
            let quantity = buy.quantity - sells.reduce(0) { $0 + $1.quantity }
            let principal = buy.buyPrincipalMinor - sells.reduce(0) { $0 + ($1.principalMinor ?? 0) }
            guard funds ? principal > 0 : quantity > 1e-9 else { return nil }
            return (buy, max(0, quantity), max(0, principal))
        }.sorted { $0.buy.dayKey > $1.buy.dayKey }
    }
}

public struct TradeInput {
    public var isBuy = true
    public var fundsOnly = false
    public var quantity = 0.0
    public var priceMajor = 0.0
    public var feeMinor: MinorAmount = 0
    /// SMB `fee_mode`: nil means into cost, its default for buys and sells.
    public var feeIntoCost: Bool?
    /// Funds mode: the amount bought, or the cost being recovered.
    public var principalMinor: MinorAmount?
    /// Funds mode sell: money recovered before fees.
    public var grossMinor: MinorAmount?
    public var sourceBuyId: String?
    public var dayKey: String
    public var settleDay: String?
    public var accountId: String

    public init(isBuy: Bool = true, fundsOnly: Bool = false, quantity: Double = 0, priceMajor: Double = 0,
                feeMinor: MinorAmount = 0, principalMinor: MinorAmount? = nil, grossMinor: MinorAmount? = nil,
                sourceBuyId: String? = nil, dayKey: String, settleDay: String? = nil, accountId: String) {
        self.isBuy = isBuy
        self.fundsOnly = fundsOnly
        self.quantity = quantity
        self.priceMajor = priceMajor
        self.feeMinor = feeMinor
        self.principalMinor = principalMinor
        self.grossMinor = grossMinor
        self.sourceBuyId = sourceBuyId
        self.dayKey = dayKey
        self.settleDay = settleDay
        self.accountId = accountId
    }
}

extension LedgerBook {
    /// Two trading days after the trade (weekends skipped, holidays not).
    public static func settlementDay(after day: CivilDate, tradingDays: Int = 2) -> CivilDate {
        var date = day
        var left = tradingDays
        while left > 0 {
            date = date.adding(days: 1)
            // 1970-01-05 was a Monday.
            let weekday = ((date.dayNumber - CivilDate(year: 1970, month: 1, day: 5).dayNumber) % 7 + 7) % 7
            if weekday < 5 { left -= 1 }
        }
        return date
    }

    private func holdingIndex(_ id: String) throws -> Int {
        guard let i = (holdings ?? []).firstIndex(where: { $0.id == id }) else { throw LedgerBookError.notFound("證券標的") }
        return i
    }

    /// Creates or edits a holding's profile; trades are kept.
    public mutating func saveHolding(id: String = UUID().uuidString, ledgerId: String, symbol: String, name: String,
                                     assetClass: String = "stock", priceMajor: Double? = nil, priceDay: String? = nil,
                                     includeInAssets: Bool = true, settlementAccountId: String? = nil) throws {
        guard ledgers.contains(where: { $0.id == ledgerId }) else { throw LedgerBookError.notFound("帳本") }
        if let priceMajor {
            guard priceMajor.isFinite, priceMajor >= 0, priceMajor < 1e11 else { throw StrawCoreError("價格格式錯誤") }
        }
        var list = holdings ?? []
        let old = list.first { $0.id == id }
        var holding = Holding(id: id, ledgerId: ledgerId, symbol: try Self.cleanName(symbol).uppercased(),
                              name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                              priceMajor: priceMajor, priceDay: priceMajor == old?.priceMajor ? old?.priceDay : priceDay,
                              trades: old?.trades ?? [])
        holding.assetClass = assetClass
        holding.includeInAssets = includeInAssets
        holding.settlementAccountId = settlementAccountId
        if let i = list.firstIndex(where: { $0.id == id }) { list[i] = holding } else { list.append(holding) }
        holdings = list
    }

    public mutating func addTrade(holdingId: String, _ input: TradeInput, today: CivilDate,
                                  id: String = UUID().uuidString) throws {
        let i = try holdingIndex(holdingId)
        let holding = holdings![i]
        guard let day = CivilDate(dayKey: input.dayKey) else { throw LedgerBookError.invalidDay(input.dayKey) }
        let settle = input.settleDay ?? Self.settlementDay(after: day).description
        guard CivilDate(dayKey: settle) != nil else { throw LedgerBookError.invalidDay(settle) }
        guard let account = accounts.first(where: { $0.id == input.accountId && $0.ledgerId == holding.ledgerId }),
              account.currencyCode == Self.baseCurrency else { throw StrawCoreError("請選擇新台幣交割帳戶") }
        guard input.feeMinor >= 0, input.feeMinor <= Self.maxAmountMinor else { throw LedgerBookError.amountTooLarge }

        var gross: MinorAmount = 0
        if input.fundsOnly {
            gross = input.isBuy ? input.principalMinor ?? 0 : input.grossMinor ?? 0
        } else {
            guard input.quantity.isFinite, input.quantity > 0, input.priceMajor.isFinite, input.priceMajor > 0 else {
                throw StrawCoreError("股數與單價必須大於 0")
            }
            gross = try Minor.normalize(input.quantity * input.priceMajor * 100)
        }
        try checkAmount(gross)

        var trade = SecurityTrade(id: id, dayKey: input.dayKey, isBuy: input.isBuy,
                                  quantity: input.fundsOnly ? 0 : input.quantity,
                                  priceMajor: input.fundsOnly ? 0 : input.priceMajor,
                                  feeMinor: input.feeMinor, accountId: input.accountId)
        trade.isFunds = input.fundsOnly
        trade.settleDay = settle
        trade.statusRaw = TradeStatus.scheduled.rawValue

        if input.isBuy {
            trade.principalMinor = input.fundsOnly ? gross
                : saturatingAdd(gross, input.feeIntoCost ?? true ? input.feeMinor : 0)
        } else {
            trade.proceedsMinor = max(0, gross - (input.feeIntoCost ?? true ? 0 : input.feeMinor))
            let held = holding.position(includeScheduled: true)
            if !input.fundsOnly && input.quantity > held.quantity + 1e-9 {
                throw StrawCoreError("賣出股數不可超過目前持倉")
            }
            if let buyId = input.sourceBuyId {
                guard let lot = holding.openLots(funds: input.fundsOnly).first(where: { $0.buy.id == buyId }) else {
                    throw StrawCoreError("找不到可平倉的買入交易")
                }
                trade.sourceBuyId = buyId
                if input.fundsOnly {
                    let cost = input.principalMinor ?? lot.principalMinor
                    guard cost > 0, cost <= lot.principalMinor else { throw StrawCoreError("對應成本不可超過該筆買入剩餘") }
                    trade.principalMinor = cost
                } else {
                    guard input.quantity <= lot.quantity + 1e-9 else { throw StrawCoreError("賣出股數不可超過該筆買入剩餘") }
                    // The last partial sell takes whatever cost is left.
                    trade.principalMinor = input.quantity >= lot.quantity - 1e-9 ? lot.principalMinor
                        : try Minor.normalize(Double(lot.principalMinor) * input.quantity / lot.quantity)
                }
            } else if input.fundsOnly {
                guard let cost = input.principalMinor, cost > 0, cost <= held.investedMinor else {
                    throw StrawCoreError("請填寫本金，且不可超過目前投入")
                }
                trade.principalMinor = cost
            } else {
                // SMB `security.repo.js`: a position sell always names the buy it closes.
                throw StrawCoreError("請選擇要平倉的買入交易")
            }
        }
        holdings![i].trades.append(trade)
        if let due = CivilDate(dayKey: settle), due <= today {
            try confirmTrade(holdingId: holdingId, tradeId: id, day: settle)
        }
    }

    /// Replaces a trade and its cash entries; nothing changes if the new values are refused.
    public mutating func updateTrade(holdingId: String, tradeId: String, _ input: TradeInput, today: CivilDate) throws {
        var copy = self
        let i = try copy.holdingIndex(holdingId)
        try copy.requireNoLinkedSells(copy.holdings![i], tradeId)
        guard let j = copy.holdings![i].trades.firstIndex(where: { $0.id == tradeId && $0.status != .cancelled }) else {
            throw LedgerBookError.notFound("證券流水")
        }
        copy.removeCash(tradeId: tradeId)
        copy.holdings![i].trades.remove(at: j)
        try copy.addTrade(holdingId: holdingId, input, today: today, id: tradeId)
        // Keep its place among the other trades.
        let added = copy.holdings![i].trades.removeLast()
        copy.holdings![i].trades.insert(added, at: j)
        self = copy
    }

    /// Books the cash: cost as a non-income movement, profit or loss as 投資損益.
    public mutating func confirmTrade(holdingId: String, tradeId: String, day: String) throws {
        let i = try holdingIndex(holdingId)
        guard let j = holdings![i].trades.firstIndex(where: { $0.id == tradeId }) else {
            throw LedgerBookError.notFound("證券流水")
        }
        let holding = holdings![i]
        let trade = holding.trades[j]
        guard trade.status == .scheduled else { throw StrawCoreError("只有排程中的交割可以入帳") }
        let principal = trade.principalMinor ?? 0
        try upsertAdjust(id: "trade-\(tradeId)", ledgerId: holding.ledgerId, accountId: trade.accountId,
                         signedMinor: trade.isBuy ? -principal : principal, dayKey: day,
                         note: "證券交割 \(holding.symbol) \(trade.isBuy ? "買入" : "賣出") 本金")
        let pnl = trade.isBuy ? 0 : (trade.proceedsMinor ?? 0) - principal
        if pnl != 0 {
            let kind: CategoryKind = pnl > 0 ? .income : .expense
            let category = ensureCategory(ledgerId: holding.ledgerId, name: "投資損益", kind: kind,
                                          icon: "fa-chart-line")
            append(Transaction(id: "pnl-\(tradeId)", ledgerId: holding.ledgerId, accountId: trade.accountId,
                               categoryId: category, kind: pnl > 0 ? .income : .expense, amountMinor: pnl, dayKey: day,
                               note: "證券交割 \(holding.symbol) 損益", includeInBudget: false, includeInAnalysis: true))
        }
        holdings![i].trades[j].statusRaw = TradeStatus.confirmed.rawValue
        holdings![i].trades[j].settleDay = day
    }

    private func requireNoLinkedSells(_ holding: Holding, _ tradeId: String) throws {
        if holding.trades.contains(where: { $0.sourceBuyId == tradeId && $0.status != .cancelled }) {
            throw StrawCoreError("已有對應賣出，請先處理賣出")
        }
    }

    private mutating func removeCash(tradeId: String) {
        removeTransaction(id: "trade-\(tradeId)")
        removeTransaction(id: "pnl-\(tradeId)")
    }

    public mutating func cancelTrade(holdingId: String, tradeId: String) throws {
        let i = try holdingIndex(holdingId)
        try requireNoLinkedSells(holdings![i], tradeId)
        guard let j = holdings![i].trades.firstIndex(where: { $0.id == tradeId }) else {
            throw LedgerBookError.notFound("證券流水")
        }
        removeCash(tradeId: tradeId)
        holdings![i].trades[j].statusRaw = TradeStatus.cancelled.rawValue
    }

    public mutating func rescheduleTrade(holdingId: String, tradeId: String, settleDay: String) throws {
        let i = try holdingIndex(holdingId)
        guard CivilDate(dayKey: settleDay) != nil else { throw LedgerBookError.invalidDay(settleDay) }
        guard let j = holdings![i].trades.firstIndex(where: { $0.id == tradeId && $0.status == .scheduled }) else {
            throw StrawCoreError("僅排程中的交割可改期")
        }
        holdings![i].trades[j].settleDay = settleDay
    }

    public mutating func deleteTrade(holdingId: String, tradeId: String) throws {
        let i = try holdingIndex(holdingId)
        try requireNoLinkedSells(holdings![i], tradeId)
        removeCash(tradeId: tradeId)
        holdings![i].trades.removeAll { $0.id == tradeId }
    }

    public mutating func deleteHolding(id: String) {
        for trade in (holdings ?? []).first(where: { $0.id == id })?.trades ?? [] { removeCash(tradeId: trade.id) }
        holdings = (holdings ?? []).filter { $0.id != id }
    }

    /// Books every scheduled trade whose settlement day has arrived.
    mutating func settleDueTrades(today: CivilDate) -> Int {
        var count = 0
        for holding in holdings ?? [] {
            for trade in holding.trades where trade.status == .scheduled {
                guard let day = trade.settleDay, let due = CivilDate(dayKey: day), due <= today else { continue }
                if (try? confirmTrade(holdingId: holding.id, tradeId: trade.id, day: day)) != nil { count += 1 }
            }
        }
        return count
    }

    public mutating func setSecuritiesCostMode(_ on: Bool) { securitiesCostMode = on }

    /// Settled value of holdings counted in total assets.
    public func includedSecuritiesMinor(ledgerId: String) -> MinorAmount {
        (holdings ?? []).filter { $0.ledgerId == ledgerId && $0.countsInAssets }.reduce(0) {
            saturatingAdd($0, $1.position(includeScheduled: false, costMode: securitiesCostMode ?? false).displayValueMinor)
        }
    }
}
