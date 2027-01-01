/// The claim sheet as a PDF, laid out as `ClaimPDF.swift` does: a summary, the payments, then the
/// items, continued over as many pages as they need.
library;

import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../app/store.dart';
import '../../core/ledger_book.dart';
import '../widgets/kit.dart';
import '../widgets/report.dart';
import 'claims.dart';

const _margin = reportMargin, _width = reportWidth, _gap = 14.0, _bottom = 1123.0 - 34;
const _slate = Color(0xFF475569), _blue = Color(0xFF2563EB), _line = Color(0x3D94A3B8);
const _white = Color(0xFFFFFFFF);
const _tableWidth = _width - 32;

/// Panel padding, heading and table head.
const _panelTop = 14.0 + 40 + 10 + 34;

class _Row {
  const _Row(
    this.index,
    this.title,
    this.type,
    this.category,
    this.source,
    this.date,
    this.amount,
    this.settled,
    this.remaining,
    this.note, {
    this.continuation = false,
  });
  final String index, title, type, category, source, date, amount, settled, remaining, note;

  /// The rest of a note that did not fit on the page before.
  final bool continuation;

  _Row withNote(String note, {bool? continuation}) => _Row(
    index,
    title,
    type,
    category,
    source,
    date,
    amount,
    settled,
    remaining,
    note,
    continuation: continuation ?? this.continuation,
  );
}

class _Content {
  _Content(BookStore store, ClaimSheet sheet)
    : title = sheet.title,
      status = claimStatusLabel(sheet, store.book),
      counterparty = sheet.counterparty ?? '-',
      updated = _date(sheet.updatedDay ?? sheet.createdDay),
      note = sheet.note ?? '',
      total = _money(store.book.claimTotal(sheet)),
      paid = _money(store.book.claimPaid(sheet)),
      remaining = _money(store.book.claimRemaining(sheet)),
      hasPaid = store.book.claimPaid(sheet) > 0,
      partial = store.book.claimItems(sheet).any((i) => i.settledMinor > 0) && store.book.claimRemaining(sheet) > 0,
      payments = [
        for (final p in sheet.payments ?? const <ClaimPayment>[])
          [
            _date(p.dayKey),
            store.accountName(p.accountId).isEmpty ? T('未指定帳戶') : store.accountName(p.accountId),
            _money(p.amountMinor),
          ],
      ],
      rows = [
        for (final (i, item) in store.book.claimItems(sheet).indexed)
          _Row(
            '${i + 1}'.padLeft(2, '0'),
            claimItemTitle(item),
            claimTypeLabel(item),
            switch (item.source) {
              ClaimItemSource.advance => T('代收'),
              ClaimItemSource.loan => T('導入借出'),
              _ => item.categoryId == null ? T('未分類') : store.categoryName(item.categoryId!),
            },
            claimSourceLabel(item),
            _date(item.dayKey),
            _money(item.amountMinor),
            _money(item.settledMinor),
            _money(item.remainingMinor),
            item.note,
          ),
      ];

  final String title, status, counterparty, updated, note, total, paid, remaining;
  final bool hasPaid, partial;
  final List<List<String>> payments;
  final List<_Row> rows;

  static String _money(int minor) => MoneyFormat.text(max(0, minor));
  static String _date(String? key) => key?.replaceAll('-', '/') ?? '-';
}

/// Draws wrapped text and returns its height.
double _draw(
  Report r,
  String text,
  double x,
  double y,
  double width,
  double size, {
  Color color = reportInk,
  bool bold = false,
  TextAlign align = TextAlign.left,
}) => r.text(text, x, y, width, size, color: color, bold: bold, align: align, lines: null);

double _height(Report r, String text, double width, double size, {bool bold = false}) =>
    r.measure(text, width, size, bold: bold, lines: null);

/// A box shaded from its top left corner to its bottom right one.
void _shaded(Report r, Rect rect, double radius, Color from, Color to, Color border) {
  r.paint((canvas) {
    final paint = Paint()..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight, [from, to]);
    canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)), paint);
  });
  r.box(rect, radius: radius, border: border);
}

void _background(Report r) => r.paint((canvas) {
  final page = Offset.zero & reportPage;
  canvas.drawRect(
    page,
    Paint()..shader = ui.Gradient.linear(page.topLeft, page.bottomRight, [_white, const Color(0xFFF8FAFC)]),
  );
  canvas.drawCircle(
    page.topRight,
    320,
    Paint()..shader = ui.Gradient.radial(page.topRight, 320, [const Color(0xFFECF3FE), const Color(0xFFFEFEFF)]),
  );
});

