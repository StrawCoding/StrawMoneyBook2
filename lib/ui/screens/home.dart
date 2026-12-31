import 'package:material_ui/material_ui.dart';

import '../../app/store.dart';
import '../../core/ledger_book.dart';
import '../scope.dart';
import '../widgets/kit.dart';
import '../widgets/ledger_switcher.dart';
import '../widgets/transaction_row.dart';
import 'budget.dart';
import 'calendar.dart';
import 'entry.dart';
import 'search.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  var _mode = HomeFilterMode.month;

  /// Null follows today.
  CivilDate? _picked;

  /// Only one of income or expense when a chip is on.
  TransactionKind? _only;

  /// The day the budget card describes. A picked day is shown as is; browsing months or years keeps
  /// today's day number (SMB `useHomeBudgetSummaryMetrics`).
  CivilDate _budgetDay(BookStore store, CivilDate anchor) {
    if (_mode == HomeFilterMode.all) return store.today;
    if (_mode == HomeFilterMode.day) return anchor;
    final period = store.budgetPeriod(anchor).range;
    if (period.contains('${store.today}')) return store.today;
    final days = CivilDate.daysIn(anchor.year, anchor.month);
    final same = CivilDate(anchor.year, anchor.month, store.today.day < days ? store.today.day : days);
    return period.contains('$same') ? same : anchor;
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final payDay = store.activePayDay;
    final anchor = _picked ?? store.today;
    final range = HomeFeed.range(_mode, anchor, payDay);
    final rows = store.book.transactionsIn(store.activeLedgerId, range);
    final totals = store.book.homeTotals(rows);
    final shown = _only == null ? rows : rows.where((t) => t.kind == _only).toList();
    final groups = HomeFeed.groups(shown, store.book);
    final title = L(HomeFeed.title(_mode, anchor, payDay));

    void step(int direction) => setState(() => _picked = HomeFeed.step(_mode, anchor, payDay, direction));

    Widget chip(TransactionKind kind, String name, int amount, Color color) => Expanded(
      child: Semantics(
        selected: _only == kind,
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => setState(() => _only = _only == kind ? null : kind),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(16)),
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: _only == kind ? Border.all(color: color, width: 2) : null,
            ),
            child: Figure(name, MoneyFormat.text(amount), color: color, size: 20),
          ),
        ),
      ),
    );

    Widget tool(String name, IconData icon, Widget page) => SizedBox(
      width: 40,
      height: 36,
      child: IconButton(
        tooltip: name,
        padding: EdgeInsets.zero,
        onPressed: () => context.push(page, dialog: true),
        icon: Icon(icon, size: 21, color: theme.primary),
      ),
    );

    final children = <Widget>[
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  T('首頁'),
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: theme.text),
                ),
              ),
              const LedgerSwitcher(),
            ],
          ),
          const SizedBox(height: 4),
          Text(T('今天過得怎樣'), style: TextStyle(color: theme.muted, fontSize: 13)),
        ],
      ),
      Stepper2(
        title,
        onStep: _mode == HomeFilterMode.all ? null : step,
        onTitle: () => context.push(
          _PeriodSheet(
            mode: _mode,
            picked: _picked,
            today: store.today,
            onChanged: (mode, picked) => setState(() {
              _mode = mode;
              _picked = picked;
            }),
          ),
          dialog: true,
        ),
      ),
      BudgetSummaryCard(day: _budgetDay(store, anchor)),
      SmbCard(
        child: Column(
          children: [
            Row(
              children: [
                chip(TransactionKind.income, T('收入'), totals.incomeMinor, theme.ok),
                const SizedBox(width: 10),
                chip(TransactionKind.expense, T('支出'), totals.expenseMinor, theme.danger),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(T('結餘'), style: TextStyle(color: theme.muted, fontSize: 15)),
                ),
                Text(MoneyFormat.text(totals.netMinor), style: amountStyle(theme.text, 15, FontWeight.w400)),
              ],
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(T('交易紀錄'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(T('{0} 共 {1} 筆', [title, shown.length]), style: TextStyle(color: theme.muted, fontSize: 13)),
                ],
              ),
            ),
            tool(T('搜尋交易'), CupertinoIcons.search, const SearchScreen()),
            const SizedBox(width: 4),
            tool(T('交易日曆'), CupertinoIcons.calendar, const CalendarScreen()),
          ],
        ),
      ),
      if (groups.isEmpty)
        SmbCard(
          child: Column(
            children: [
              Text(
                T('目前還沒有符合範圍的交易，先快速新增第一筆紀錄。'),
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.muted, fontSize: 13),
              ),
              TextButton(onPressed: () => context.push(const EntryScreen(), dialog: true), child: Text(T('立即記帳'))),
            ],
          ),
        ),
      // A day and its entries share one card.
      for (final group in groups)
        SmbCard(
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      group.dayKey,
                      style: TextStyle(color: theme.text, fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    T('收 {0}', [MoneyFormat.text(group.incomeMinor)]),
                    style: TextStyle(color: theme.ok, fontSize: 12),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    T('支 {0}', [MoneyFormat.text(group.expenseMinor)]),
                    style: TextStyle(color: theme.danger, fontSize: 12),
                  ),
                ],
              ),
              for (final tx in group.items) ...[
                const SizedBox(height: 10),
                TransactionRow(tx, showsDay: false, inset: false),
              ],
            ],
          ),
        ),
    ];

    // The bar's height arrives as bottom padding; the button floats just above it.
    final bar = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            SmbList(padBottom: 90, children: children),
            Positioned(
              right: 20,
              bottom: bar + 20,
              child: FilledButton(
                key: const ValueKey('home-fab'),
                onPressed: () => context.push(const EntryScreen(), dialog: true),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                child: Text(T('+ 快速新增')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 調整期間: all, a year, a month or a day.
class _PeriodSheet extends StatefulWidget {
  const _PeriodSheet({required this.mode, required this.picked, required this.today, required this.onChanged});
  final void Function(HomeFilterMode mode, CivilDate? picked) onChanged;
  final HomeFilterMode mode;
  final CivilDate? picked;
  final CivilDate today;

  @override
  State<_PeriodSheet> createState() => _PeriodSheetState();
}

class _PeriodSheetState extends State<_PeriodSheet> {
  late var _mode = widget.mode;
  late var _picked = widget.picked;

  void _set(HomeFilterMode mode, CivilDate? picked) {
    setState(() {
      _mode = mode;
      _picked = picked;
    });
    widget.onChanged(mode, picked);
  }

  @override
  Widget build(BuildContext context) => SmbPage(
    title: T('調整期間'),
    closes: false,
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(T('完成')))],
    children: [
      SegmentRow(
        [
          (HomeFilterMode.all, T('全部')),
          (HomeFilterMode.year, T('年')),
          (HomeFilterMode.month, T('月')),
          (HomeFilterMode.day, T('日')),
        ],
        _mode,
        onChanged: (v) => _set(v, _picked),
      ),
      if (_mode != HomeFilterMode.all) ...[
        DayRow(T('日期'), _picked ?? widget.today, onChanged: (v) => _set(_mode, v)),
        ButtonRow(
          switch (_mode) {
            HomeFilterMode.year => T('今年'),
            HomeFilterMode.month => T('本月'),
            _ => T('今天'),
          },
          onPressed: () {
            _set(_mode, null);
            Navigator.pop(context);
          },
        ),
      ],
    ],
  );
}
