/// Reads bank, card and stored-value statements scraped from web pages.
/// Tables are lists of rows, each row a list of cell texts, header first.
library;

import 'dart:convert';
import 'dart:math';

import 'dates.dart';
import 'models.dart';

typedef Tables = List<List<List<String>>>;

final _space = RegExp(r'\s+');
String _squash(String s) => s.split(_space).where((p) => p.isNotEmpty).join(' ');
String _compactCell(String s) => s.replaceAll(_space, '');

/// Civil day in Taiwan.
CivilDate taipeiToday() => CivilDate.fromDateTime(DateTime.now().toUtc().add(const Duration(hours: 8)));

abstract final class BankParse {
  static const _dateNames = ['交易日', '帳務日', '記帳日', '日期', '交易時間'];
  static const _outNames = ['支出', '提款', '提金', '提匯'];
  static const _inNames = ['存入', '存款金額', '存金'];
  static const _cardAmountNames = ['新臺幣金額', '新台幣金額', '臺幣金額', '台幣金額'];

  /// Index of the first column whose name contains one of [names]; earlier names win.
  static int? column(List<String> header, List<String> names) {
    for (final name in names) {
      final i = header.indexWhere((c) => _compactCell(c).contains(name));
      if (i >= 0) return i;
    }
    return null;
  }

  /// "115/09/01", "2026-09-01 12:30" → "2026-09-01". Years below 1911 are ROC years.
  static String? dayKey(String text) {
    var parts = RegExp(r'\d+').allMatches(text).take(3).map((m) => int.tryParse(m[0]!)).nonNulls.toList();
    // Written without separators: 1150901 or 20260901.
    if (parts.isNotEmpty && parts.first >= 1000000) {
      final w = parts.first;
      parts = [w ~/ 10000, w ~/ 100 % 100, w % 100];
    }
    if (parts.length != 3) return null;
    final year = parts[0] < 1911 ? parts[0] + 1911 : parts[0];
    final month = parts[1], day = parts[2];
    if (month < 1 || month > 12 || day < 1 || year < 2000 || year >= 2200 || day > CivilDate.daysIn(year, month)) {
      return null;
    }
    return CivilDate(year, month, day).toString();
  }

  /// "1,234.50" → 123450; null when the cell holds no number.
  static int? minor(String text) {
    final digits = text.replaceAll(RegExp(r'[^0-9.]'), '');
    final value = double.tryParse(digits);
    if (value == null || !value.isFinite || value >= 1e11) return null;
    return (value * 100).round();
  }

  /// The first "H:mm" in the text, as "HH:mm".
  static String? clock(String text) {
    for (final word in text.split(_space)) {
      final parts = word.split(':').where((p) => p.isNotEmpty).toList();
      if (parts.length < 2) continue;
      final h = int.tryParse(parts[0]), m = int.tryParse(parts[1]);
      if (h == null || m == null || h < 0 || h >= 24 || m < 0 || m >= 60) continue;
      return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
    }
    return null;
  }

  /// FNV-1a, as unsigned hex; only has to be stable between runs.
  static String hash(String text) {
    var value = 0xcbf29ce484222325;
    for (final byte in utf8.encode(text)) {
      value = (value ^ byte) * 0x100000001b3;
    }
    final high = (value >>> 32).toRadixString(16);
    final low = (value & 0xffffffff).toRadixString(16);
    return high == '0' ? low : '$high${low.padLeft(8, '0')}';
  }

  static bool isCardText(String text) => text.contains('金融卡') || text.contains('簽章') || text.contains('刷卡');

