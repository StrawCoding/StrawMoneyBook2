/// 有價證券: holdings with prices entered by hand, trades and their settlement.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/ledger_book.dart';
import '../scope.dart';
import '../widgets/kit.dart';

String _number(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';

class SecuritiesScreen extends StatelessWidget {
  const SecuritiesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final costMode = store.book.securitiesCostMode;
    final positions = [for (final h in store.holdings) (h, h.position(includeScheduled: true, costMode: costMode))];
    final invested = positions.fold<int>(0, (s, p) => s + p.$2.investedMinor);
    final market = positions.fold<int>(0, (s, p) => s + p.$2.displayValueMinor);
    void add() => context.push(const HoldingForm(), dialog: true);
    return SmbPage(
      title: T('有價證券'),
      actions: [IconButton(tooltip: T('新增標的'), onPressed: add, icon: const Icon(Icons.add))],
      children: [
        SmbSection(
          title: T('投資摘要'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Segments(
                [(false, T('市值估價')), (true, T('只認成本'))],
                costMode,
                onChanged: (on) => store.run((b) => b.securitiesCostMode = on),
              ),
            ),
            EntryRow(title: T('總投入'), amount: MoneyFormat.text(invested)),
            EntryRow(title: T('市值'), amount: MoneyFormat.text(market)),
            if (!costMode) EntryRow(title: T('市值與投入差額'), amount: MoneyFormat.text(market - invested, signed: true)),
            EntryRow(
              title: T('計入總資產'),
              amount: MoneyFormat.text(store.book.includedSecuritiesMinor(store.activeLedgerId)),
            ),
          ],
        ),
        if (positions.isEmpty)
          EmptyState(T('尚未新增有價證券'), icon: 'fa-chart-line', action: T('新增標的'), onAction: add)
        else
          SmbSection(
            children: [
              for (final (holding, position) in positions)
                EntryRow(
                  title: '${holding.symbol} ${holding.name}',
                  detail: T('{0} 股 · 投入 {1}', [_number(position.quantity), MoneyFormat.text(position.investedMinor)]),
                  amount: MoneyFormat.text(position.displayValueMinor),
                  caption: costMode ? null : MoneyFormat.text(position.deltaMinor, signed: true),
                  amountColor: theme.text,
                  chevron: true,
                  onTap: () => context.push(HoldingScreen(holding.id)),
                ),
            ],
          ),
      ],
    );
  }
}

class HoldingScreen extends StatelessWidget {
  const HoldingScreen(this.holdingId, {super.key});
  final String holdingId;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final holding = store.holdings.where((h) => h.id == holdingId).firstOrNull;
    if (holding == null) return SmbPage(title: T('有價證券'), children: [EmptyState(T('找不到證券標的'))]);
    final position = holding.position(includeScheduled: true, costMode: store.book.securitiesCostMode);
    final trades = [...holding.trades]..sort((a, b) => b.dayKey.compareTo(a.dayKey));
    void trade(bool buy) => context.push(TradeForm(holding: holding, isBuy: buy), dialog: true);

    void attempt(void Function(LedgerBook) change) => store.run(change);

