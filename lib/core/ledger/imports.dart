part of '../ledger_book.dart';

/// What an imported line will be booked as: guessed first, then whatever the user changed.
class ImportChoice {
  const ImportChoice(this.categoryId, this.reimbursable);
  final String categoryId;
  final bool reimbursable;
}

/// When a sync ran, "yyyy-MM-dd HH:mm:ss".
String batchStamp([DateTime? date]) => (date ?? DateTime.now()).toString().substring(0, 19);

const _topUpWords = ['加值', '悠遊', '一卡通', 'icash', '愛金卡'];
bool _namesTopUp(String text) => _topUpWords.any(text.toLowerCase().contains);

int? _gap(String a, String b) {
  final x = CivilDate.tryParse(a)?.dayNumber, y = CivilDate.tryParse(b)?.dayNumber;
  return x == null || y == null || (x - y).abs() > 3 ? null : (x - y).abs();
}

class _Line {
  _Line(this.day, this.dayKey, this.amount, this.rowId, this.booked);
  final int day, amount;
  final String dayKey;

  /// A row not booked yet, or the id of the entry already in the book.
  final String? rowId, booked;
}

extension Imports on LedgerBook {
  // ---- import log

  /// Records the entries added after the first [count]. Old records are dropped, revoked ones never.
  void _logImports(int count, String batch) {
    if (transactions.length <= count) return;
    final added = [
      for (final t in transactions.skip(count))
        ImportRecord(id: t.id, ledgerId: t.ledgerId, batch: batch, entry: t.copy()),
    ];
    final ids = {for (final r in added) r.id};
    importLog
      ..removeWhere((r) => ids.contains(r.id))
      ..addAll(added);
    var spare = importLog.where((r) => !r.revoked).length - 1000;
    if (spare > 0) {
      importLog.removeWhere((r) {
        if (spare <= 0 || r.revoked) return false;
        spare--;
        return true;
      });
    }
  }

  /// What sync booked and the user deleted stays out of later syncs.
  void _rememberRemovedImport(Transaction entry) {
    if (!['bank-', 'einvoice-', 'card-'].any(entry.id.startsWith)) return;
    _releasePairs({entry.id});
    final record = importLog.where((r) => r.id == entry.id).firstOrNull;
    if (record != null) {
      record
        ..entry = entry
        ..revoked = true;
    } else {
      importLog.add(
        ImportRecord(id: entry.id, ledgerId: entry.ledgerId, batch: batchStamp(), entry: entry, revoked: true),
      );
    }
  }

  /// Deletes the entries and remembers them, so sync does not book them again.
  void revokeImports(Set<String> ids) => atomic((b) {
    for (final record in b.importLog.where((r) => ids.contains(r.id) && !r.revoked).toList()) {
      final current = b.transaction(record.id);
      if (current != null) {
        record.entry = current.copy();
        b.deleteTransaction(current.id);
      }
      b.importLog.where((r) => r.id == record.id).firstOrNull?.revoked = true;
    }
    b._releasePairs(ids);
  });

  /// Without its transfer, the bank debit it stood for is booked again.
  void _releasePairs(Set<String> transferIds) {
    for (final record in importLog) {
      if (record.pairedWith == null || !transferIds.contains(record.pairedWith)) continue;
      if (account(record.entry.accountId) != null) {
        if (transaction(record.entry.id) == null) transactions.add(record.entry.copy());
        record.revoked = false;
      }
      record.pairedWith = null;
    }
  }

  /// Books revoked entries again.
  void restoreImports(Set<String> ids) => atomic((b) {
    final back = <Transaction>[];
    // A debit its top-up transfer stands for is not booked a second time.
    for (final record in b.importLog) {
      if (!ids.contains(record.id) || !record.revoked || record.pairedWith != null) continue;
      if (b.account(record.entry.accountId) == null) throw CoreError('找不到帳戶');
      if (b.transaction(record.entry.id) == null) {
        final entry = record.entry.copy();
        b.transactions.add(entry);
        back.add(entry);
      }
      record.revoked = false;
    }
    for (final t in back) {
      if (t.kind == TransactionKind.transfer && t.id.startsWith('card-')) b.pairDebit(t);
    }
  });