  /// Rows of every table that has a date column and a 支出／存入 column.
  static List<BankRow> huaNan(Tables tables, {CivilDate? today}) {
    final out = <BankRow>[];
    final seen = <String, int>{};
    int next(String base) {
      final n = seen[base] ?? 0;
      seen[base] = n + 1;
      return n;
    }

    for (final table in tables) {
      final cards = _cardStatement(table, today ?? taipeiToday(), next);
      if (cards != null) {
        out.addAll(cards);
        continue;
      }
      // A title row may sit above the header.
      final start = table.indexWhere(
        (r) => column(r, _dateNames) != null && column(r, [..._outNames, ..._inNames]) != null,
      );
      if (start < 0) continue;
      final header = table[start];
      final dateColumn = column(header, _dateNames)!;
      final outColumn = column(header, _outNames), inColumn = column(header, _inNames);
      final summaryColumn = column(header, ['摘要', '說明', '交易內容', '備註']);
      for (final cells in table.skip(start + 1)) {
        String cell(int? i) => i == null || i >= cells.length ? '' : _squash(cells[i]);
        final line = cells.join(' ');
        if (['合計', '小計', '查無', '沒有資料'].any(line.contains)) continue;
        final day = dayKey(cell(dateColumn));
        if (day == null) continue;
        final amount = (minor(cell(inColumn)) ?? 0) - (minor(cell(outColumn)) ?? 0);
        if (amount == 0) continue;
        var summary = cell(summaryColumn);
        // 簽帳扣 is taken the moment the debit card is used; the note keeps the mark.
        final advance = line.contains('簽帳扣');
        if (advance && !summary.contains('簽帳扣')) summary = '簽帳扣 $summary';
        final base = '$day|$amount|$summary';
        final occurrence = next(base);
        // A card advance is dated when the card was used; the id keeps the booking day.
        final usedColumn = advance ? column(header, ['交易時間']) : null;
        final used = usedColumn == null ? null : dayKey(cell(usedColumn));
        out.add(
          BankRow(
            id: 'bank-hncb-${hash('$base|$occurrence')}',
            dayKey: used ?? day,
            amountMinor: amount,
            summary: summary,
            time: clock(cell(column(header, ['時間']))) ?? clock(cell(dateColumn)),
            isCardRecord: !advance && isCardText(line) ? true : null,
          ),
        );
      }
    }
    return out;
  }

  /// Whether the tables hold the card statement, with or without purchases on it.
  static bool hasCardStatement(Tables tables) => tables.any((t) => _cardHeader(t) >= 0);

  /// Where the column names of a card statement are; -1 when the table is not one.
  static int _cardHeader(List<List<String>> table) =>
      table.indexWhere((r) => column(r, ['消費日']) != null && column(r, _cardAmountNames) != null);

  /// The card tables of one period's answer without the lines an earlier period already gave (the
  /// same page again, or an overlap): a line equal in everything but its number is that line.
  static Tables unseenCardTables(Tables earlier, Tables tables) {
    String key(List<String> row, int? number) =>
        [for (var i = 0; i < row.length; i++) if (i != number) _squash(row[i])].join('\u0001');
    final left = <String, int>{};
    for (final table in earlier) {
      final start = _cardHeader(table);
      if (start < 0) continue;
      final number = column(table[start], ['No.', '序號']);
      for (final row in table.skip(start + 1)) {
        left.update(key(row, number), (n) => n + 1, ifAbsent: () => 1);
      }
    }
    final out = <List<List<String>>>[];
    for (final table in tables) {
      final start = _cardHeader(table);
      if (start < 0) continue;
      final number = column(table[start], ['No.', '序號']);
      final kept = table.sublist(0, start + 1);
      for (final row in table.skip(start + 1)) {
        final line = key(row, number);
        if ((left[line] ?? 0) > 0) {
          left[line] = left[line]! - 1;
        } else {
          kept.add(row);
        }
      }
      out.add(kept);
    }
    return out;
  }

