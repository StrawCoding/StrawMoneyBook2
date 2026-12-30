part of '../ledger_book.dart';

class ImportReport {
  int ledgers = 0, accounts = 0, categories = 0, transactions = 0, skipped = 0, loans = 0, holdings = 0, budgets = 0;
  int jars = 0, subscriptions = 0, claims = 0, droppedClaimLines = 0;

  String get summary {
    final extras = [
      ('分類', categories),
      ('借貸', loans),
      ('證券', holdings),
      ('預算', budgets),
      ('存錢筒', jars),
      ('訂閱', subscriptions),
      ('請款單', claims),
    ].where((e) => e.$2 > 0).map((e) => '、${e.$1} ${e.$2}').join();
    return '帳本 $ledgers、帳戶 $accounts、交易 $transactions$extras'
        '${skipped > 0 ? '，略過 $skipped' : ''}'
        '${droppedClaimLines > 0 ? '，請款單中 $droppedClaimLines 筆金額為 0 的明細未匯入' : ''}';
  }
}

/// "yyyy-MM-dd HH:mm..." is taken literally; ISO timestamps with a zone are converted to local time
/// ([utcOffset] overrides the device's zone).
(String?, String?) localDayTime(String raw, {Duration? utcOffset}) {
  final text = raw.replaceAll('/', '-');
  final zoned = text.endsWith('Z') || (text.length > 19 && text.substring(19).contains(RegExp('[+-]')));
  if (zoned) {
    var date = DateTime.tryParse(text);
    if (date != null) {
      date = utcOffset == null ? date.toLocal() : date.toUtc().add(utcOffset);
      return (
        CivilDate.fromDateTime(date).toString(),
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}',
      );
    }
  }
  final day = text.length < 10 ? text : text.substring(0, 10);
  if (CivilDate.tryParse(day) == null) return (null, null);
  if (text.length < 16) return (day, null);
  final rest = text.substring(11, 16);
  return (day, rest.contains(':') ? rest : null);
}

extension CsvTransfer on LedgerBook {
  String exportCSV(String ledgerId, {CivilDate? from, CivilDate? to}) {
    final ledgerName = ledger(ledgerId)?.name ?? '';
    final accountById = {for (final a in accounts) a.id: a};
    final categoryById = {for (final c in categories) c.id: c};
    final running = {for (final a in accounts) a.id: a.openingMinor};
    final lines = [SmbCsv.headers.join(',')];
    final ordered =
        [
          for (var i = 0; i < transactions.length; i++)
            if (transactions[i].ledgerId == ledgerId) (i, transactions[i]),
        ]..sort((a, b) {
          var c = a.$2.dayKey.compareTo(b.$2.dayKey);
          if (c == 0) c = (a.$2.time ?? '').compareTo(b.$2.time ?? '');
          return c != 0 ? c : a.$1.compareTo(b.$1);
        });
    String major(int minor) {
      final m = minor.abs();
      return '${minor < 0 ? '-' : ''}${m ~/ 100}${m % 100 == 0 ? '' : '.${(m % 100).toString().padLeft(2, '0')}'}';
    }

    for (final (_, tx) in ordered) {
      // A transfer is written as SMB's two legs: out (negative) then in (positive).
      var legs = [(tx.accountId, tx.amountMinor)];
      final peer = tx.peerAccountId;
      if (tx.kind == TransactionKind.transfer && peer != null) {
        legs = [(tx.accountId, -tx.amountMinor), (peer, tx.peerAmountMinor ?? tx.amountMinor)];
      }
      // Balances run over everything; only the chosen days are written.
      final day = CivilDate.tryParse(tx.dayKey);
      final wanted =
          day == null || ((from == null || day.compareTo(from) >= 0) && (to == null || day.compareTo(to) <= 0));
      for (final (accountId, amount) in legs) {
        running[accountId] = satAdd(running[accountId] ?? 0, amount);
        if (!wanted) continue;
        final category = categoryById[tx.categoryId];
        final type = const {
          TransactionKind.expense: '支出',
          TransactionKind.income: '收入',
          TransactionKind.transfer: '轉帳',
          TransactionKind.adjust: '調整',
        }[tx.kind]!;
        final currency = accountById[accountId]?.currencyCode ?? LedgerBook.baseCurrency;
        final rate = currency == LedgerBook.baseCurrency ? '1' : (tx.rate ?? rateOf(currency))?.toString() ?? '';
        final group = category?.group;
        lines.add(
          [
            type,
            '${tx.dayKey} ${tx.time ?? '00:00'}',
            accountById[accountId]?.name ?? '',
            ledgerName,
            currency,
            major(amount),
            major(running[accountId] ?? 0),
            group ?? category?.name ?? '',
            group == null ? '' : category?.name ?? '',
            AddonNote.strip(tx.note),
            AddonNote.summary(tx.note),
            '',
            '',
            '',
            rate,
          ].map(SmbCsv.escape).join(','),
        );
      }
    }
    return lines.join('\n');
  }