double _firstHeader(Report r, _Content c) {
  var y = _margin;
  const inner = _width - 40;
  final hint = T('匯入報銷備註與手動代收項目均已納入此 PDF。');
  final hero = 18 + 16 + 8 + _height(r, c.title, inner, 28, bold: true) + 10 + _height(r, hint, inner, 12) + 18;
  _shaded(r, Rect.fromLTWH(_margin, y, _width, hero), 24, const Color(0xFFEFF6FF), _white, _line);
  var inside = y + 18;
  inside += _draw(r, T('請款單'), _margin + 20, inside, inner, 11, color: _blue) + 8;
  inside += _draw(r, c.title, _margin + 20, inside, inner, 28, bold: true) + 10;
  _draw(r, hint, _margin + 20, inside, inner, 12, color: _slate);
  y += hero + _gap;

  const third = (_width - 20) / 3;
  final metrics = [
    (T('請款淨額'), c.total, reportInk, const Color(0xFF1E293B), const Color(0x00000000), const Color(0xFFF8FAFC)),
    (T('已入帳'), c.paid, const Color(0xFFECFDF5), _white, const Color(0x4710B981), reportInk),
    (T('剩餘未收'), c.remaining, const Color(0xFFFFFBEB), _white, const Color(0x47F59E0B), reportInk),
  ];
  for (final (i, (name, value, from, to, border, color)) in metrics.indexed) {
    final x = _margin + i * (third + 10);
    _shaded(r, Rect.fromLTWH(x, y, third, 76), 18, from, to, border);
    _draw(r, name, x + 16, y + 14, third - 32, 11, color: i == 0 ? const Color(0xB8F8FAFC) : reportMuted);
    _draw(r, value, x + 16, y + 36, third - 32, 22, color: color, bold: true);
  }
  y += 76 + _gap;

  const half = (_width - 10) / 2;
  final cards = [
    (T('狀態'), c.status),
    (T('請款對象'), c.counterparty),
    (T('更新時間'), c.updated),
    (T('項目數'), '${c.rows.length}'),
  ];
  for (final (i, (name, value)) in cards.indexed) {
    final x = _margin + (i % 2) * (half + 10), top = y + (i ~/ 2) * 68;
    r.box(Rect.fromLTWH(x, top, half, 58), radius: 18, fill: _white, border: _line);
    _draw(r, name, x + 14, top + 11, half - 28, 11, color: reportMuted);
    r.text(value, x + 14, top + 31, half - 28, 13, bold: true);
  }
  y += 58 + 68 + _gap;

  // The summary has one page; a very long note or list is cut there, the totals stay complete.
  var short = c.note.split('\n').take(6).join('\n');
  if (short.length > 240) short = short.substring(0, 240);
  final note = short.length < c.note.length ? '$short…' : c.note;
  if (note.isNotEmpty) {
    final h = 12 + 16 + 6 + _height(r, note, _width - 28, 13) + 12;
    r.box(Rect.fromLTWH(_margin, y, _width, h), radius: 18, fill: _white, border: _line);
    _draw(r, T('備註'), _margin + 14, y + 12, _width - 28, 11, color: reportMuted);
    _draw(r, note, _margin + 14, y + 34, _width - 28, 13);
    y += h + _gap;
  }

  if (c.hasPaid || c.payments.isNotEmpty) {
    const rowHeight = 32.0;
    final listed = c.payments.sublist(max(0, c.payments.length - 8));
    final hidden = c.payments.length - listed.length;
    final h = 12 + 20 + 8 + rowHeight * (max(1, listed.length) + (hidden > 0 ? 2 : 1)) + 12;
    r.box(Rect.fromLTWH(_margin, y, _width, h), radius: 18, fill: _white, border: _line);
    _draw(r, T('入帳紀錄'), _margin + 14, y + 12, _width - 28, 14, bold: true);
    var top = y + 40;
    const inner = _width - 28 - 24;
    final widths = [
      for (final share in [1.4, 1.0, 1.2]) (inner - 20) * share / 3.6,
    ];
    void row(List<String> values, {bool head = false}) {
      r.box(
        Rect.fromLTWH(_margin + 14, top, _width - 28, rowHeight),
        radius: head ? 8 : 0,
        fill: head ? const Color(0xFFF1F5F9) : _white,
      );
      var x = _margin + 26;
      for (final (i, value) in values.indexed) {
        r.text(
          value,
          x,
          top + 9,
          widths[i],
          head ? 11 : 12,
          bold: head || i == 2,
          align: i == 2 ? TextAlign.right : TextAlign.left,
        );
        x += widths[i] + 10;
      }
      top += rowHeight;
    }

    row([T('入帳時間'), T('帳戶'), T('入帳金額')], head: true);
    if (c.payments.isEmpty) _draw(r, T('尚無入帳紀錄'), _margin + 26, top + 9, inner, 12, color: reportMuted);
    if (hidden > 0) {
      _draw(r, T('另有較早的 {0} 筆入帳', [hidden]), _margin + 26, top + 9, inner, 12, color: reportMuted);
      top += rowHeight;
    }
    for (final payment in listed) {
      row(payment);
    }
    y += h + _gap;
  }
  return y;
}

