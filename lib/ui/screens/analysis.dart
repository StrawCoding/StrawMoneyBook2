/// 分析: income and expense by category or account, with CSV and PDF export.
library;

import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../core/ledger_book.dart';
import '../scope.dart';
import '../widgets/kit.dart';
import '../widgets/report.dart';
import '../widgets/transaction_row.dart';
import 'analysis_report.dart';

class AnalysisScreen extends StatefulWidget {
  const AnalysisScreen({super.key});

  @override
  State<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends State<AnalysisScreen> {
  var _mode = HomeFilterMode.month;
  CivilDate? _picked;
  var _kind = CategoryKind.expense;
  var _byAccount = false, _exporting = false;

  Future<void> _pdf(BuildContext context, String period, DayRange range, String? budgetKey) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final store = context.store;
      final bytes = await analysisReport(store, period: period, range: range, budgetKey: budgetKey);
      if (!context.mounted) return;
      await shareBytes(context, 'StrawMB-analysis-${store.today}.pdf', bytes);
    } catch (e) {
      if (context.mounted) await alert(context, T('匯出失敗'), '$e');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final ledgerId = store.activeLedgerId;
    final anchor = _picked ?? store.today;
    final range = HomeFeed.range(_mode, anchor, store.activePayDay);
    final result = _byAccount
        ? store.book.accountBreakdown(ledgerId, _kind, range)
        : store.book.breakdown(ledgerId, _kind, range);
    final income = store.book.breakdown(ledgerId, CategoryKind.income, range).total;
    final expense = store.book.breakdown(ledgerId, CategoryKind.expense, range).total;
    final title = L(HomeFeed.title(_mode, anchor, store.activePayDay));
    String name(String id) => _byAccount ? store.accountName(id) : store.categoryName(id);
    String percent(double r) => '${(r * 100).toStringAsFixed(1)}%';

    Future<void> csv(BuildContext context) async {
      final rows = [
        [T('名稱'), T('筆數'), T('占比'), T('金額')],
        for (final s in result.shares)
          [name(s.categoryId), '${s.count}', percent(s.ratio), (s.amountMinor / 100).toStringAsFixed(2)],
      ];
      // Quoted, and a leading apostrophe keeps spreadsheets from running a name as a formula.
      String cell(String v) {
        final safe = v.isNotEmpty && '=+@\t\r'.contains(v[0]) ? "'$v" : v;
        return '"${safe.replaceAll('"', '""')}"';
      }

      final text = rows.map((r) => r.map(cell).join(',')).join('\r\n');
      await shareBytes(context, 'StrawMB-analysis.csv', utf8.encode('\uFEFF$text'));
    }

    Widget figure(String label, int minor, Color color) => Expanded(
      child: Column(
        spacing: 2,
        children: [
          Text(label, style: TextStyle(color: theme.muted, fontSize: 12)),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(MoneyFormat.text(minor), style: amountStyle(color, 17, FontWeight.w400)),
          ),
        ],
      ),
    );

    String icon(CategoryShare share) {
      if (!_byAccount) return store.categoryIcon(share.categoryId);
      final account = store.activeAccounts.where((a) => a.id == share.categoryId).firstOrNull;
      return account == null ? 'fa-wallet' : accountIcon(account);
    }

