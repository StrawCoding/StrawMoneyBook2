part of '../ledger_book.dart';

int _safeMinor(double v) => v.isFinite && v.abs() < 9.0e18 ? jsRound(v).toInt() : 0;

class SecurityPosition {
  const SecurityPosition(
    this.quantity,
    this.investedMinor,
    this.priceMinor,
    this.marketValueMinor,
    this.displayValueMinor,
    this.deltaMinor,
  );
  final double quantity;

  /// [deltaMinor] is market value minus cost, 0 in cost mode.
  final int investedMinor, priceMinor, marketValueMinor, displayValueMinor, deltaMinor;
}

typedef OpenLot = ({SecurityTrade buy, double quantity, int principalMinor});

extension HoldingMath on Holding {
  /// [includeScheduled] shows trades waiting for settlement; totals use settled trades only.
  SecurityPosition position({required bool includeScheduled, bool costMode = false}) {
    var quantity = 0.0, invested = 0.0;
    final rows =
        [
          for (var i = 0; i < trades.length; i++)
            if (trades[i].status == TradeStatus.confirmed ||
                (includeScheduled && trades[i].status == TradeStatus.scheduled))
              (i, trades[i]),
        ]..sort((a, b) {
          final c = a.$2.dayKey.compareTo(b.$2.dayKey);
          return c != 0 ? c : a.$1.compareTo(b.$1);
        });
    for (final (_, t) in rows) {
      if (t.isBuy) {
        if (!t.fundsOnly) quantity += t.quantity;
        invested += t.buyPrincipalMinor;
      } else {
        if (t.principalMinor != null) {
          invested -= t.principalMinor!;
        } else if (quantity > 0) {
          invested -= invested * min(1, t.quantity / quantity);
        }
        if (!t.fundsOnly) quantity -= t.quantity;
      }
    }
    quantity = max(0, quantity);
    final cost = _safeMinor(max(0, invested));
    final average = quantity > 0 ? cost / quantity : 0.0;
    final manual = (priceMajor ?? 0) * 100;
    final unit = manual > 0 ? manual : average;
    final market = quantity > 0 ? _safeMinor(quantity * unit) : 0;
    final display = costMode || quantity <= 0 || market <= 0 ? cost : market;
    return SecurityPosition(quantity, cost, _safeMinor(unit), market, display, costMode ? 0 : market - cost);
  }

  /// Buys that still have something left to sell, newest first.
  List<OpenLot> openLots({required bool funds}) {
    final live = trades.where((t) => t.status != TradeStatus.cancelled).toList();
    final out = <OpenLot>[];
    for (final buy in live.where((t) => t.isBuy && t.fundsOnly == funds)) {
      final sells = live.where((t) => !t.isBuy && t.sourceBuyId == buy.id);
      final quantity = buy.quantity - sells.fold(0.0, (a, t) => a + t.quantity);
      final int principal = buy.buyPrincipalMinor - sells.fold<int>(0, (a, t) => a + (t.principalMinor ?? 0));
      if (funds ? principal > 0 : quantity > 1e-9) {
        out.add((buy: buy, quantity: max(0.0, quantity), principalMinor: principal < 0 ? 0 : principal));
      }
    }
    return out..sort((a, b) => b.buy.dayKey.compareTo(a.buy.dayKey));
  }
}

class TradeInput {
  TradeInput({
    this.isBuy = true,
    this.fundsOnly = false,
    this.quantity = 0,
    this.priceMajor = 0,
    this.feeMinor = 0,
    this.feeIntoCost,
    this.principalMinor,
    this.grossMinor,
    this.sourceBuyId,
    required this.dayKey,
    this.settleDay,
    required this.accountId,
  });
  bool isBuy, fundsOnly;
  double quantity, priceMajor;
  int feeMinor;

  /// null means into cost.
  bool? feeIntoCost;

  /// Funds mode: the amount bought, or the cost being recovered.
  int? principalMinor;

  /// Funds mode sell: money recovered before fees.
  int? grossMinor;
  String? sourceBuyId;
  String dayKey;
  String? settleDay;
  String accountId;
}

extension Securities on LedgerBook {
  /// Two trading days after the trade (weekends skipped, holidays not).
  static CivilDate settlementDay(CivilDate day, {int tradingDays = 2}) {
    var date = day, left = tradingDays;
    while (left > 0) {
      date = date.addDays(1);
      if (date.weekday <= 5) left--;
    }
    return date;
  }

  Holding _holding(String id) => holdings.where((h) => h.id == id).firstOrNull ?? (throw CoreError('找不到證券標的'));