double _continuationHeader(Report r, _Content c) {
  const left = _width - 40 - 230;
  final h = max(18 + 16 + 8 + _height(r, c.title, left, 22, bold: true) + 18, 92.0);
  r.box(Rect.fromLTWH(_margin, _margin, _width, h), radius: 24, fill: _white, border: _line);
  _draw(r, T('請款單明細'), _margin + 20, _margin + 18, left, 11, color: _blue);
  _draw(r, c.title, _margin + 20, _margin + 42, left, 22, bold: true);
  const x = _margin + _width - 250;
  for (final (i, (name, value)) in [(T('請款淨額'), c.total), (T('已入帳'), c.paid), (T('剩餘未收'), c.remaining)].indexed) {
    final top = _margin + 18 + i * 20;
    r.text(name, x, top, 110, 12, color: _slate, align: TextAlign.right);
    r.text(value, x + 114, top, 116, 12, bold: true, align: TextAlign.right);
  }
  return _margin + h + _gap;
}

/// SMB's grid templates: fixed columns, the others sharing what is left.
List<double> _columns(bool partial) {
  final fixed = partial ? <double?>[36, null, null, 78, 72, 72, 72] : <double?>[46, null, null, null, 98, 94];
  final shares = partial ? [2.0, 1.0] : [2.25, 1.15, 1.3];
  final free = _tableWidth - 28 - fixed.nonNulls.fold(0.0, (a, b) => a + b) - 12 * (fixed.length - 1);
  final total = shares.fold(0.0, (a, b) => a + b);
  var next = 0;
  return [for (final width in fixed) width ?? free * shares[next++] / total];
}

double _rowHeight(Report r, _Row row, bool partial) {
  final widths = _columns(partial);
  var h = _height(r, row.title, widths[1], 13, bold: true) + 4 + _height(r, row.type, widths[1], 11);
  if (!row.continuation) h = max(h, _height(r, row.category, widths[2], 13));
  if (row.note.isNotEmpty) h += 8 + 8 + 14 + 6 + _height(r, row.note, _tableWidth - 48, 13) + 8;
  return h + 20;
}

void _drawRow(Report r, _Row row, double x, double y, bool partial) {
  final widths = _columns(partial);
  var left = x + 14;
  final starts = <double>[];
  for (final w in widths) {
    starts.add(left);
    left += w + 12;
  }
  final top = y + 10;
  _draw(r, row.index, starts[0], top, widths[0], 12, color: _blue, bold: true);
  var below = top + _draw(r, row.title, starts[1], top, widths[1], 13, bold: true) + 4;
  below += _draw(r, row.type, starts[1], below, widths[1], 11, color: reportMuted);
  if (!row.continuation) {
    final categoryBottom = top + _draw(r, row.category, starts[2], top, widths[2], 13);
    void cell(
      int i,
      String text,
      double size, {
      Color color = reportInk,
      bool bold = false,
      TextAlign align = TextAlign.left,
    }) => r.text(text, starts[i], top, widths[i], size, color: color, bold: bold, align: align);
    if (partial) {
      cell(3, row.date, 12);
      cell(4, row.amount, 13, bold: true, align: TextAlign.right);
      cell(5, row.settled, 12, color: const Color(0xFF047857), align: TextAlign.right);
      cell(6, row.remaining, 12, color: const Color(0xFFB45309), align: TextAlign.right);
    } else {
      cell(3, row.source, 13);
      cell(4, row.date, 13);
      cell(5, row.amount, 14, bold: true, align: TextAlign.right);
    }
    below = max(below, categoryBottom);
  }
  if (row.note.isNotEmpty) {
    final h = 8 + 14 + 6 + _height(r, row.note, _tableWidth - 48, 13) + 8;
    r.box(
      Rect.fromLTWH(x + 14, below + 8, _tableWidth - 28, h),
      radius: 12,
      fill: Color(row.continuation ? 0xFFEEF2FF : 0xFFEFF6FF),
    );
    _draw(r, row.continuation ? T('報銷備註（續）') : T('報銷備註'), x + 24, below + 16, _tableWidth - 48, 11, color: reportMuted);
    _draw(r, row.note, x + 24, below + 36, _tableWidth - 48, 13);
  }
}

