/// The claim sheet as a PDF: summary, receipts and the item table.
library;

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../app/store.dart';
import '../../core/ledger_book.dart';
import '../widgets/kit.dart';
import '../widgets/report.dart';
import 'claims.dart';

Future<Uint8List> claimReport(BookStore store, ClaimSheet sheet) {
  final report = Report();
  final items = store.book.claimItems(sheet);
  final paid = store.book.claimPaid(sheet);
  const x = reportMargin, inner = reportWidth - 40;

  report.text(T('請款單'), x, report.y, reportWidth, 11, color: const Color(0xFF2563EB), bold: true);
  report.y += 22;
  report.y += report.text(sheet.title, x, report.y, reportWidth, 26, bold: true, lines: null) + 8;
  report.y += report.text(T('匯入報銷備註與手動代收項目均已納入此 PDF。'), x, report.y, reportWidth, 12, color: reportMuted) + 14;

  const third = (reportWidth - 20) / 3;
  final numbers = [
    (T('請款淨額'), store.book.claimTotal(sheet)),
    (T('已入帳'), paid),
    (T('剩餘未收'), store.book.claimRemaining(sheet)),
  ];
  for (var i = 0; i < numbers.length; i++) {
    final left = x + i * (third + 10);
    report.box(Rect.fromLTWH(left, report.y, third, 72), radius: 16, border: reportLine);
    report.text(numbers[i].$1, left + 14, report.y + 12, third - 28, 11, color: reportMuted);
    report.text(MoneyFormat.text(numbers[i].$2), left + 14, report.y + 32, third - 28, 22, bold: true);
  }
  report.y += 86;

  for (final (name, value) in [
    (T('狀態'), claimStatusLabel(sheet, store.book)),
    (T('請款對象'), sheet.counterparty ?? '-'),
    (T('更新時間'), sheet.updatedDay ?? sheet.createdDay),
    (T('項目數'), '${items.length}'),
  ]) {
    report.text(name, x, report.y, 120, 12, color: reportMuted);
    report.text(value, x + 130, report.y, reportWidth - 130, 12, bold: true);
    report.y += 22;
  }
  if (sheet.note case final note? when note.isNotEmpty) {
    report.y += 8;
    report.y += report.text(note, x, report.y, reportWidth, 12, lines: 6) + 4;
  }

  final payments = sheet.payments ?? const <ClaimPayment>[];
  if (payments.isNotEmpty) {
    report.y += 14;
    report.need(70);
    report.text(T('入帳紀錄'), x, report.y, reportWidth, 14, bold: true);
    report.y += 26;
    for (final p in payments) {
      report.need(24);
      final account = store.accountName(p.accountId);
      report.text(p.dayKey, x + 12, report.y, 180, 12);
      report.text(account.isEmpty ? T('未指定帳戶') : account, x + 200, report.y, 300, 12);
      report.text(
        MoneyFormat.text(p.amountMinor),
        x + 510,
        report.y,
        reportWidth - 522,
        12,
        bold: true,
        align: TextAlign.right,
      );
      report.y += 24;
    }
  }

  report.y += 16;
  const columns = [36.0, 300.0, 130.0, 100.0, reportWidth - 566];
  void head() {
    report.box(Rect.fromLTWH(x, report.y, reportWidth, 30), radius: 8, fill: reportLine);
    var left = x;
    final titles = ['#', T('說明'), T('分類'), T('日期'), T('金額')];
    for (var i = 0; i < titles.length; i++) {
      report.text(
        titles[i],
        left + 8,
        report.y + 8,
        columns[i] - 16,
        11,
        bold: true,
        align: i == 4 ? TextAlign.right : TextAlign.left,
      );
      left += columns[i];
    }
    report.y += 34;
  }

  report.need(90);
  report.text(T('請款單明細'), x, report.y, inner, 14, bold: true);
  report.y += 26;
  head();
  if (items.isEmpty) report.text(T('尚未加入項目'), x + 12, report.y + 6, inner, 12, color: reportMuted);
  for (var i = 0; i < items.length; i++) {
    final item = items[i];
    final category = switch (item.source) {
      ClaimItemSource.advance => T('代收'),
      ClaimItemSource.loan => T('導入借出'),
      _ => item.categoryId == null ? T('未分類') : store.categoryName(item.categoryId!),
    };
    final detail = [
      '${claimTypeLabel(item)} · ${claimSourceLabel(item)}',
      if (item.settledMinor > 0) T('已回寫 {0}', [MoneyFormat.text(item.settledMinor)]),
      if (item.note.isNotEmpty) item.note,
    ].join('\n');
    // A note longer than a page is cut; twenty lines is far past any receipt note.
    final titleHeight = report.measure(claimItemTitle(item), columns[1] - 16, 12, bold: true, lines: 2);
    final detailHeight = report.measure(detail, columns[1] - 16, 10.5, lines: 20);
    final height = titleHeight + detailHeight + 16;
    if (report.need(height)) head();
    var left = x;
    report.text('${i + 1}'.padLeft(2, '0'), left + 8, report.y + 6, columns[0] - 8, 11, bold: true);
    left += columns[0];
    report.text(claimItemTitle(item), left + 8, report.y + 6, columns[1] - 16, 12, bold: true, lines: 2);
    report.text(detail, left + 8, report.y + 8 + titleHeight, columns[1] - 16, 10.5, color: reportMuted, lines: 20);
    left += columns[1];
    report.text(category, left + 8, report.y + 6, columns[2] - 16, 12);
    left += columns[2];
    report.text(item.dayKey ?? '-', left + 8, report.y + 6, columns[3] - 16, 12);
    left += columns[3];
    report.text(
      MoneyFormat.text(item.amountMinor),
      left + 8,
      report.y + 6,
      columns[4] - 16,
      12,
      bold: true,
      align: TextAlign.right,
    );
    report.y += height;
    report.box(Rect.fromLTWH(x, report.y, reportWidth, 1), fill: reportLine);
  }
  return report.pdf();
}
