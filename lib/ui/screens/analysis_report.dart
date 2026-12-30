/// The analysis as a PDF: totals, income and expense by category, budgets, accounts and every entry.
library;

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../app/store.dart';
import '../../core/ledger_book.dart';
import '../widgets/kit.dart';
import '../widgets/report.dart';

typedef _Share = ({String name, int amount, int? count, double ratio});

Future<Uint8List> analysisReport(
  BookStore store, {
  required String period,
  required DayRange range,
  String? budgetKey,
}) {
  final report = Report();
  final ledgerId = store.activeLedgerId;
  final book = store.book;
  const x = reportMargin;

  (int, List<_Share>) shares(CategoryKind kind) {
    final r = book.breakdown(ledgerId, kind, range);
    return (
      r.total,
      [
        for (final s in r.shares)
          (name: store.categoryName(s.categoryId), amount: s.amountMinor, count: s.count, ratio: s.ratio),
      ],
    );
  }

  final (incomeTotal, incomes) = shares(CategoryKind.income);
  final (expenseTotal, expenses) = shares(CategoryKind.expense);

  // Header
  report.box(
    const Rect.fromLTWH(x, reportMargin, reportWidth, 108),
    radius: 18,
    fill: const Color(0xFFF8FAFC),
    border: reportLine,
  );
  report.text(T('分析報表'), x + 20, report.y + 16, 340, 24, bold: true);
  report.text(store.activeLedgerName, x + 20, report.y + 56, 340, 13, color: reportMuted);
  final meta = [(T('報表期間'), period), (T('匯出時間'), '${store.today}'), (T('幣別'), 'TWD')];
  for (var i = 0; i < meta.length; i++) {
    final top = report.y + 18 + i * 26;
    report.text(meta[i].$1, x + 390, top, 90, 11, color: reportMuted);
    report.text(meta[i].$2, x + 480, top, reportWidth - 500, 12, bold: true, align: TextAlign.right);
  }
  report.y += 124;

  const third = (reportWidth - 20) / 3;
  final balance = incomeTotal - expenseTotal;
  final numbers = [
    (T('收入'), incomeTotal, reportIncome),
    (T('支出'), expenseTotal, reportExpense),
    (T('結餘'), balance, balance >= 0 ? reportIncome : reportExpense),
  ];
  for (var i = 0; i < numbers.length; i++) {
    final left = x + i * (third + 10);
    report.box(Rect.fromLTWH(left, report.y, third, 70), radius: 16, border: reportLine);
    report.text(numbers[i].$1, left + 14, report.y + 12, third - 28, 11, color: reportMuted);
    report.text(
      MoneyFormat.text(numbers[i].$2),
      left + 14,
      report.y + 32,
      third - 28,
      22,
      color: numbers[i].$3,
      bold: true,
    );
  }
  report.y += 86;

  /// A donut on the left, bars on the right.
  void pair(String heading, String totalLabel, List<_Share> items, int sum, Color tone) {
    if (items.isEmpty) return;
    report.need(30 + 230);
    report.text(heading, x, report.y, reportWidth * 0.6, 16, bold: true);
    report.text(
      T('{0} 項', [items.length]),
      x + reportWidth * 0.6,
      report.y + 3,
      reportWidth * 0.4,
      11,
      color: reportMuted,
      align: TextAlign.right,
    );
    report.y += 30;
    final center = Offset(x + 115, report.y + 110);
    report.donut([for (final i in items) i.ratio], center);
    report.text(totalLabel, center.dx - 60, center.dy - 20, 120, 11, color: reportMuted, align: TextAlign.center);
    report.text(
      MoneyFormat.text(sum),
      center.dx - 62,
      center.dy - 2,
      124,
      17,
      color: tone,
      bold: true,
      align: TextAlign.center,
    );
    double? donutEnd = report.y + 230;
    const left = x + 250, width = reportWidth - 250;
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (report.need(54)) donutEnd = null;
      final color = chartColors[i % chartColors.length];
      report.box(Rect.fromLTWH(left, report.y + 4, 14, 14), radius: 4, fill: color);
      report.text(item.name, left + 24, report.y + 3, width - 100, 12, bold: true);
      report.text(
        '${(item.ratio * 100).toStringAsFixed(1)}%',
        left + width - 70,
        report.y + 3,
        70,
        12,
        color: reportMuted,
        align: TextAlign.right,
      );
      report.bar(left, report.y + 25, width, item.ratio, color);
      report.text(MoneyFormat.text(item.amount), left, report.y + 35, width / 2, 11, color: tone);
      if (item.count != null) {
        report.text(
          T('{0} 筆', [item.count]),
          left + width / 2,
          report.y + 35,
          width / 2,
          11,
          color: reportMuted,
          align: TextAlign.right,
        );
      }
      report.y += 54;
    }
    if (donutEnd != null && donutEnd > report.y) report.y = donutEnd;
    report.y += 16;
  }

  pair(T('收入分析'), T('收入合計'), incomes, incomeTotal, reportIncome);
  pair(T('支出分析'), T('支出合計'), expenses, expenseTotal, reportExpense);

  if (budgetKey != null) {
    final budgets = [
      for (final p in book.budgetPoolsOf(ledgerId, budgetKey))
        () {
          final s = book.poolStats(p, range, range.end);
          return (p.name, s.spentPeriodMinor, s.periodBudgetMinor);
        }(),
      for (final row in book.budgetOverview(ledgerId, budgetKey, range).rows)
        (store.categoryName(row.item.categoryId), row.spentMinor, row.budgetMinor),
    ];
    if (budgets.isNotEmpty) {
      report.need(30 + 82);
      report.text(T('預算達成'), x, report.y, reportWidth, 16, bold: true);
      report.y += 30;
      const half = (reportWidth - 10) / 2;
      for (var start = 0; start < budgets.length; start += 2) {
        report.need(82);
        for (var column = 0; column < 2 && start + column < budgets.length; column++) {
          final (name, spent, budget) = budgets[start + column];
          final left = x + column * (half + 10);
          final ratio = budget > 0 ? spent / budget : 0.0;
          final color = spent > budget ? const Color(0xFFFA5252) : const Color(0xFF4DABF7);
          report.box(Rect.fromLTWH(left, report.y, half, 74), radius: 14, border: reportLine);
          report.text(name, left + 12, report.y + 12, half - 90, 12, bold: true);
          report.text(
            '${(ratio * 100).round()}%',
            left + half - 64,
            report.y + 12,
            52,
            12,
            color: reportMuted,
            align: TextAlign.right,
          );
          report.bar(left + 10, report.y + 39, half - 20, ratio, color);
          report.text(
            T('已花 {0}', [MoneyFormat.text(spent)]),
            left + 10,
            report.y + 52,
            half / 2,
            10.5,
            color: reportExpense,
          );
          report.text(
            T('預算 {0}', [MoneyFormat.text(budget)]),
            left + half / 2,
            report.y + 52,
            half / 2 - 10,
            10.5,
            align: TextAlign.right,
          );
        }
        report.y += 82;
      }
      report.y += 8;
    }
  }

  final cash = [
    for (final a in store.activeAccounts)
      if (a.accountKind != AccountKind.credit && a.countsInAssets && store.baseBalance(a) > 0)
        (a.name, store.baseBalance(a)),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  final cashTotal = cash.fold<int>(0, (s, e) => s + e.$2);
  pair(
    T('帳戶占比'),
    T('帳戶合計'),
    [for (final (n, v) in cash) (name: n, amount: v, count: null, ratio: v / cashTotal)],
    cashTotal,
    reportInk,
  );

  final rows = book.transactionsIn(ledgerId, range).toList()
    ..sort((a, b) => '${b.dayKey} ${b.time ?? ''}'.compareTo('${a.dayKey} ${a.time ?? ''}'));
  if (rows.isNotEmpty) {
    const widths = [76.0, 42.0, 110.0, 110.0, 100.0, reportWidth - 438];
    final headings = [T('日期'), T('類型'), T('分類'), T('帳戶'), T('金額'), T('備註')];
    void head() {
      report.box(Rect.fromLTWH(x, report.y, reportWidth, 28), radius: 8, fill: reportTrack);
      var left = x;
      for (var i = 0; i < headings.length; i++) {
        report.text(
          headings[i],
          left + 6,
          report.y + 7,
          widths[i] - 12,
          11,
          color: reportMuted,
          bold: true,
          align: i == 4 ? TextAlign.right : TextAlign.left,
        );
        left += widths[i];
      }
      report.y += 32;
    }

    report.need(30 + 32 + 26);
    report.text(T('交易明細'), x, report.y, reportWidth / 2, 16, bold: true);
    report.text(
      T('{0} 筆', [rows.length]),
      x + reportWidth / 2,
      report.y + 3,
      reportWidth / 2,
      11,
      color: reportMuted,
      align: TextAlign.right,
    );
    report.y += 30;
    head();
    final types = {
      TransactionKind.income: T('收入'),
      TransactionKind.expense: T('支出'),
      TransactionKind.transfer: T('轉帳'),
      TransactionKind.adjust: T('調整'),
    };
    for (final tx in rows) {
      if (report.need(26)) head();
      final tone = tx.kind == TransactionKind.income
          ? reportIncome
          : (tx.kind == TransactionKind.expense ? reportExpense : reportInk);
      var account = store.accountName(tx.accountId);
      if (tx.peerAccountId != null) account += ' → ${store.accountName(tx.peerAccountId)}';
      final cells = [
        tx.dayKey,
        types[tx.kind] ?? '',
        tx.categoryId.isEmpty ? '—' : store.categoryName(tx.categoryId),
        account,
        MoneyFormat.text(tx.amountMinor),
        tx.note.isEmpty ? '—' : tx.note,
      ];
      var left = x;
      for (var i = 0; i < cells.length; i++) {
        report.text(
          cells[i],
          left + 6,
          report.y + 4,
          widths[i] - 12,
          11,
          color: i == 4 ? tone : reportInk,
          align: i == 4 ? TextAlign.right : TextAlign.left,
        );
        left += widths[i];
      }
      report.box(Rect.fromLTWH(x, report.y + 24, reportWidth, 0.5), fill: reportLine);
      report.y += 26;
    }
  }
  return report.pdf();
}