  /// The purchases of every period read, parsed together so that equal ones are numbered apart.
  /// Where one day, amount and shop show both unposted and posted, it may be one purchase that
  /// posted between the two queries: the extra lines are marked `maybeRepeat`.
  static List<BankRow> cardPurchases(Tables tables, {CivilDate? today}) {
    List<BankRow> purchases(Tables t) =>
        huaNan(t, today: today).where((r) => r.summary.startsWith('刷卡')).toList();
    String content(BankRow r) => '${r.dayKey}|${r.amountMinor}|${r.summary}';
    final posted = <String, int>{}, unposted = <String, int>{};
    for (final table in tables) {
      final start = _cardHeader(table);
      if (start < 0) continue;
      final date = column(table[start], ['入帳日']);
      for (final line in table.skip(start + 1)) {
        final row = purchases([
          [table[start], line],
        ]).firstOrNull;
        if (row == null) continue;
        // A posting date may come without a year; any digit counts.
        final isPosted = date != null && date < line.length && line[date].contains(RegExp(r'[0-9]'));
        (isPosted ? posted : unposted).update(content(row), (n) => n + 1, ifAbsent: () => 1);
      }
    }
    final extra = {
      for (final e in posted.entries)
        if (unposted[e.key] case final n?) e.key: min(e.value, n),
    };
    final rows = purchases(tables);
    for (final row in rows.reversed) {
      final count = extra[content(row)] ?? 0;
      if (count > 0) {
        row.maybeRepeat = true;
        extra[content(row)] = count - 1;
      }
    }
    return rows;
  }

  /// 消費日｜入帳日｜消費明細｜…｜新臺幣金額. null when the table is not one.
  static List<BankRow>? _cardStatement(List<List<String>> table, CivilDate today, int Function(String) next) {
    final start = table.indexWhere((r) => column(r, ['消費日']) != null && column(r, _cardAmountNames) != null);
    if (start < 0) return null;
    final header = table[start];
    final dateColumn = column(header, ['消費日'])!, amountColumn = column(header, _cardAmountNames)!;
    final details = [
      for (var i = 0; i < header.length; i++)
        if (header[i].contains('消費明細')) i,
    ];
    final numberColumn = column(header, ['No.', '序號']);
    final out = <BankRow>[];
    for (final cells in table.skip(start + 1)) {
      String cell(int i) => i >= cells.length ? '' : _squash(cells[i]);
      // Unnumbered lines are the summary above the purchases.
      if (numberColumn != null && cell(numberColumn).isEmpty) continue;
      final day = _cardDay(cell(dateColumn), today);
      if (day == null) continue;
      final text = cell(amountColumn);
      // A minus is a payment to the card or a refund.
      if (text.contains('-') || text.contains('(')) continue;
      final amount = minor(text);
      if (amount == null || amount <= 0) continue;
      final parts = <String>[];
      for (final p in details.map(cell)) {
        if (p.isNotEmpty && !parts.contains(p)) parts.add(p);
      }
      final summary = ['刷卡', ...parts].join(' ');
      final base = 'card|$day|$amount|$summary';
      out.add(
        BankRow(
          id: 'bank-hncb-${hash('$base|${next(base)}')}',
          dayKey: day,
          amountMinor: -amount,
          summary: summary,
          isCardRecord: true,
        ),
      );
    }
    return out;
  }

  /// Also "12/01" without a year: the latest such day not in the future.
  static String? _cardDay(String text, CivilDate today) {
    final full = dayKey(text);
    if (full != null) return full;
    final parts = text.split('/').where((p) => p.isNotEmpty).map((p) => int.tryParse(_compactCell(p))).toList();
    if (parts.length != 2) return null;
    final month = parts[0], day = parts[1];
    if (month == null || day == null || month < 1 || month > 12 || day < 1) return null;
    final future = month > today.month || (month == today.month && day > today.day);
    final year = future ? today.year - 1 : today.year;
    return day > CivilDate.daysIn(year, month) ? null : CivilDate(year, month, day).toString();
  }