    return SmbPage(
      title: '${holding.symbol} ${holding.name}',
      children: [
        SmbCard(
          child: Column(
            children: [
              InfoRow(T('持有股數'), T('{0} 股', [_number(position.quantity)])),
              InfoRow(T('總投入'), MoneyFormat.text(position.investedMinor)),
              InfoRow(T('市值'), MoneyFormat.text(position.displayValueMinor)),
              InfoRow(T('市值與投入差額'), MoneyFormat.text(position.deltaMinor, signed: true)),
              InfoRow(
                T('手動市價'),
                holding.priceMajor == null
                    ? T('未設定，以均價估')
                    : T('{0}（{1}）', [_number(holding.priceMajor!), holding.priceDay ?? '']),
              ),
              InfoRow(
                T('交割帳戶'),
                holding.settlementAccountId == null ? T('未設定') : store.accountName(holding.settlementAccountId),
              ),
              InfoRow(T('列入資產'), holding.countsInAssets ? T('是') : T('否')),
            ],
          ),
        ),
        WideButton(
          T('編輯標的／更新市價'),
          secondary: true,
          onPressed: () => context.push(HoldingForm(holding: holding), dialog: true),
        ),
        Row(
          children: [
            Expanded(child: WideButton(T('買入'), onPressed: () => trade(true))),
            const SizedBox(width: 10),
            Expanded(child: WideButton(T('賣出／回收'), secondary: true, onPressed: () => trade(false))),
          ],
        ),
        Text(T('買賣／交割紀錄'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        if (trades.isEmpty) EmptyState(T('尚無買賣紀錄'), icon: 'fa-chart-line'),
        for (final t in trades)
          SmbCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${t.isBuy ? T('買入') : T('賣出')} ${t.fundsOnly ? T('（只記資金）') : T('{0} 股 @ {1}', [_number(t.quantity), _number(t.priceMajor)])}',
                      ),
                    ),
                    Text(
                      MoneyFormat.text(t.isBuy ? t.buyPrincipalMinor : (t.proceedsMinor ?? 0)),
                      style: amountStyle(theme.text, 15),
                    ),
                  ],
                ),
                Text(
                  T('{0} · 交割 {1} · {2}', [
                    t.dayKey,
                    t.settleDay ?? t.dayKey,
                    switch (t.status) {
                      TradeStatus.scheduled => T('排程中'),
                      TradeStatus.confirmed => T('已入帳'),
                      TradeStatus.cancelled => T('已取消'),
                    },
                  ]),
                  style: TextStyle(color: theme.muted, fontSize: 12.5),
                ),
                Wrap(
                  spacing: 4,
                  alignment: WrapAlignment.end,
                  children: [
                    if (t.status == TradeStatus.scheduled) ...[
                      TextButton(
                        onPressed: () => attempt((b) => b.confirmTrade(holding.id, t.id, '${store.today}')),
                        child: Text(T('提前確認')),
                      ),
                      TextButton(
                        onPressed: () async {
                          final day = await pickDay(
                            context,
                            CivilDate.tryParse(t.settleDay ?? t.dayKey) ?? store.today,
                          );
                          if (day != null) attempt((b) => b.rescheduleTrade(holding.id, t.id, '$day'));
                        },
                        child: Text(T('改期')),
                      ),
                    ],
                    if (t.status != TradeStatus.cancelled) ...[
                      TextButton(
                        onPressed: () =>
                            context.push(TradeForm(holding: holding, isBuy: t.isBuy, editing: t), dialog: true),
                        child: Text(T('編輯')),
                      ),
                      TextButton(
                        onPressed: () async {
                          if (await confirm(context, T('取消交割'))) attempt((b) => b.cancelTrade(holding.id, t.id));
                        },
                        child: Text(T('取消交割')),
                      ),
                    ],
                    TextButton(
                      onPressed: () async {
                        if (await confirm(context, T('刪除這筆紀錄'), action: T('刪除'))) {
                          attempt((b) => b.deleteTrade(holding.id, t.id));
                        }
                      },
                      child: Text(T('刪除'), style: TextStyle(color: theme.danger)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        WideButton(
          T('刪除標的'),
          destructive: true,
          onPressed: () async {
            if (!await confirm(context, T('確定刪除此標的與其流水？已入帳交割會一併回滾。'), action: T('刪除'))) return;
            if (!context.mounted) return;
            final navigator = Navigator.of(context);
            if (store.run((b) => b.deleteHolding(holdingId))) navigator.pop();
          },
        ),
      ],
    );
  }
}

class HoldingForm extends StatefulWidget {
  const HoldingForm({super.key, this.holding});
  final Holding? holding;

  @override
  State<HoldingForm> createState() => _HoldingFormState();
}

class _HoldingFormState extends State<HoldingForm> {
  late final _holding = widget.holding;
  late final _symbol = TextEditingController(text: _holding?.symbol ?? '');
  late final _name = TextEditingController(text: _holding?.name ?? '');
  late final _price = TextEditingController(text: _holding?.priceMajor == null ? '' : _number(_holding!.priceMajor!));
  late var _kind = _holding?.assetClass ?? 'stock';
  late var _account = _holding?.settlementAccountId ?? '';
  late var _include = _holding?.countsInAssets ?? true;