  // ---- guesses

  /// The guess for each bank row, by row id.
  Map<String, ImportChoice> bankChoices(List<BankRow> rows, String ledgerId, String accountId, {bool learn = true}) {
    final out = learn ? categoryModel(ledgerId, CategoryKind.expense) : null;
    final into = learn ? categoryModel(ledgerId, CategoryKind.income) : null;
    final claimed = learn ? reimbursableModel(ledgerId) : null;
    return {
      for (final row in rows) row.id: _bankChoice(row, ledgerId, accountId, row.amountMinor < 0 ? out : into, claimed),
    };
  }

  ImportChoice _bankChoice(
    BankRow row,
    String ledgerId,
    String accountId,
    CategoryModel? model,
    CategoryModel? claimed,
  ) {
    final spent = row.amountMinor < 0;
    final category =
        importCategory(
          ledgerId,
          spent ? CategoryKind.expense : CategoryKind.income,
          row.amountMinor,
          row.summary,
          row.dayKey,
          row.time,
          accountId: accountId,
          model: model,
        ) ??
        '';
    final claim =
        spent &&
        claimed != null &&
        claimed.saysReimbursable(
          ModelEntry(
            text: row.summary,
            amountMinor: row.amountMinor,
            dayKey: row.dayKey,
            time: row.time,
            accountId: accountId,
            categoryId: category,
          ),
        );
    return ImportChoice(category, claim);
  }

  /// The guess for each invoice, by number; [fallback] where nothing can be told.
  Map<String, ImportChoice> invoiceChoices(
    List<EInvoice> invoices,
    String ledgerId,
    String accountId,
    String fallback, {
    bool learn = true,
  }) {
    final model = learn ? categoryModel(ledgerId, CategoryKind.expense) : null;
    final claimed = learn ? reimbursableModel(ledgerId) : null;
    final out = <String, ImportChoice>{};
    for (final invoice in invoices) {
      final amount = invoice.amount * 100;
      final category =
          importCategory(
            ledgerId,
            CategoryKind.expense,
            amount,
            invoice.merchant,
            invoice.dayKey,
            null,
            accountId: accountId,
            model: model,
          ) ??
          fallback;
      final claim =
          claimed != null &&
          claimed.saysReimbursable(
            ModelEntry(
              text: invoice.merchant,
              amountMinor: amount,
              dayKey: invoice.dayKey,
              accountId: accountId,
              categoryId: category,
            ),
          );
      out[invoice.number] = ImportChoice(category, claim);
    }
    return out;
  }

  // ---- invoices

  bool hasInvoice(String number) {
    final id = 'einvoice-$number';
    // The log is synced between devices; `importedInvoices` is not.
    return importedInvoices.contains(number) || transaction(id) != null || importLog.any((r) => r.id == id);
  }

  /// Books the invoices as expenses; a number already imported is skipped.
  ({int imported, int skipped}) importInvoices(
    List<EInvoice> invoices,
    String ledgerId,
    String accountId,
    String categoryId, {
    String? batch,
    bool learn = true,
    Map<String, ImportChoice> choices = const {},
  }) {
    if (accounts.any((a) => a.id == accountId && (a.archived == true || a.deleted == true))) {
      throw CoreError('帳戶已封存或刪除，請重新對應帳戶');
    }
    final guessed = invoiceChoices(invoices, ledgerId, accountId, categoryId, learn: learn);
    final count = transactions.length;
    return atomic((b) {
      var imported = 0, skipped = 0;
      for (final invoice in invoices) {
        if (b.hasInvoice(invoice.number)) {
          skipped++;
          continue;
        }
        final choice = choices[invoice.number] ?? guessed[invoice.number] ?? ImportChoice(categoryId, false);
        b.saveTransaction(
          id: 'einvoice-${invoice.number}',
          ledgerId: ledgerId,
          kind: TransactionKind.expense,
          accountId: accountId,
          categoryId: choice.categoryId,
          amountMajor: invoice.amount.toDouble(),
          dayKey: invoice.dayKey,
          extras: TransactionExtras(note: invoice.merchant, isReimbursable: choice.reimbursable),
          allowNoCategory: true,
        );
        b.importedInvoices.add(invoice.number);
        imported++;
      }
      b._logImports(count, batch ?? batchStamp());
      return (imported: imported, skipped: skipped);
    });
  }