  /// Creates or edits a holding's profile; trades are kept.
  void saveHolding({
    String? id,
    required String ledgerId,
    required String symbol,
    required String name,
    String assetClass = 'stock',
    double? priceMajor,
    String? priceDay,
    bool includeInAssets = true,
    String? settlementAccountId,
  }) {
    final holdingId = id ?? newId();
    if (ledger(ledgerId) == null) throw CoreError('找不到帳本');
    if (priceMajor != null && (!priceMajor.isFinite || priceMajor < 0 || priceMajor >= 1e11)) {
      throw CoreError('價格格式錯誤');
    }
    final i = holdings.indexWhere((h) => h.id == holdingId);
    final old = i < 0 ? null : holdings[i];
    final next = Holding(
      id: holdingId,
      ledgerId: ledgerId,
      symbol: LedgerBook.cleanName(symbol).toUpperCase(),
      name: name.trim(),
      priceMajor: priceMajor,
      priceDay: priceMajor == old?.priceMajor ? old?.priceDay : priceDay,
      trades: old?.trades,
      assetClass: assetClass,
      includeInAssets: includeInAssets,
      settlementAccountId: settlementAccountId,
    );
    if (i >= 0) {
      holdings[i] = next;
    } else {
      holdings.add(next);
    }
  }

  void addTrade(String holdingId, TradeInput input, CivilDate today, {String? id}) {
    final tradeId = id ?? newId();
    final holding = _holding(holdingId);
    final day = CivilDate.tryParse(input.dayKey);
    if (day == null) throw CoreError('日期格式錯誤：${input.dayKey}');
    final settle = input.settleDay ?? settlementDay(day).toString();
    if (CivilDate.tryParse(settle) == null) throw CoreError('日期格式錯誤：$settle');
    final a = accounts.where((a) => a.id == input.accountId && a.ledgerId == holding.ledgerId).firstOrNull;
    if (a == null || a.currencyCode != LedgerBook.baseCurrency) throw CoreError('請選擇新台幣交割帳戶');
    if (input.feeMinor < 0 || input.feeMinor > LedgerBook.maxAmountMinor) throw CoreError('金額超過上限');

    final int gross;
    if (input.fundsOnly) {
      gross = input.isBuy ? input.principalMinor ?? 0 : input.grossMinor ?? 0;
    } else {
      if (!input.quantity.isFinite || input.quantity <= 0 || !input.priceMajor.isFinite || input.priceMajor <= 0) {
        throw CoreError('股數與單價必須大於 0');
      }
      gross = Minor.normalize(input.quantity * input.priceMajor * 100);
    }
    _checkAmount(gross);

    final trade = SecurityTrade(
      id: tradeId,
      dayKey: input.dayKey,
      isBuy: input.isBuy,
      quantity: input.fundsOnly ? 0 : input.quantity,
      priceMajor: input.fundsOnly ? 0 : input.priceMajor,
      feeMinor: input.feeMinor,
      accountId: input.accountId,
      isFunds: input.fundsOnly,
      settleDay: settle,
      statusRaw: TradeStatus.scheduled.name,
    );

    if (input.isBuy) {
      trade.principalMinor = input.fundsOnly ? gross : satAdd(gross, input.feeIntoCost ?? true ? input.feeMinor : 0);
    } else {
      trade.proceedsMinor = max(0, gross - (input.feeIntoCost ?? true ? 0 : input.feeMinor));
      final held = holding.position(includeScheduled: true);
      if (!input.fundsOnly && input.quantity > held.quantity + 1e-9) throw CoreError('賣出股數不可超過目前持倉');
      final buyId = input.sourceBuyId;
      if (buyId != null) {
        final lot = holding.openLots(funds: input.fundsOnly).where((l) => l.buy.id == buyId).firstOrNull;
        if (lot == null) throw CoreError('找不到可平倉的買入交易');
        trade.sourceBuyId = buyId;
        if (input.fundsOnly) {
          final cost = input.principalMinor ?? lot.principalMinor;
          if (cost <= 0 || cost > lot.principalMinor) throw CoreError('對應成本不可超過該筆買入剩餘');
          trade.principalMinor = cost;
        } else {
          if (input.quantity > lot.quantity + 1e-9) throw CoreError('賣出股數不可超過該筆買入剩餘');
          // The last partial sell takes whatever cost is left.
          trade.principalMinor = input.quantity >= lot.quantity - 1e-9
              ? lot.principalMinor
              : Minor.normalize(lot.principalMinor * input.quantity / lot.quantity);
        }
      } else if (input.fundsOnly) {
        final cost = input.principalMinor;
        if (cost == null || cost <= 0 || cost > held.investedMinor) throw CoreError('請填寫本金，且不可超過目前投入');
        trade.principalMinor = cost;
      } else {
        throw CoreError('請選擇要平倉的買入交易');
      }
    }
    holding.trades.add(trade);
    if (CivilDate.tryParse(settle)! <= today) {
      try {
        confirmTrade(holdingId, tradeId, settle);
      } on CoreError {
        holding.trades.remove(trade);
        rethrow;
      }
    }
  }