/// Cuts a note that cannot fit in [room]; the rest becomes a row of its own.
(_Row, _Row)? _split(Report r, _Row row, double room, bool partial) {
  final characters = row.note.characters;
  var low = 0, high = characters.length;
  while (low < high) {
    final mid = (low + high + 1) ~/ 2;
    if (_rowHeight(r, row.withNote('${characters.take(mid)}'), partial) <= room) {
      low = mid;
    } else {
      high = mid - 1;
    }
  }
  if (low <= 0 || low >= characters.length) return null;
  return (row.withNote('${characters.take(low)}'), row.withNote('${characters.skip(low)}', continuation: true));
}

void _drawPanel(Report r, _Content c, List<_Row> rows, double y) {
  final heights = [for (final row in rows) _rowHeight(r, row, c.partial)];
  final body = rows.isEmpty ? 44.0 : heights.fold(0.0, (a, b) => a + b);
  r.box(Rect.fromLTWH(_margin, y, _width, _panelTop + body + 16), radius: 22, fill: _white, border: _line);
  _draw(r, T('請款單明細'), _margin + 16, y + 14, _tableWidth - 120, 11, color: reportMuted);
  r.text(c.title, _margin + 16, y + 30, _tableWidth - 120, 18, bold: true);
  r.text(
    T('項目數：{0}', [c.rows.length]),
    _margin + 16 + _tableWidth - 120,
    y + 32,
    120,
    12,
    color: const Color(0xFF1E293B),
    bold: true,
    align: TextAlign.right,
  );

  const x = _margin + 16;
  var top = y + 14 + 40 + 10;
  r.box(Rect.fromLTWH(x, top, _tableWidth, 34), radius: 10, fill: const Color(0xFFE2E8F0));
  final titles = c.partial
      ? ['#', T('說明'), T('分類'), T('日期'), T('請款金額'), T('已請款'), T('剩餘')]
      : ['#', T('說明'), T('分類'), T('來源'), T('日期'), T('金額')];
  var left = x + 14;
  for (final (i, w) in _columns(c.partial).indexed) {
    final right = c.partial ? i >= 4 : i == 5;
    r.text(
      titles[i],
      left,
      top + 10,
      w,
      11,
      color: const Color(0xFF334155),
      bold: true,
      align: right ? TextAlign.right : TextAlign.left,
    );
    left += w + 12;
  }
  top += 34;
  if (rows.isEmpty) _draw(r, T('尚未加入項目'), x + 14, top + 14, _tableWidth - 28, 13, color: reportMuted);
  for (final (i, row) in rows.indexed) {
    if (i > 0) r.box(Rect.fromLTWH(x, top, _tableWidth, 1), fill: const Color(0xFFE2E8F0));
    _drawRow(r, row, x, top, c.partial);
    top += heights[i];
  }
}

/// The items of each page.
List<List<_Row>> _paginate(_Content c) {
  final pages = <List<_Row>>[];
  final queue = [...c.rows];
  do {
    // Header heights depend on text only, so measuring draws into a report that is thrown away.
    final scratch = Report();
    final start = pages.isEmpty ? _firstHeader(scratch, c) : _continuationHeader(scratch, c);
    var room = _bottom - 18 - start - _panelTop - 16;
    final rows = <_Row>[];
    while (queue.isNotEmpty) {
      final row = queue.first, h = _rowHeight(scratch, row, c.partial);
      if (h <= room) {
        rows.add(queue.removeAt(0));
        room -= h;
        continue;
      }
      // Keep rows whole unless one cannot fit even on an empty continuation page.
      const fresh = _bottom - 18 - _margin - 110 - _panelTop - 16;
      final alone = rows.isEmpty && pages.isNotEmpty;
      final parts = alone || h > fresh ? _split(scratch, row, room, c.partial) : null;
      if (parts != null) {
        rows.add(parts.$1);
        queue[0] = parts.$2;
      } else if (alone) {
        rows.add(queue.removeAt(0));
      }
      break;
    }
    pages.add(rows);
  } while (queue.isNotEmpty);
  return pages;
}

Future<Uint8List> claimReport(BookStore store, ClaimSheet sheet) {
  final c = _Content(store, sheet);
  final pages = _paginate(c);
  final report = Report();
  for (final (number, rows) in pages.indexed) {
    if (number > 0) report.newPage();
    _background(report);
    final start = number == 0 ? _firstHeader(report, c) : _continuationHeader(report, c);
    // A first page too full for any item holds only the summary.
    if (rows.isNotEmpty || c.rows.isEmpty) _drawPanel(report, c, rows, start);
  }
  return report.pdf();
}