  /// Whether the other source already booked a payment of this size around that day. Only a hint.
  bool mayBeBooked(int amountMinor, String dayKey, String prefix) {
    final day = CivilDate.tryParse(dayKey)?.dayNumber;
    if (day == null) return false;
    return transactions.any((t) {
      if (t.kind != TransactionKind.expense || !t.id.startsWith(prefix) || t.amountMinor.abs() != amountMinor.abs()) {
        return false;
      }
      final other = CivilDate.tryParse(t.dayKey)?.dayNumber;
      return other != null && (other - day).abs() <= 3;
    });
  }

  Set<String> doubtfulInvoices(List<EInvoice> invoices) => {
    for (final i in invoices)
      if (['bank-', 'card-'].any((p) => mayBeBooked(i.amount * 100, i.dayKey, p))) i.number,
  };

  Set<String> doubtfulRows(List<BankRow> rows) => {
    for (final r in rows)
      if (r.amountMinor < 0 && mayBeBooked(r.amountMinor, r.dayKey, 'einvoice-')) r.id,
  };

  // ---- bank rows

  /// Imported bank spending out of [accountId] that could be the source side of a top-up.
  List<({Transaction tx, int gap})> _debits(String accountId, int amount, String dayKey) => [
    for (final t in transactions)
      if (t.kind == TransactionKind.expense &&
          t.accountId == accountId &&
          t.id.startsWith('bank-') &&
          t.amountMinor.abs() == amount.abs() &&
          _gap(t.dayKey, dayKey) != null)
        (tx: t, gap: _gap(t.dayKey, dayKey)!),
  ];

  Transaction? _nearestTopUpDebit(String accountId, int amount, String dayKey) {
    final found = _debits(
      accountId,
      amount,
      dayKey,
    ).where((d) => _namesTopUp(d.tx.note) && _replaceable(d.tx)).toList();
    if (found.isEmpty) return null;
    return found.reduce((a, b) => b.gap < a.gap ? b : a).tx;
  }

  bool _replaceable(Transaction t) => !isManaged(t.id) && !transactions.any((x) => x.refundSourceId == t.id);

  List<Transaction> get _freeTopUps {
    final used = {for (final r in importLog) ?r.pairedWith};
    return transactions
        .where((t) => t.kind == TransactionKind.transfer && t.id.startsWith('card-') && !used.contains(t.id))
        .toList();
  }

  /// Bank debits a card top-up transfer already stands for: bank row id → transfer id.
  Map<String, String> _topUpPairs(List<BankRow> rows, String accountId) {
    final free = _freeTopUps.where((t) => t.accountId == accountId).toList();
    final gone = {
      for (final r in importLog)
        if (r.revoked) r.id,
    };
    final entries = {for (final t in transactions) t.id};
    final doubled = _cardDoubles(rows, accountId).doubled;
    final candidates = <(int, String, String)>[];
    for (final row in rows) {
      if (row.amountMinor >= 0 ||
          !row.id.startsWith('bank-') ||
          !_namesTopUp(row.summary) ||
          doubled.contains(row.id)) {
        continue;
      }
      final id = '${row.id}-$accountId';
      if (entries.contains(id) || gone.contains(id)) continue;
      for (final t in free.where((t) => t.amountMinor.abs() == row.amountMinor.abs())) {
        final gap = _gap(t.dayKey, row.dayKey);
        if (gap != null) candidates.add((gap, row.id, t.id));
      }
    }
    candidates.sort((a, b) {
      var c = a.$1.compareTo(b.$1);
      if (c == 0) c = a.$2.compareTo(b.$2);
      return c != 0 ? c : a.$3.compareTo(b.$3);
    });
    final pairs = <String, String>{};
    final taken = <String>{};
    for (final (_, row, transfer) in candidates) {
      if (pairs.containsKey(row) || taken.contains(transfer)) continue;
      pairs[row] = transfer;
      taken.add(transfer);
    }
    return pairs;
  }