  /// The shape of the tables with contents blanked, for a bug report.
  static String layout(Tables tables) {
    const labels = [
      '日',
      '時間',
      '摘要',
      '說明',
      '備註',
      '支出',
      '存入',
      '提',
      '存款',
      '餘額',
      '金額',
      '交易',
      '帳號',
      '幣別',
      '消費',
      '特店',
      '商店名稱',
      '入帳',
      '授權',
      '卡號',
      '國別',
      '場所',
      '地點',
      '類別',
      '業者',
    ];
    const tails = [
      '',
      '日',
      '日期',
      '時間',
      '金額',
      '摘要',
      '說明',
      '類別',
      '類型',
      '別',
      '種類',
      '項目',
      '名稱',
      '場所',
      '地點',
      '帳號',
      '餘額',
      '序號',
      '卡號',
      '註記',
      '幣別',
      '機構',
      '方式',
      '國別',
    ];
    const heads = [...labels, '', '交易', '消費', '入帳', '授權', '扣款', '加值', '特約', '支出', '存入', '提款', '存款', '起帳', '記帳'];
    final names = {
      for (final h in heads)
        for (final t in tails) h + t,
    }..remove('');
    bool isLabel(String cell) {
      var text = _compactCell(cell);
      final open = text.indexOf(RegExp(r'[(（]'));
      if (open >= 0) text = text.substring(0, open);
      return names.contains(text);
    }

    final letter = RegExp(r'\p{L}', unicode: true), digit = RegExp(r'\d');
    String mask(String cell) {
      final text = _compactCell(cell);
      if (isLabel(cell)) return text;
      return text.runes.take(12).map(String.fromCharCode).map((c) {
        if (digit.hasMatch(c)) return '9';
        return letter.hasMatch(c) ? '字' : c;
      }).join();
    }

    bool isDate(String cell) {
      final c = _compactCell(cell);
      final parts = c.substring(0, c.length < 10 ? c.length : 10).split('/');
      return parts.length >= 2 && parts.length <= 3 && parts.every((p) => RegExp(r'^\d+$').hasMatch(p));
    }

    int score(List<List<String>> t) {
      final dated = t.where((r) => r.any(isDate)).length;
      final header = t.any((r) => r.where(isLabel).map(_compactCell).toSet().length >= 2);
      return dated * 10 + (header ? 5 : 0);
    }

    final ranked =
        [
          for (var i = 0; i < tables.length; i++)
            if (tables[i].length > 1) (i, tables[i], score(tables[i])),
        ]..sort((a, b) {
          final c = b.$3.compareTo(a.$3);
          return c != 0 ? c : a.$1.compareTo(b.$1);
        });
    final shown = ranked
        .take(10)
        .map(
          (e) => '#${e.$1} ${e.$2.length}列 ${e.$2.take(5).map((r) => '[${r.take(12).map(mask).join('|')}]').join()}',
        );
    return '表格 ${tables.length} 個；${shown.join('\n')}';
  }
}

/// 電子票證。查詢在各公司官網，由使用者輸入卡號與驗證碼。
enum TransitCard {
  easycard,
  ipass,
  icash;

  static const _dateNames = ['交易時間', '交易日期', '交易日', '日期', '時間'];
  static const _amountNames = ['交易金額', '扣款金額', '金額'];
  static const _typeNames = ['交易類別', '交易類型', '交易別', '交易種類', '類別', '交易項目', '交易名稱'];
  static const _placeNames = ['交易場所', '交易地點', '場所', '地點', '特約機構', '門市', '商店', '業者'];