  /// Replaces a trade and its cash entries; nothing changes if the new values are refused.
  void updateTrade(String holdingId, String tradeId, TradeInput input, CivilDate today) => atomic((b) {
    final holding = b._holding(holdingId);
    b._requireNoLinkedSells(holding, tradeId);
    final j = holding.trades.indexWhere((t) => t.id == tradeId && t.status != TradeStatus.cancelled);
    if (j < 0) throw CoreError('找不到證券流水');
    b._removeCash(tradeId);
    holding.trades.removeAt(j);
    b.addTrade(holdingId, input, today, id: tradeId);
    // Keep its place among the other trades.
    final added = holding.trades.removeLast();
    holding.trades.insert(j, added);
  });

  /// Books the cash: cost as a non-income movement, profit or loss as 投資損益.
  void confirmTrade(String holdingId, String tradeId, String day) {
    final holding = _holding(holdingId);
    final trade = holding.trades.where((t) => t.id == tradeId).firstOrNull ?? (throw CoreError('找不到證券流水'));
    if (trade.status != TradeStatus.scheduled) throw CoreError('只有排程中的交割可以入帳');
    final principal = trade.principalMinor ?? 0;
    _upsertAdjust(
      'trade-$tradeId',
      holding.ledgerId,
      trade.accountId,
      trade.isBuy ? -principal : principal,
      day,
      '證券交割 ${holding.symbol} ${trade.isBuy ? '買入' : '賣出'} 本金',
    );
    final pnl = trade.isBuy ? 0 : (trade.proceedsMinor ?? 0) - principal;
    if (pnl != 0) {
      final kind = pnl > 0 ? CategoryKind.income : CategoryKind.expense;
      transactions.add(
        Transaction(
          id: 'pnl-$tradeId',
          ledgerId: holding.ledgerId,
          accountId: trade.accountId,
          categoryId: _ensureCategory(holding.ledgerId, '投資損益', kind, 'fa-chart-line'),
          kind: pnl > 0 ? TransactionKind.income : TransactionKind.expense,
          amountMinor: pnl,
          dayKey: day,
          note: '證券交割 ${holding.symbol} 損益',
          includeInBudget: false,
          includeInAnalysis: true,
        ),
      );
    }
    trade
      ..statusRaw = TradeStatus.confirmed.name
      ..settleDay = day;
  }

  void _requireNoLinkedSells(Holding holding, String tradeId) {
    if (holding.trades.any((t) => t.sourceBuyId == tradeId && t.status != TradeStatus.cancelled)) {
      throw CoreError('已有對應賣出，請先處理賣出');
    }
  }

  void _removeCash(String tradeId) {
    _removeTransaction('trade-$tradeId');
    _removeTransaction('pnl-$tradeId');
  }

  void cancelTrade(String holdingId, String tradeId) {
    final holding = _holding(holdingId);
    _requireNoLinkedSells(holding, tradeId);
    final trade = holding.trades.where((t) => t.id == tradeId).firstOrNull ?? (throw CoreError('找不到證券流水'));
    _removeCash(tradeId);
    trade.statusRaw = TradeStatus.cancelled.name;
  }

  void rescheduleTrade(String holdingId, String tradeId, String settleDay) {
    final holding = _holding(holdingId);
    if (CivilDate.tryParse(settleDay) == null) throw CoreError('日期格式錯誤：$settleDay');
    final trade = holding.trades.where((t) => t.id == tradeId && t.status == TradeStatus.scheduled).firstOrNull;
    if (trade == null) throw CoreError('僅排程中的交割可改期');
    trade.settleDay = settleDay;
  }

  void deleteTrade(String holdingId, String tradeId) {
    final holding = _holding(holdingId);
    _requireNoLinkedSells(holding, tradeId);
    _removeCash(tradeId);
    holding.trades.removeWhere((t) => t.id == tradeId);
  }

  void deleteHolding(String id) {
    for (final t in holdings.where((h) => h.id == id).firstOrNull?.trades ?? const <SecurityTrade>[]) {
      _removeCash(t.id);
    }
    holdings.removeWhere((h) => h.id == id);
  }

  /// Books every scheduled trade whose settlement day has arrived.
  int settleDueTrades(CivilDate today) {
    var count = 0;
    for (final h in holdings) {
      for (final t in h.trades.toList()) {
        final due = CivilDate.tryParse(t.settleDay);
        if (t.status != TradeStatus.scheduled || due == null || due > today) continue;
        try {
          confirmTrade(h.id, t.id, t.settleDay!);
          count++;
        } on CoreError {
          // Left scheduled for the user to deal with.
        }
      }
    }
    return count;
  }

  /// Settled value of holdings counted in total assets.
  int includedSecuritiesMinor(String ledgerId) => holdings
      .where((h) => h.ledgerId == ledgerId && h.countsInAssets)
      .fold(
        0,
        (a, h) => satAdd(a, h.position(includeScheduled: false, costMode: securitiesCostMode).displayValueMinor),
      );
}