  /// Lines that may be one side of a top-up without saying so: left for the user to decide.
  Set<String> doubtfulTopUps(List<BankRow> rows, String accountId) => {
    for (final row in rows)
      if (row.isTopUp && row.transferFrom != null
          ? _debits(
              row.transferFrom!,
              row.amountMinor,
              row.dayKey,
            ).any((d) => !_namesTopUp(d.tx.note) || !_replaceable(d.tx))
          : row.id.startsWith('bank-') &&
                row.amountMinor < 0 &&
                !_namesTopUp(row.summary) &&
                _freeTopUps.any(
                  (t) =>
                      t.accountId == accountId &&
                      t.amountMinor.abs() == row.amountMinor.abs() &&
                      _gap(t.dayKey, row.dayKey) != null,
                ))
        row.id,
  };

  /// Replaces the imported bank expense that paid for [transfer], when there is one.
  void pairDebit(Transaction transfer) {
    final debit = _nearestTopUpDebit(transfer.accountId, transfer.amountMinor, transfer.dayKey);
    if (debit == null) return;
    try {
      deleteTransaction(debit.id);
    } on CoreError {
      return;
    }
    _keepPair(debit, transfer.id, batchStamp());
  }

  /// Keeps a paired debit out for good.
  void _keepPair(Transaction bankEntry, String transferId, String batch) {
    importLog
      ..removeWhere((r) => r.id == bankEntry.id)
      ..add(
        ImportRecord(
          id: bankEntry.id,
          ledgerId: bankEntry.ledgerId,
          batch: batch,
          entry: bankEntry,
          revoked: true,
          pairedWith: transferId,
        ),
      );
  }

  /// A debit card payment shows twice or three times: 簽帳扣, the account page's card record and the
  /// card statement. Returns the rows that must not be booked again and entries to redate.
  ({Set<String> doubled, Map<String, String> redated}) _cardDoubles(List<BankRow> rows, String accountId) {
    final booked = {for (final t in transactions) t.id};
    final advances = <_Line>[], records = <_Line>[], statement = <_Line>[];
    final listed = <String>{};
    for (final row in rows.where((r) => r.amountMinor < 0)) {
      final day = CivilDate.tryParse(row.dayKey)?.dayNumber;
      if (day == null) continue;
      final id = '${row.id}-$accountId';
      listed.add(id);
      final known = booked.contains(id);
      final line = _Line(day, row.dayKey, row.amountMinor, known ? null : row.id, known ? id : null);
      if (row.summary.contains('簽帳扣')) {
        advances.add(line);
      } else if (row.summary.startsWith('刷卡')) {
        statement.add(line);
      } else if (row.isCardRecord == true) {
        records.add(line);
      }
    }
    // Imported earlier and no longer on the page, or deleted since.
    final removed = [
      for (final r in importLog)
        if (r.revoked) r.entry,
    ];
    for (final t in [...transactions, ...removed]) {
      if (t.accountId != accountId || !t.id.startsWith('bank-') || listed.contains(t.id)) continue;
      final day = CivilDate.tryParse(t.dayKey)?.dayNumber;
      if (t.amountMinor >= 0 || day == null) continue;
      final line = _Line(day, t.dayKey, t.amountMinor, null, t.id);
      if (t.note.contains('簽帳扣')) {
        advances.add(line);
      } else if (t.note.startsWith('刷卡')) {
        statement.add(line);
      } else if (BankParse.isCardText(t.note)) {
        records.add(line);
      }
    }
    final doubled = <String>{};
    final redated = <String, String>{};

    /// One to one, nearest days first. Returns the later lines that found no purchase.
    List<_Line> pair(List<_Line> purchases, List<_Line> later, int from, int to, {bool laterWins = false}) {
      final candidates = <(int, int, int)>[];
      for (var r = 0; r < later.length; r++) {
        for (var p = 0; p < purchases.length; p++) {
          final d = later[r].day - purchases[p].day;
          if (purchases[p].amount == later[r].amount && d >= from && d <= to) candidates.add((d.abs(), p, r));
        }
      }
      candidates.sort((a, b) {
        var c = a.$1.compareTo(b.$1);
        if (c == 0) c = a.$3.compareTo(b.$3);
        return c != 0 ? c : a.$2.compareTo(b.$2);
      });
      final usedPurchases = <int>{}, usedRecords = <int>{};
      for (final (_, p, r) in candidates) {
        if (usedPurchases.contains(p) || usedRecords.contains(r)) continue;
        usedPurchases.add(p);
        usedRecords.add(r);
        final purchase = purchases[p], record = later[r];
        // Whichever is not booked yet is left out; of two new lines, the one that loses.
        final drop = laterWins ? [purchase.rowId, record.rowId] : [record.rowId, purchase.rowId];
        final id = drop.nonNulls.firstOrNull;
        if (id != null) doubled.add(id);
        // The statement's 消費日 also corrects an entry booked from the account page.
        if (laterWins && purchase.booked != null && record.dayKey != purchase.dayKey) {
          redated[purchase.booked!] = record.dayKey;
        }
      }
      return [
        for (var i = 0; i < later.length; i++)
          if (!usedRecords.contains(i)) later[i],
      ];
    }

    final unadvanced = pair(advances, records, -5, 14);
    // The statement wins: its 消費日 is the day of the swipe.
    pair([...advances, ...unadvanced], statement, -14, 14, laterWins: true);
    return (doubled: doubled, redated: redated);
  }