    Widget row(CategoryShare share, Color tint) => SmbCard(
      onTap: _byAccount ? null : () => context.push(CategoryDetailScreen(share.categoryId, range)),
      child: Row(
        spacing: 8,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
          ),
          SizedBox(
            width: 22,
            child: Center(child: CategoryIcon(icon(share), color: tint)),
          ),
          Expanded(
            child: Row(
              spacing: 8,
              children: [
                Flexible(child: Text(name(share.categoryId))),
                Flexible(
                  child: Text(T('{0} 筆', [share.count]), style: TextStyle(color: theme.muted, fontSize: 12)),
                ),
              ],
            ),
          ),
          Text(percent(share.ratio), style: TextStyle(color: theme.muted, fontSize: 13)),
          Text(MoneyFormat.text(share.amountMinor), style: amountStyle(theme.text, 17, FontWeight.w400)),
        ],
      ),
    );

    return Scaffold(
      appBar: SmbNavBar(
        title: T('分析'),
        actions: [
          Builder(
            builder: (context) => TextButton(onPressed: () => csv(context), child: const Text('CSV')),
          ),
          TextButton(
            onPressed: _exporting
                ? null
                : () => _pdf(
                    context,
                    title,
                    range,
                    _mode == HomeFilterMode.month ? store.budgetPeriod(anchor).key : null,
                  ),
            child: Text(_exporting ? '…' : 'PDF'),
          ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: SmbList(
          children: [
            Segments(
              [(HomeFilterMode.all, T('全部')), (HomeFilterMode.year, T('年')), (HomeFilterMode.month, T('月'))],
              _mode,
              onChanged: (v) => setState(() => _mode = v),
            ),
            Stepper2(
              title,
              onStep: _mode == HomeFilterMode.all
                  ? null
                  : (d) => setState(() => _picked = HomeFeed.step(_mode, anchor, store.activePayDay, d)),
            ),
            Segments(
              [(CategoryKind.expense, T('支出')), (CategoryKind.income, T('收入'))],
              _kind,
              onChanged: (v) => setState(() => _kind = v),
            ),
            SmbCard(
              child: Row(
                children: [
                  figure(T('收入'), income, theme.ok),
                  figure(T('支出'), expense, theme.danger),
                  figure(T('結餘'), income - expense, theme.text),
                ],
              ),
            ),
            Segments(
              [(false, T('依分類')), (true, T('依帳戶'))],
              _byAccount,
              onChanged: (v) => setState(() => _byAccount = v),
            ),
            SmbCard(child: Center(child: _Donut(result, _kind == CategoryKind.expense ? T('支出') : T('收入')))),
            for (final (i, share) in result.shares.indexed) row(share, chartColors[i % chartColors.length]),
            ..._assetCards(context),
          ],
        ),
      ),
    );
  }

  /// Current balances, not limited to the period.
  List<Widget> _assetCards(BuildContext context) {
    final store = context.store;
    final accounts = store.activeAccounts;
    final cash = [
      for (final a in accounts)
        if (a.accountKind != AccountKind.credit && a.countsInAssets && store.baseBalance(a) > 0)
          (a.name, store.baseBalance(a)),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    final total = cash.fold<int>(0, (s, e) => s + e.$2);
    final cards = accounts.where((a) => a.accountKind == AccountKind.credit).toList();
    var debt = 0, limit = 0, limited = 0;
    for (final card in cards) {
      final balance = store.baseBalance(card);
      if (balance < 0) debt -= balance;
      if ((card.creditLimitMinor ?? 0) > 0) {
        limit += card.creditLimitMinor!;
        if (balance < 0) limited -= balance;
      }
    }
    final positions = [
      for (final h in store.holdings) h.position(includeScheduled: true, costMode: store.book.securitiesCostMode),
    ];

    Widget card(String title, List<(String, String)> lines) => SmbCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          for (final (a, b) in lines) InfoRow(a, b, size: 15),
        ],
      ),
    );

    return [
      if (total > 0)
        card(T('帳戶資產占比'), [
          for (final (n, v) in cash) (n, '${(v / total * 100).toStringAsFixed(1)}%　${MoneyFormat.text(v)}'),
        ]),
      if (cards.isNotEmpty)
        card(T('信用卡'), [
          (T('總欠款'), MoneyFormat.text(debt)),
          if (limit > 0) (T('平均額度使用率'), '${(limited / limit * 100).round()}%'),
        ]),
      if (positions.isNotEmpty)
        card(T('證券'), [
          (T('投入成本'), MoneyFormat.text(positions.fold(0, (s, p) => s + p.investedMinor))),
          (T('目前價值'), MoneyFormat.text(positions.fold(0, (s, p) => s + p.displayValueMinor))),
          (T('損益'), MoneyFormat.text(positions.fold(0, (s, p) => s + p.deltaMinor))),
        ]),
    ];
  }
}

class _Donut extends StatelessWidget {
  const _Donut(this.result, this.label);
  final Breakdown result;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = context.smb;
    return Semantics(
      label: '$label ${MoneyFormat.text(result.total)}',
      child: Container(
        width: 180,
        height: 180,
        margin: const EdgeInsets.all(20),
        child: CustomPaint(
          painter: _DonutPainter([for (final s in result.shares) s.ratio], theme.muted.withValues(alpha: 0.2)),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: TextStyle(color: theme.muted, fontSize: 12)),
                SizedBox(
                  width: 120,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(MoneyFormat.text(result.total), style: amountStyle(theme.text, 20, FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.ratios, this.track);
  final List<double> ratios;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 26.0;
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, 6.283185307179586, false, paint..color = track);
    var angle = -1.5707963267948966;
    for (var i = 0; i < ratios.length; i++) {
      final sweep = ratios[i].clamp(0, 1) * 6.283185307179586;
      if (sweep <= 0) continue;
      canvas.drawArc(rect, angle, sweep, false, paint..color = chartColors[i % chartColors.length]);
      angle += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) => old.ratios.toString() != ratios.toString() || old.track != track;
}

/// One category's entries in the period.
class CategoryDetailScreen extends StatelessWidget {
  const CategoryDetailScreen(this.categoryId, this.range, {super.key});
  final String categoryId;
  final DayRange range;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final rows = store.book
        .transactionsIn(store.activeLedgerId, range)
        .where(
          (t) =>
              t.includeInAnalysis != false &&
              (categoryId.startsWith(addonSharePrefix)
                  ? AddonNote.items(t.note).any((i) => i.minor > 0 && '$addonSharePrefix${i.label}' == categoryId)
                  : t.categoryId == categoryId),
        )
        .toList();
    return Scaffold(
      appBar: SmbNavBar(title: store.categoryName(categoryId)),
      body: SafeArea(
        top: false,
        bottom: false,
        child: ListView.separated(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.paddingOf(context).bottom),
          itemCount: rows.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (_, i) => TransactionCard(rows[i]),
        ),
      ),
    );
  }
}
