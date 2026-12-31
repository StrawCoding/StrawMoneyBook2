import 'package:material_ui/material_ui.dart';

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

  CivilDate _budgetDay(CivilDate anchor, DayRange range, CivilDate today, int? payDay) {
    if (_mode == HomeFilterMode.all) return today;
    if (_mode == HomeFilterMode.day) return anchor;
    if (range.contains('$today')) return today;
    final month = HomeFeed.range(HomeFilterMode.month, anchor, payDay);
    for (var day = month.start; day <= month.end; day = day.addDays(1)) {
      if (day.day == today.day) return day;
    }
    return anchor;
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
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() => _only = _only == kind ? null : kind),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _only == kind ? color : Colors.transparent, width: 1.5),
            ),
            child: Figure(name, MoneyFormat.text(amount), color: color, size: 19),
          ),
        ),
      ),
    );

    final children = <Widget>[
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  T('首頁'),
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: theme.text),
                ),
                Text(T('今天過得怎樣'), style: TextStyle(color: theme.muted)),
              ],
            ),
          ),
          const LedgerSwitcher(),
        ],
      ),
      Stepper2(
        title,
        onStep: _mode == HomeFilterMode.all ? null : step,
        onTitle: () async {
          final picked = await showModalBottomSheet<(HomeFilterMode, CivilDate?)>(
            context: context,
            isScrollControlled: true,
            builder: (_) => _PeriodSheet(mode: _mode, day: anchor, today: store.today),
          );
          if (picked != null) {
            setState(() {
              _mode = picked.$1;
              _picked = picked.$2;
            });
          }
        },
      ),
      BudgetSummaryCard(day: _budgetDay(anchor, range, store.today, payDay)),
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
            const SizedBox(height: 8),
            InfoRow(T('結餘'), MoneyFormat.text(totals.netMinor)),
          ],
        ),
      ),
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(T('交易紀錄'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                Text(T('{0} 共 {1} 筆', [title, shown.length]), style: TextStyle(color: theme.muted, fontSize: 12.5)),
              ],
            ),
          ),
          IconButton(
            tooltip: T('搜尋交易'),
            onPressed: () => context.push(const SearchScreen(), dialog: true),
            icon: Fa('fa-magnifying-glass', size: 18, color: theme.primary),
          ),
          IconButton(
            tooltip: T('交易日曆'),
            onPressed: () => context.push(const CalendarScreen(), dialog: true),
            icon: Fa('fa-calendar-days', size: 18, color: theme.primary),
          ),
        ],
      ),
      if (groups.isEmpty)
        EmptyState(
          T('目前還沒有符合範圍的交易，先快速新增第一筆紀錄。'),
          action: T('立即記帳'),
          onAction: () => context.push(const EntryScreen(), dialog: true),
        ),
      // A day and its entries share one card.
      for (final group in groups)
        SmbCard(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        group.dayKey,
                        style: TextStyle(color: theme.text, fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text(
                      '${T('收')} ${MoneyFormat.text(group.incomeMinor)}',
                      style: TextStyle(color: theme.ok, fontSize: 12),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${T('支')} ${MoneyFormat.text(group.expenseMinor)}',
                      style: TextStyle(color: theme.danger, fontSize: 12),
                    ),
                  ],
                ),
              ),
              for (final tx in group.items) TransactionRow(tx, showsDay: false),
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
            SmbList(padBottom: 76, children: children),
            Positioned(
              right: 20,
              bottom: bar + 12,
              child: FilledButton(
                key: const ValueKey('home-fab'),
                onPressed: () => context.push(const EntryScreen(), dialog: true),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                child: Text('+ ${T('快速新增')}'),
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
  const _PeriodSheet({required this.mode, required this.day, required this.today});
  final HomeFilterMode mode;
  final CivilDate day, today;

  @override
  State<_PeriodSheet> createState() => _PeriodSheetState();
}

class _PeriodSheetState extends State<_PeriodSheet> {
  late var _mode = widget.mode;
  late var _day = widget.day;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(T('調整期間'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          Segments(
            [
              (HomeFilterMode.all, T('全部')),
              (HomeFilterMode.year, T('年')),
              (HomeFilterMode.month, T('月')),
              (HomeFilterMode.day, T('日')),
            ],
            _mode,
            onChanged: (v) => setState(() => _mode = v),
          ),
          const SizedBox(height: 12),
          if (_mode != HomeFilterMode.all)
            SmbCard(
              padding: EdgeInsets.zero,
              child: DayRow(T('日期'), _day, onChanged: (v) => setState(() => _day = v)),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              // Nothing to jump to when everything is shown.
              if (_mode != HomeFilterMode.all) ...[
                Expanded(
                  child: WideButton(
                    switch (_mode) {
                      HomeFilterMode.year => T('今年'),
                      HomeFilterMode.day => T('今天'),
                      _ => T('本月'),
                    },
                    secondary: true,
                    onPressed: () => Navigator.pop(context, (_mode, null as CivilDate?)),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: WideButton(
                  T('完成'),
                  onPressed: () => Navigator.pop(context, (_mode, _day == widget.today ? null : _day)),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