  /// Moves entries booked from the account page to the day the card statement gives.
  void redateCardEntries(List<BankRow> rows, String accountId) {
    _cardDoubles(rows, accountId).redated.forEach((id, day) {
      final i = transactions.indexWhere((t) => t.id == id);
      if (i >= 0) transactions[i].dayKey = day;
    });
  }

  /// The rows not in the account yet: neither imported before nor matched by an entry of the same
  /// day and amount (each entry accounts for one row).
  List<BankRow> newBankRows(List<BankRow> rows, String accountId) {
    final ids = {for (final t in transactions) t.id};
    final have = <String, int>{}, across = <String, int>{}, own = <String, int>{};
    void bump(Map<String, int> m, String k) => m[k] = (m[k] ?? 0) + 1;
    final removed = [
      for (final r in importLog)
        if (r.revoked && !ids.contains(r.id)) r.entry,
    ];
    for (final t in [...transactions, ...removed]) {
      if (!t.id.startsWith('bank-') || !t.id.endsWith('-$accountId')) continue;
      final signed = t.kind == TransactionKind.transfer && t.accountId == accountId ? -t.amountMinor : t.amountMinor;
      bump(own, '${t.dayKey}|$signed');
    }
    for (final t in transactions) {
      final int signed;
      if (t.kind == TransactionKind.transfer) {
        if (t.accountId == accountId) {
          signed = -t.amountMinor;
        } else if (t.peerAccountId == accountId) {
          signed = t.peerAmountMinor ?? t.amountMinor;
        } else {
          continue;
        }
      } else {
        if (t.accountId != accountId) continue;
        signed = t.amountMinor;
      }
      // A bank entry that became a transfer also stands for the other account's line.
      final otherSide = t.kind == TransactionKind.transfer && t.id.startsWith('bank-') && !t.id.endsWith('-$accountId');
      if (otherSide) {
        bump(across, '${t.dayKey}|$signed');
      } else if (!t.id.startsWith('bank-') && !t.id.startsWith('card-')) {
        bump(have, '${t.dayKey}|$signed');
      }
    }
    across.forEach((key, count) => have[key] = (have[key] ?? 0) + max(0, count - (own[key] ?? 0)));
    final revoked = [
      for (final r in importLog)
        if (r.revoked) r.id,
    ];
    final doubled = {..._cardDoubles(rows, accountId).doubled, ..._topUpPairs(rows, accountId).keys};
    final listed = <String>{};
    return rows.where((row) {
      if (!listed.add(row.id) || doubled.contains(row.id)) return false;
      // Taken back by the user: stays out, whichever account it was in.
      if (revoked.any((id) => id.startsWith('${row.id}-'))) return false;
      if (ids.contains('${row.id}-$accountId')) return false;
      final key = '${row.dayKey}|${row.amountMinor}';
      final count = have[key] ?? 0;
      if (count <= 0) return true;
      have[key] = count - 1;
      return false;
    }).toList();
  }