  @override
  void dispose() {
    for (final c in [_symbol, _name, _price]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return FormPage(
      title: _holding == null ? T('新增標的') : T('編輯標的'),
      onSave: () {
        double? price;
        if (_price.text.trim().isNotEmpty) {
          price = double.tryParse(_price.text.trim());
          if (price == null) return T('價格格式錯誤');
        }
        final ok = store.run(
          (b) => b.saveHolding(
            id: _holding?.id,
            ledgerId: store.activeLedgerId,
            symbol: _symbol.text,
            name: _name.text,
            assetClass: _kind,
            priceMajor: price,
            priceDay: '${store.today}',
            includeInAssets: _include,
            settlementAccountId: _account.isEmpty ? null : _account,
          ),
        );
        return ok ? null : store.takeError();
      },
      builder: (context) => [
        Field(T('代碼'), _symbol),
        Field(T('名稱'), _name),
        Segments([('stock', T('股票')), ('etf', 'ETF')], _kind, onChanged: (v) => setState(() => _kind = v)),
        Field(T('手動市價（選填）'), _price, number: true),
        SmbSection(
          children: [
            PickerRow(
              T('交割帳戶'),
              _account,
              accountGroups(store.activeAccounts),
              emptyLabel: T('未設定'),
              onChanged: (v) => setState(() => _account = v),
            ),
            SwitchRow(T('列入資產'), _include, onChanged: (v) => setState(() => _include = v)),
          ],
        ),
      ],
    );
  }
}

class TradeForm extends StatefulWidget {
  const TradeForm({super.key, required this.holding, required this.isBuy, this.editing});
  final Holding holding;
  final bool isBuy;
  final SecurityTrade? editing;

  @override
  State<TradeForm> createState() => _TradeFormState();
}

class _TradeFormState extends State<TradeForm> {
  final _quantity = TextEditingController(),
      _price = TextEditingController(),
      _fee = TextEditingController(),
      _principal = TextEditingController(),
      _gross = TextEditingController();
  var _funds = false, _lot = '', _account = '';
  bool? _intoCost;
  CivilDate? _day, _settle;
  var _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final store = context.store;
    final trade = widget.editing;
    if (trade == null) {
      _account = widget.holding.settlementAccountId ?? '';
      _day = store.today;
      _settle = Securities.settlementDay(store.today);
      return;
    }
    _account = trade.accountId;
    _funds = trade.fundsOnly;
    if (trade.quantity > 0) _quantity.text = _number(trade.quantity);
    if (trade.priceMajor > 0) _price.text = _number(trade.priceMajor);
    if (trade.feeMinor > 0) _fee.text = MoneyFormat.editable(trade.feeMinor);
    _lot = trade.sourceBuyId ?? '';
    // Keeps the way the fee was counted when the trade was saved.
    final notional = jsRound(trade.quantity * trade.priceMajor * 100).toInt();
    if (trade.feeMinor > 0 && !trade.fundsOnly) {
      _intoCost = trade.isBuy ? trade.principalMinor != notional : trade.proceedsMinor == notional;
    }
    if (trade.fundsOnly) {
      if (trade.principalMinor case final p?) _principal.text = MoneyFormat.editable(p);
      if (!trade.isBuy) _gross.text = MoneyFormat.editable(trade.proceedsMinor ?? 0);
    }
    _day = CivilDate.tryParse(trade.dayKey) ?? store.today;
    _settle = CivilDate.tryParse(trade.settleDay ?? '') ?? _day;
  }