  /// Money spent is negative; 加值 and refunds are positive, whatever sign the page prints.
  List<BankRow> rows(Tables tables) {
    final out = <BankRow>[];
    final seen = <String, int>{};
    List<String>? carried;
    for (final table in tables) {
      List<String> header;
      Iterable<List<String>> lines;
      final start = table.indexWhere(
        (r) => BankParse.column(r, _dateNames) != null && BankParse.column(r, _amountNames) != null,
      );
      if (start >= 0) {
        header = table[start];
        lines = table.skip(start + 1);
        carried = header;
      } else if (carried != null && table.isNotEmpty && table.first.length == carried.length) {
        // Later pages may come without the header row.
        header = carried;
        lines = table;
      } else {
        continue;
      }
      final dateColumn = BankParse.column(header, _dateNames)!;
      final amountColumn = BankParse.column(header, _amountNames)!;
      final typeColumn = BankParse.column(header, _typeNames);
      final placeColumn = BankParse.column(header, _placeNames);
      for (final cells in lines) {
        String cell(int? i) => i == null || i >= cells.length ? '' : _squash(cells[i]);
        final day = BankParse.dayKey(cell(dateColumn));
        final size = BankParse.minor(cell(amountColumn));
        if (day == null || size == null || size <= 0) continue;
        // Without a type column the whole line says what it was.
        final type = typeColumn == null
            ? ['加值', '退', '取消', '沖正'].where((w) => cells.any((c) => c.contains(w))).join()
            : cell(typeColumn);
        final topUp = type.contains('加值') && !type.contains('取消');
        final back = !type.contains('加值') && ['退', '取消', '沖正'].any(type.contains);
        final amount = topUp || back ? size : -size;
        var summary = [type, cell(placeColumn)].where((s) => s.isNotEmpty).join(' ');
        if (summary.isEmpty) summary = '交易';
        final time = BankParse.clock(cell(dateColumn)) ?? BankParse.clock(cell(BankParse.column(header, ['時間'])));
        final base = '$day|${time ?? ''}|$amount|$summary';
        final occurrence = seen[base] ?? 0;
        seen[base] = occurrence + 1;
        final balance = cell(BankParse.column(header, ['餘額', '卡片餘額', '交易後餘額']));
        out.add(
          BankRow(
            id: 'card-$name-${BankParse.hash('$base|$occurrence')}',
            dayKey: day,
            amountMinor: amount,
            summary: summary,
            time: time,
            balance: balance.isEmpty ? null : balance,
          ),
        );
      }
    }
    return out;
  }
}

/// Adds another page of a result; balances tell equal payments on different pages apart.
List<BankRow> mergeBankRows(List<BankRow> old, List<BankRow> fresh) {
  final out = old.toList(), unmatched = old.toList();
  bool alike(BankRow a, BankRow b) =>
      a.dayKey == b.dayKey && a.time == b.time && a.amountMinor == b.amountMinor && a.summary == b.summary;
  for (final row in fresh) {
    var n = out.where((r) => alike(r, row)).length;
    final i = unmatched.indexWhere((r) => alike(r, row) && r.balance == row.balance);
    if (i >= 0) {
      unmatched.removeAt(i);
      continue;
    }
    final copy = BankRow.fromJson(row.toJson());
    final prefix = row.id.split('-').take(2).join('-');
    final base = '${row.dayKey}|${row.time ?? ''}|${row.amountMinor}|${row.summary}';
    copy.id = '$prefix-${BankParse.hash('$base|$n')}';
    while (out.any((r) => r.id == copy.id)) {
      n++;
      copy.id = '$prefix-${BankParse.hash('$base|$n')}';
    }
    out.add(copy);
  }
  return out;
}

/// Statement rows of a user-added bank, under its own ids.
List<BankRow> customBankRows(CustomBank bank, Tables tables) => [
  for (final row in BankParse.huaNan(tables))
    BankRow(
      id: row.id.replaceAll('bank-hncb-', 'bank-${bank.id}-'),
      dayKey: row.dayKey,
      amountMinor: row.amountMinor,
      summary: row.summary,
      time: row.time,
      isCardRecord: row.isCardRecord,
    ),
];

extension CustomBankRules on CustomBank {
  /// The site's own domain; null unless the address is https with a host name.
  String? get domain {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
    final labels = uri.host.toLowerCase().split('.').where((l) => l.isNotEmpty).toList();
    if (labels.length < 2 || !RegExp(r'[a-z]').hasMatch(labels.last)) return null;
    // Country addresses such as com.tw keep one label more.
    final shared =
        labels.length >= 3 &&
        labels.last.length == 2 &&
        const ['com', 'net', 'org', 'gov', 'edu', 'co', 'idv', 'ne', 'or'].contains(labels[labels.length - 2]);
    return labels.sublist(labels.length - (shared ? 3 : 2)).join('.');
  }