  /// Books the new rows as income or expense. Returns how many were added.
  int importBankRows(
    List<BankRow> rows,
    String ledgerId,
    String accountId, {
    String? batch,
    bool learn = true,
    Map<String, ImportChoice> choices = const {},
    Set<String> skip = const {},
  }) {
    final a = accounts.where((a) => a.id == accountId && a.ledgerId == ledgerId).firstOrNull;
    if (a == null) throw CoreError('找不到帳戶');
    if (a.archived == true || a.deleted == true) throw CoreError('帳戶已封存或刪除，請重新對應帳戶');
    if (a.currencyCode != LedgerBook.baseCurrency) throw CoreError('銀行明細只能匯入台幣帳戶');
    final stamp = batch ?? batchStamp();
    return atomic((b) => b._importBankRows(rows, ledgerId, accountId, stamp, learn, choices, skip));
  }

  int _importBankRows(
    List<BankRow> rows,
    String ledgerId,
    String accountId,
    String batch,
    bool learn,
    Map<String, ImportChoice> choices,
    Set<String> skip,
  ) {
    redateCardEntries(rows, accountId);
    _topUpPairs(rows, accountId).forEach((rowId, transferId) {
      final row = rows.where((r) => r.id == rowId).firstOrNull;
      if (row == null || importLog.any((r) => r.id == '$rowId-$accountId')) return;
      _keepPair(
        Transaction(
          id: '$rowId-$accountId',
          ledgerId: ledgerId,
          accountId: accountId,
          kind: TransactionKind.expense,
          amountMinor: row.amountMinor,
          dayKey: row.dayKey,
          note: row.summary,
          time: row.time,
        ),
        transferId,
        batch,
      );
    });
    final fresh = newBankRows(rows, accountId);
    var before = transactions.length;
    final paired = <(Transaction, String)>[];
    // Guessed once, before this batch adds its own entries to the book.
    final guessed = bankChoices(fresh, ledgerId, accountId, learn: learn);
    for (final row in fresh) {
      if (skip.contains(row.id)) continue;
      final choice = choices[row.id] ?? guessed[row.id] ?? const ImportChoice('', false);
      var entry = Transaction(
        id: '${row.id}-$accountId',
        ledgerId: ledgerId,
        accountId: accountId,
        categoryId: choice.categoryId,
        kind: row.amountMinor < 0 ? TransactionKind.expense : TransactionKind.income,
        amountMinor: row.amountMinor,
        dayKey: row.dayKey,
        note: row.summary,
        time: row.time,
        isReimbursable: choice.reimbursable && row.amountMinor < 0 ? true : null,
      );
      Transaction? debit;
      if (row.isTopUp) {
        // A top-up is never income: without a usable source account it is left out.
        final source = row.transferFrom;
        if (source == null ||
            source == accountId ||
            !accounts.any(
              (a) =>
                  a.id == source &&
                  a.ledgerId == ledgerId &&
                  a.deleted != true &&
                  a.archived != true &&
                  a.currencyCode == LedgerBook.baseCurrency,
            )) {
          continue;
        }
        debit = _nearestTopUpDebit(source, row.amountMinor, row.dayKey);
        entry = Transaction(
          id: entry.id,
          ledgerId: ledgerId,
          accountId: source,
          kind: TransactionKind.transfer,
          amountMinor: row.amountMinor,
          dayKey: row.dayKey,
          note: row.summary,
          time: row.time,
          peerAccountId: accountId,
        );
      }
      // The bank side was booked first as spending: the transfer replaces it.
      if (debit != null) {
        final expense = debit.copy();
        deleteTransaction(debit.id);
        paired.add((expense, entry.id));
        before--;
      }
      transactions.add(entry);
    }
    final added = transactions.length - before;
    _logImports(before, batch);
    for (final (expense, transferId) in paired) {
      _keepPair(expense, transferId, batch);
    }
    return added;
  }
}