  @override
  void dispose() {
    for (final c in [_quantity, _price, _fee, _principal, _gross]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _save() {
    final store = context.store;
    var bad = false;
    int? optional(TextEditingController c) {
      if (c.text.trim().isEmpty) return null;
      final v = positiveMinor(c.text);
      if (v == null) bad = true;
      return v;
    }

    final fee = optional(_fee), principal = optional(_principal), gross = optional(_gross);
    if (bad) return T('金額格式錯誤');
    if (_account.isEmpty) return T('請選擇交割帳戶');
    final input = TradeInput(
      isBuy: widget.isBuy,
      fundsOnly: _funds,
      feeMinor: fee ?? 0,
      feeIntoCost: _intoCost,
      principalMinor: principal,
      grossMinor: gross,
      sourceBuyId: _lot.isEmpty ? null : _lot,
      dayKey: '$_day',
      settleDay: '$_settle',
      accountId: _account,
    );
    if (!_funds) {
      final q = double.tryParse(_quantity.text.trim()), p = double.tryParse(_price.text.trim());
      if (q == null || p == null) return T('股數或單價格式錯誤');
      input
        ..quantity = q
        ..priceMajor = p;
    }
    final id = widget.editing?.id;
    final ok = store.run(
      (b) => id != null
          ? b.updateTrade(widget.holding.id, id, input, store.today)
          : b.addTrade(widget.holding.id, input, store.today),
    );
    return ok ? null : store.takeError();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final buy = widget.isBuy;
    // The holding without the trade being edited, so the lot it closed is offered again.
    final others = Holding.fromJson(widget.holding.toJson())..trades.removeWhere((t) => t.id == widget.editing?.id);
    final lots = buy ? const <OpenLot>[] : others.openLots(funds: _funds);
    return FormPage(
      title: widget.editing != null ? T('編輯流水') : (buy ? T('買入') : T('賣出／回收')),
      onSave: _save,
      builder: (context) => [
        Segments(
          [(false, T('完整持倉')), (true, T('只記資金'))],
          _funds,
          onChanged: (v) {
            setState(() {
              _funds = v;
              if (v != (widget.editing?.fundsOnly ?? false)) _lot = '';
            });
          },
        ),
        if (_funds) ...[
          if (buy)
            Field(T('本金'), _principal, number: true)
          else ...[
            Field(T('回收金額'), _gross, number: true),
            Field(_lot.isEmpty ? T('對應本金') : T('對應本金（空白＝該筆剩餘全部）'), _principal, number: true),
          ],
        ] else ...[
          Field(T('股數'), _quantity, number: true),
          Field(T('單價'), _price, number: true),
        ],
        Field(T('手續費'), _fee, number: true),
        Segments(
          [(true, T('併入成本')), (false, T('從回收扣'))],
          _intoCost ?? true,
          onChanged: (v) => setState(() => _intoCost = v),
        ),
        SmbSection(
          children: [
            if (!buy)
              PickerRow(
                _funds ? T('對應買入（可選）') : T('對應買入'),
                _lot,
                [
                  PickGroup(T('對應買入'), [
                    for (final lot in lots)
                      PickOption(
                        lot.buy.id,
                        '${lot.buy.dayKey} · ${_funds ? '' : T('剩 {0} 股 · ', [_number(lot.quantity)])}${T('成本 {0}', [MoneyFormat.text(lot.principalMinor)])}',
                      ),
                  ]),
                ],
                // Funds records may stay unlinked; a position sell must close a buy.
                emptyLabel: _funds ? T('不對應（依平均成本）') : T('請選擇'),
                onChanged: (v) => setState(() => _lot = v),
              ),
            DayRow(
              T('成交日'),
              _day!,
              onChanged: (v) => setState(() {
                if ('$v' != widget.editing?.dayKey) _settle = Securities.settlementDay(v);
                _day = v;
              }),
            ),
            DayRow(T('交割日'), _settle!, onChanged: (v) => setState(() => _settle = v)),
            PickerRow(
              T('交割帳戶'),
              _account,
              accountGroups(store.activeAccounts),
              onChanged: (v) => setState(() => _account = v),
            ),
          ],
        ),
        Text(T('交割日到了才扣款或入帳（預設成交後兩個交易日）。'), style: TextStyle(color: context.smb.muted, fontSize: 12.5)),
      ],
    );
  }
}