  /// The saved login is only written into pages of this site.
  bool owns(String host) {
    final d = domain;
    if (d == null) return false;
    final h = host.toLowerCase();
    return h == d || h.endsWith('.$d');
  }

  /// Only links that look things up are replayed; anything that could move money never is.
  static bool isSafeStep(String label) {
    final text = label.replaceAll(_space, '');
    if (text.isEmpty || text.length > 16 || RegExp(r'[0-9]{4}').hasMatch(text)) return false;
    const never = [
      '轉帳',
      '轉出',
      '匯款',
      '繳',
      '付款',
      '支付',
      '申購',
      '贖回',
      '買',
      '賣',
      '約定',
      '確認',
      '確定',
      '同意',
      '送出',
      '刪除',
      '變更',
      '修改',
      '設定',
      '申請',
      '掛失',
      '提款',
      '換匯',
      '結購',
      '結售',
    ];
    const look = ['查詢', '明細', '帳戶', '帳務', '存款', '交易紀錄', '總覽'];
    return !never.any(text.contains) && look.any(text.contains);
  }
}

/// Every invoice anywhere inside one of the platform's JSON responses.
List<EInvoice> parseInvoices(String json) {
  final Object? root;
  try {
    root = jsonDecode(json);
  } on FormatException {
    return [];
  }
  final found = <EInvoice>[];
  final seen = <String>{};
  void walk(Object? value, int depth) {
    if (depth >= 8) return;
    if (value is List) {
      for (final v in value) {
        walk(v, depth + 1);
      }
    } else if (value is Map) {
      final invoice = _invoice(value);
      if (invoice != null) {
        if (seen.add(invoice.number)) found.add(invoice);
      } else {
        for (final v in value.values) {
          walk(v, depth + 1);
        }
      }
    }
  }

  walk(root, 0);
  return found;
}

EInvoice? _invoice(Map<dynamic, dynamic> item) {
  String text(List<String> keys) {
    for (final k in keys) {
      final v = item[k];
      if (v is String && v.isNotEmpty) return v.trim();
      if (v is num) return '$v';
    }
    return '';
  }

  final number = text(['invoiceNumber', 'invNum']);
  if (text(['invoiceStatus', 'invStatus', 'invoiceStatusDesc']).contains('作廢')) return null;
  final amount = double.tryParse(text(['totalAmount', 'amount', 'invAmount']).replaceAll(',', ''));
  final day = _invoiceDay(item['invoiceDate'] ?? item['invDate']);
  if (number.length < 8 || amount == null || amount <= 0 || amount >= 1000000000 || day == null) return null;
  return EInvoice(number: number, amount: amount.round(), dayKey: day, merchant: text(['sellerName', 'merchantName']));
}

/// "2026/12/01", "20261201", ISO text, milliseconds, or a ROC `{year, month, date}` object.
String? _invoiceDay(Object? value) {
  String? key(int y, int m, int d) {
    final year = y < 1911 ? y + 1911 : y;
    final text = '${year.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
    return CivilDate.tryParse(text)?.toString();
  }

  if (value is Map) {
    final y = value['year'], m = value['month'], d = value['date'] ?? value['day'];
    return y is num && m is num && d is num ? key(y.toInt(), m.toInt(), d.toInt()) : null;
  }
  if (value is num && value > 100000000000) {
    final t = DateTime.fromMillisecondsSinceEpoch(value.toInt(), isUtc: true).add(const Duration(hours: 8));
    return key(t.year, t.month, t.day);
  }
  final text = value is String
      ? value
      : value is num
      ? '$value'
      : null;
  if (text == null) return null;
  final parts = RegExp(r'\d+').allMatches(text).take(3).map((m) => int.tryParse(m[0]!)).nonNulls.toList();
  if (parts.length == 3) return key(parts[0], parts[1], parts[2]);
  final digits = RegExp(r'^\d+').firstMatch(text)?[0];
  if (digits == null || digits.length != 8) return null;
  final all = int.parse(digits);
  return key(all ~/ 10000, all ~/ 100 % 100, all % 100);
}