  Uint8List exportXLSX(String ledgerId, {CivilDate? from, CivilDate? to}) =>
      Xlsx.workbook(SmbCsv.parse(exportCSV(ledgerId, from: from, to: to)));

  /// Imports SMB-format CSV into one ledger. Missing accounts and categories are created by name.
  ImportReport importCSV(String text, String ledgerId) => atomic((b) => b._importCSV(text, ledgerId));

  ImportReport _importCSV(String text, String ledgerId) {
    _requireLedger(ledgerId);
    final rows = SmbCsv.parse(text);
    if (rows.length < 2) throw CoreError('CSV 至少需要標題與一筆資料');
    final header = [for (final h in rows.first) h.trim()];
    if (header.contains('group_name') || header.contains('amount_minor')) {
      return _importRawCSV(header, rows.sublist(1), ledgerId);
    }
    for (final required in const ['類型', '記帳時間', '交易帳戶', '交易金額']) {
      if (!header.contains(required)) throw CoreError('CSV 缺少欄位：$required');
    }
    final report = ImportReport();
    ({String account, int amount, String day, String? time, String note})? pendingOut;

    String account(String name, String currency, double? rate) {
      final found = accounts.where((a) => a.ledgerId == ledgerId && a.name == name && a.deleted != true).firstOrNull;
      if (found != null) return found.id;
      report.accounts++;
      final added = addAccount(ledgerId, name);
      if (currency.length == 3 && currency != LedgerBook.baseCurrency) {
        this.account(added.id)!.currency = currency;
        if (rate != null && rateOf(currency) == null) {
          try {
            setRate(currency, rate);
          } on CoreError {
            // An unusable rate leaves the currency without one.
          }
        }
      }
      return added.id;
    }

    for (final row in rows.skip(1)) {
      String value(String name) {
        final i = header.indexOf(name);
        return i < 0 || i >= row.length ? '' : row[i].trim();
      }

      final type = value('類型');
      final (day, time) = localDayTime(value('記帳時間'));
      final accountName = value('交易帳戶');
      final major = double.tryParse(value('交易金額').replaceAll(',', ''));
      final minor = major == null || !major.isFinite || major.abs() > LedgerBook.maxAmountMinor / 100
          ? 0
          : jsRound(major * 100).toInt();
      if (minor == 0 || day == null || accountName.isEmpty || !const ['支出', '收入', '轉帳', '調整'].contains(type)) {
        report.skipped++;
        continue;
      }
      final currency = value(SmbCsv.headers[4]).toUpperCase();
      var rate = double.tryParse(value(SmbCsv.headers.last));
      if (rate != null && !(rate > 0 && rate.isFinite)) rate = null;
      final accountId = account(accountName, currency, rate);
      final note = value('備註');
      var categoryId = '';
      if (type == '支出' || type == '收入') {
        final primary = value('一級分類'), secondary = value('二級分類');
        final name = secondary.isNotEmpty ? secondary : (primary.isEmpty ? '其他' : primary);
        final kind = type == '收入' ? CategoryKind.income : CategoryKind.expense;
        final found = categories
            .where((c) => c.ledgerId == ledgerId && c.name == name && c.kind == kind && c.deleted != true)
            .firstOrNull;
        if (found != null) {
          categoryId = found.id;
        } else {
          final added = addCategory(ledgerId, name, kind);
          categoryId = added.id;
          if (secondary.isNotEmpty) category(added.id)!.group = primary;
        }
      }
      if (type == '轉帳') {
        final out = pendingOut;
        if (minor < 0) {
          if (out != null) report.skipped++;
          pendingOut = (account: accountId, amount: -minor, day: day, time: time, note: note);
        } else if (out != null && out.account != accountId) {
          transactions.add(
            Transaction(
              id: newId(),
              ledgerId: ledgerId,
              accountId: out.account,
              kind: TransactionKind.transfer,
              amountMinor: minor,
              dayKey: out.day,
              note: out.note,
              time: out.time,
              peerAccountId: accountId,
            ),
          );
          if (out.amount != minor) {
            // Fee or rounding stays on the source account.
            transactions.add(
              Transaction(
                id: newId(),
                ledgerId: ledgerId,
                accountId: out.account,
                kind: TransactionKind.adjust,
                amountMinor: minor - out.amount,
                dayKey: out.day,
                note: '轉帳手續費',
              ),
            );
          }
          pendingOut = null;
          report.transactions++;
        } else {
          report.skipped++;
        }
        continue;
      }
      final kind = switch (type) {
        '支出' => TransactionKind.expense,
        '收入' => TransactionKind.income,
        _ => TransactionKind.adjust,
      };
      transactions.add(
        Transaction(
          id: newId(),
          ledgerId: ledgerId,
          accountId: accountId,
          categoryId: categoryId,
          kind: kind,
          amountMinor: minor,
          dayKey: day,
          note: note,
          time: time,
          rate: currency.length == 3 && currency != LedgerBook.baseCurrency ? rate : null,
        ),
      );
      report.transactions++;
    }
    if (pendingOut != null) report.skipped++;
    return report;
  }

  /// SMB `import.service.js`: the raw account, category and transaction CSV files.
  ImportReport _importRawCSV(List<String> header, List<List<String>> rows, String ledgerId) {
    final report = ImportReport();
    for (final row in rows) {
      String value(String name) {
        final i = header.indexOf(name);
        return i < 0 || i >= row.length ? '' : row[i].trim();
      }

      bool no(String t) => const ['0', 'false', 'no'].contains(t.toLowerCase());
      if (header.contains('amount_minor')) {
        final kind = switch (value('type')) {
          'expense' => TransactionKind.expense,
          'income' => TransactionKind.income,
          _ => null,
        };
        final (day, time) = localDayTime(value('occurred_at'));
        final minor = int.tryParse(value('amount_minor'));
        if (kind == null || day == null || minor == null || minor == 0) {
          report.skipped++;
          continue;
        }
        try {
          atomic(
            (b) => b.saveTransaction(
              ledgerId: ledgerId,
              kind: kind,
              accountId: value('account_id'),
              categoryId: value('category_id'),
              amountMajor: minor.abs() / 100,
              dayKey: day,
              extras: TransactionExtras(time: time, note: value('note')),
            ),
          );
          report.transactions++;
        } on CoreError {
          report.skipped++;
        }
        continue;
      }
      final group = value('group_name');
      final name = value('name').isEmpty ? value('account_name') + value('category_name') : value('name');
      if (group.isEmpty || name.isEmpty) {
        report.skipped++;
        continue;
      }
      if (header.contains('account_kind') || header.contains('opening_balance_minor')) {
        if (accounts.any((a) => a.ledgerId == ledgerId && a.name == name && a.deleted != true)) {
          report.skipped++;
          continue;
        }
        final currency = value('currency_code').toUpperCase();
        final added = addAccount(ledgerId, name, openingMinor: int.tryParse(value('opening_balance_minor')) ?? 0);
        added
          ..kind = value('account_kind') == 'credit' ? AccountKind.credit : AccountKind.cash
          ..group = group
          ..includeInAssets = !no(value('include_in_assets'))
          ..includeInGroupStatistics = !no(value('include_in_group_statistics'))
          ..currency = currency.length == 3 && currency != LedgerBook.baseCurrency ? currency : null;
        report.accounts++;
      } else {
        final kind = value('kind') == 'income' ? CategoryKind.income : CategoryKind.expense;
        if (categories.any((c) => c.ledgerId == ledgerId && c.name == name && c.kind == kind && c.deleted != true)) {
          report.skipped++;
          continue;
        }
        addCategory(ledgerId, name, kind).group = group;
        report.categories++;
      }
    }
    return report;
  }
}
