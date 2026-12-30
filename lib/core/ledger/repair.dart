part of '../ledger_book.dart';

class BalanceChange {
  const BalanceChange(this.name, this.before, this.after);
  final String name;

  /// null for a new account.
  final int? before;
  final int after;
}

/// What a repair import put back.
class RepairReport {
  /// Records that were missing, by sync kind ("tx", "account", ...).
  final added = <String, int>{};

  /// Existing records that had empty fields filled in.
  int filled = 0;

  /// Accounts whose balance the repair would change.
  final balances = <BalanceChange>[];

  /// Entries the repair would add, newest first.
  List<Transaction> entries = [];
  bool get isEmpty => added.isEmpty && filled == 0;

  void _compare(LedgerBook before, LedgerBook after) {
    for (final a in after.accounts) {
      final was = before.account(a.id) == null ? null : before.balance(a.id);
      final now = after.balance(a.id);
      if (now != null && was != now) balances.add(BalanceChange(a.name, was, now));
    }
    final known = {for (final t in before.transactions) t.id};
    entries = after.transactions.where((t) => !known.contains(t.id)).toList()
      ..sort((a, b) => b.dayKey.compareTo(a.dayKey));
    // A link put back on an old entry renames it; that is not a new entry.
    if (entries.length > (added['tx'] ?? 0)) {
      final now = {for (final t in after.transactions) t.id};
      final removed = before.transactions.where((t) => !now.contains(t.id)).toList();
      entries.removeWhere(
        (t) => removed.any((r) => r.dayKey == t.dayKey && r.amountMinor == t.amountMinor && r.accountId == t.accountId),
      );
    }
  }
}

bool _isLinkedId(String id) => const ['loan-', 'pay-', 'int-', 'trade-', 'pnl-', 'adv-', 'claim-'].any(id.startsWith);

final _uuid = RegExp(r'[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}');

extension Repair on LedgerBook {
  /// Imports an SMB JSON backup into the ledgers already here, adding only what is missing.
  /// Nothing existing is overwritten or removed. A ledger is matched by name; a backup holding a
  /// single ledger otherwise repairs [into].
  RepairReport repairSMBBackup(String json, {required String into, Duration? utcOffset}) {
    final source = LedgerBook()..rates = Map.of(rates);
    source.importSMBBackup(json, utcOffset: utcOffset);
    return atomic((copy) {
      final report = RepairReport();
      for (final sourceLedger in source.ledgers) {
        final target =
            copy.ledgers.where((l) => l.name == sourceLedger.name).firstOrNull?.id ??
            (source.ledgers.length == 1 && copy.ledger(into) != null ? into : null);
        if (target == null) throw CoreError('找不到同名的帳本，請用一般匯入新增');
        copy._repair(target, source.syncItems(sourceLedger.id), sourceLedger.id, report);
      }
      report._compare(this, copy);
      return report;
    });
  }

  /// Adds only the CSV rows the ledger does not have yet (same day, amount and accounts).
  RepairReport repairCSV(String text, String ledgerId) => atomic((copy) {
    copy.importCSV(text, ledgerId);
    // A renamed account comes back as a new one; use the one here that holds its entries.
    final known = {for (final a in accounts) a.id};
    final renamed = <String, String>{};
    for (final a in copy.accounts.where((a) => !known.contains(a.id))) {
      final free = [
        for (final mine in accounts)
          if (mine.ledgerId == ledgerId && !renamed.containsValue(mine.id)) mine.id,
      ];
      final id = _sameEntries(a.id, copy.transactions, free, transactions);
      if (id != null) renamed[a.id] = id;
    }
    for (final t in copy.transactions) {
      t.accountId = renamed[t.accountId] ?? t.accountId;
      final peer = t.peerAccountId;
      if (peer != null) t.peerAccountId = renamed[peer] ?? peer;
    }
    copy.accounts.removeWhere((a) => renamed.containsKey(a.id));
    String key(Transaction t, LedgerBook book) {
      final names = [t.accountId, t.peerAccountId].map((id) => book.account(id)?.name ?? '').join('|');
      return '${t.dayKey}|${t.amountMinor}|$names';
    }

    final have = <String, int>{};
    for (final t in transactions.where((t) => t.ledgerId == ledgerId)) {
      final k = key(t, this);
      have[k] = (have[k] ?? 0) + 1;
    }
    final old = {for (final t in transactions) t.id};
    final report = RepairReport();
    final kept = <Transaction>[];
    for (final t in copy.transactions) {
      if (old.contains(t.id)) {
        kept.add(t);
        continue;
      }
      final k = key(t, copy);
      final count = have[k] ?? 0;
      if (count > 0) {
        have[k] = count - 1;
      } else {
        kept.add(t);
        report.added['tx'] = (report.added['tx'] ?? 0) + 1;
      }
    }
    copy.transactions = kept;
    // Accounts and categories the skipped rows alone would have created.
    final usedAccounts = {
      for (final t in kept) ...[t.accountId, ?t.peerAccountId],
    };
    final usedCategories = {for (final t in kept) t.categoryId};
    final oldCategories = {for (final c in categories) c.id};
    copy.accounts.removeWhere((a) => !known.contains(a.id) && !usedAccounts.contains(a.id));
    copy.categories.removeWhere((c) => !oldCategories.contains(c.id) && !usedCategories.contains(c.id));
    final accountsAdded = copy.accounts.length - accounts.length;
    final categoriesAdded = copy.categories.length - categories.length;
    if (accountsAdded > 0) report.added['account'] = accountsAdded;
    if (categoriesAdded > 0) report.added['category'] = categoriesAdded;
    report._compare(this, copy);
    return report;
  });

  void _repair(String ledgerId, SyncItems source, String sourceLedger, RepairReport report) {
    String text(Map<String, dynamic> row, List<String> fields) => fields.map((f) => '${row[f] ?? ''}').join('\u0001');
    var items = syncItems(ledgerId);
    var incoming = Map<String, String>.of(source)..remove('ledger:$sourceLedger');

    // Ids in the backup → ids already here.
    final ids = <String, String>{sourceLedger: ledgerId};
    String remap(String value) => value.replaceAllMapped(_uuid, (m) => ids[m[0]!] ?? m[0]!);
    void remapAll() => incoming = {for (final e in incoming.entries) remap(e.key): remap(e.value)};
    List<Map<String, dynamic>> rows(String kind, SyncItems list) => [
      for (final key in list.keys.where((k) => k.startsWith('$kind:')).toList()..sort()) ?_jsonObject(list[key]),
    ];

    // Accounts are paired by what they hold, not by name alone: two may share a name.
    void pairAccounts() {
      Map<String, Map<String, int>> keys(SyncItems list) {
        final out = <String, Map<String, int>>{};
        for (final row in rows('tx', list)) {
          for (final account in [row['accountId'], row['peerAccountId']]) {
            if (account is! String) continue;
            final counts = out[account] ??= {};
            final k = '${row['dayKey']}|${row['amountMinor']}';
            counts[k] = (counts[k] ?? 0) + 1;
          }
        }
        return out;
      }

      final mine = keys(items), theirs = keys(incoming);
      final pairs = <(List<int>, String, String)>[];
      for (final row in rows('account', incoming)) {
        final id = row['id'] as String?;
        if (id == null || items.containsKey('account:$id')) continue;
        final wanted = theirs[id] ?? const <String, int>{};
        final total = wanted.values.fold(0, (a, b) => a + b);
        for (final other in rows('account', items)) {
          final existing = other['id'] as String?;
          if (existing == null || incoming.containsKey('account:$existing')) continue;
          final have = mine[existing] ?? const <String, int>{};
          var shared = 0;
          wanted.forEach((k, n) => shared += min<int>(n, have[k] ?? 0));
          final name = text(row, ['name']) == text(other, ['name']);
          final exact = name && text(row, ['currency']) == text(other, ['currency']);
          final opening = text(row, ['openingMinor', 'kind']) == text(other, ['openingMinor', 'kind']);
          // Same name, mostly the same entries (renamed here), or an untouched empty account.
          final renamed = shared > 0 && shared * 2 >= total;
          final empty = total == 0 && have.isEmpty && opening && text(row, ['openingMinor']) != '0';
          if (!(exact || (name && shared > 0) || renamed || empty)) continue;
          final int size = -(total - have.values.fold<int>(0, (a, b) => a + b)).abs();
          pairs.add(([shared, exact ? 1 : 0, opening ? 1 : 0, size], id, existing));
        }
      }
      pairs.sort((a, b) {
        for (var i = 0; i < a.$1.length; i++) {
          final c = b.$1[i].compareTo(a.$1[i]);
          if (c != 0) return c;
        }
        return 0;
      });
      final used = <String>{};
      for (final (_, theirId, myId) in pairs) {
        if (!ids.containsKey(theirId) && used.add(myId)) ids[theirId] = myId;
      }
    }

    // Pairs records of one kind by the fields that identify them.
    void match(String kind, List<String> fields) {
      remapAll();
      final free = rows(kind, items);
      final taken = {for (final r in free) r['id']}.intersection({for (final r in rows(kind, incoming)) r['id']});
      free.removeWhere((r) => taken.contains(r['id']));
      for (final row in rows(kind, incoming)) {
        final id = row['id'] as String?;
        if (id == null || taken.contains(id)) continue;
        final key = text(row, fields);
        final candidates = [
          for (var i = 0; i < free.length; i++)
            if (text(free[i], fields) == key) i,
        ];
        if (candidates.isEmpty) continue;
        // A live record before a deleted one of the same name.
        final at = candidates.where((i) => free[i]['deleted'] != true).firstOrNull ?? candidates.first;
        final existing = free[at]['id'] as String?;
        if (existing == null) continue;
        free.removeAt(at);
        taken.add(existing);
        ids[id] = existing;
      }
    }

    pairAccounts();
    match('category', ['kind', 'name']);
    match('loan', ['counterparty', 'isLend', 'principalMinor', 'dayKey']);
    match('holding', ['symbol', 'name']);
    match('claim', ['title', 'createdDay']);
    match('advance', ['accountId', 'amountMinor', 'dayKey']);

    // Repayments and trades are records of their own inside a loan or holding.
    for (final (kind, list, fields) in const [
      ('loan', 'payments', ['dayKey', 'principalMinor', 'interestMinor']),
      ('holding', 'trades', ['dayKey', 'isBuy', 'quantity', 'priceMajor']),
    ]) {
      remapAll();
      for (final e in incoming.entries.where((e) => e.key.startsWith('$kind:'))) {
        final mine = items[e.key];
        if (mine == null) continue;
        final free = _rowList(_jsonObject(mine)?[list]);
        for (final row in _rowList(_jsonObject(e.value)?[list])) {
          final id = row['id'];
          final at = free.indexWhere((r) => text(r, fields) == text(row, fields));
          if (id is! String || at < 0) continue;
          final existing = free[at]['id'];
          if (existing is! String) continue;
          free.removeAt(at);
          ids[id] = existing;
        }
      }
    }

    // Entries: same day, amount and accounts; the closest note and time wins.
    remapAll();
    const identity = ['dayKey', 'amountMinor', 'accountId', 'peerAccountId'];
    final free = <String, List<Map<String, dynamic>>>{};
    for (final row in rows('tx', items)) {
      if (!incoming.containsKey('tx:${row['id']}')) (free[text(row, identity)] ??= []).add(row);
    }
    int distance(Map<String, dynamic> a, Map<String, dynamic> b) =>
        (text(b, ['note']) == text(a, ['note']) ? 0 : 2) + (text(b, ['time']) == text(a, ['time']) ? 0 : 1);
    // Exact twins pair first, so a look-alike never takes another entry's partner.
    final paired = <String>{};
    final theirEntries = rows('tx', incoming);
    for (var allowed = 0; allowed <= 3; allowed++) {
      for (final row in theirEntries) {
        final id = row['id'] as String?;
        if (id == null || paired.contains(id) || items.containsKey('tx:$id')) continue;
        final list = free[text(row, identity)];
        final at = list?.indexWhere((other) => distance(row, other) <= allowed) ?? -1;
        if (list == null || at < 0) continue;
        final existing = list[at]['id'] as String?;
        if (existing == null) continue;
        final mine = list.removeAt(at);
        paired.add(id);
        // An entry imported earlier without its link to a loan, trade or claim gets it now.
        if (_isLinkedId(id) && !_isLinkedId(existing)) {
          mine['id'] = id;
          items.remove('tx:$existing');
          items['tx:$id'] = _canonical(mine);
          items = items.map((k, v) => MapEntry(k, v.replaceAll('"$existing"', '"$id"')));
          report.filled++;
        } else {
          ids[id] = existing;
        }
      }
    }
    match('sub', ['name', 'accountId']);
    match('budget', ['periodKey', 'categoryId']);
    match('pool', ['periodKey', 'name']);
    match('saverule', ['periodKey', 'scope', 'refId']);
    match('addon', ['name']);
    match('rule', ['keyword']);
    remapAll();

    // Records that other entries are built from, after unions.
    const status = {'archived', 'deleted', 'closed', 'voided', 'id', 'ledgerId'};
    bool fill(Map<String, dynamic> mine, Map<String, dynamic> theirs) {
      var changed = false;
      theirs.forEach((field, value) {
        final old = mine[field];
        if (status.contains(field) || !(old == null || (old == '' && value != ''))) return;
        mine[field] = value;
        changed = true;
      });
      return changed;
    }

    for (final key in incoming.keys.toList()..sort()) {
      final kind = key.split(':').first;
      final mine = items[key];
      if (kind == 'tx' || kind == 'rate' || mine == null) continue;
      final row = _jsonObject(mine), theirs = _jsonObject(incoming[key]);
      if (row == null || theirs == null) continue;
      var changed = fill(row, theirs);
      final list = const {'loan': 'payments', 'holding': 'trades'}[kind];
      if (list != null) {
        final here = _rowList(row[list]);
        final known = {for (final r in here) r['id']};
        var paid = here.fold(0, (a, r) => a + (_asInt(r['principalMinor']) ?? 0));
        for (final extra in _rowList(theirs[list]).where((r) => !known.contains(r['id']))) {
          if (kind == 'loan') {
            // Never repay more than was lent, e.g. when a repayment was re-entered by hand.
            final part = _asInt(extra['principalMinor']) ?? 0;
            if (paid + part > (_asInt(row['principalMinor']) ?? 0)) continue;
            paid += part;
          }
          here.add(extra);
          changed = true;
        }
        row[list] = here;
      }
      if (changed) {
        items[key] = _canonical(row);
        report.filled++;
      }
    }

    // Missing records.
    List<String> strings(Object? v) => v is List ? v.whereType<String>().toList() : const [];
    final budgeted = <String, Set<String>>{};
    for (final row in rows('budget', items)) {
      (budgeted[text(row, ['periodKey'])] ??= {}).add(text(row, ['categoryId']));
    }
    for (final row in rows('pool', items)) {
      (budgeted[text(row, ['periodKey'])] ??= {}).addAll(strings(row['categoryIds']));
    }
    incoming.forEach((key, value) {
      if (key.startsWith('tx:') || items.containsKey(key)) return;
      final kind = key.split(':').first;
      final row = _jsonObject(value) ?? const <String, dynamic>{};
      final taken = budgeted[text(row, ['periodKey'])] ?? const <String>{};
      // One budget per category and period.
      if (kind == 'budget' && taken.contains(text(row, ['categoryId']))) return;
      if (kind == 'pool' && strings(row['categoryIds']).any(taken.contains)) return;
      items[key] = value;
      report.added[kind] = (report.added[kind] ?? 0) + 1;
    });

    // Missing entries. One that belongs to a repayment or trade needs that record to exist.
    final records = items.entries.where((e) => !e.key.startsWith('tx:')).map((e) => e.value).join();
    final keys = {for (final k in items.keys) k.substring(k.indexOf(':') + 1)};
    for (final e in incoming.entries.where((e) => e.key.startsWith('tx:'))) {
      final row = _jsonObject(e.value);
      if (row == null) continue;
      final mine = items[e.key];
      if (mine != null) {
        // Fill in what an earlier import left out.
        final old = _jsonObject(mine)!;
        var changed = false;
        if (text(old, ['kind']) == 'adjust' && text(old, ['categoryId']) == '' && text(row, ['categoryId']) != '') {
          old['kind'] = row['kind'];
          old['categoryId'] = row['categoryId'];
          changed = true;
        }
        if (fill(old, row) || changed) {
          items[e.key] = _canonical(old);
          report.filled++;
        }
        continue;
      }
      final id = e.key.substring(3);
      if (_isLinkedId(id) &&
          !_uuid.allMatches(id).every((m) => keys.contains(m[0]) || records.contains('"id":"${m[0]}"'))) {
        continue;
      }
      row['ledgerId'] = ledgerId;
      items[e.key] = _canonical(row);
      report.added['tx'] = (report.added['tx'] ?? 0) + 1;
    }
    applySync(items, ledgerId);
  }

  /// The account among [candidates] sharing the most entries (day and amount) with [account].
  String? _sameEntries(String account, List<Transaction> theirs, List<String> candidates, List<Transaction> mine) {
    Map<String, int> keys(String id, List<Transaction> list) {
      final out = <String, int>{};
      for (final t in list.where((t) => t.accountId == id || t.peerAccountId == id)) {
        final k = '${t.dayKey}|${t.amountMinor}';
        out[k] = (out[k] ?? 0) + 1;
      }
      return out;
    }

    final wanted = keys(account, theirs);
    final total = wanted.values.fold(0, (a, b) => a + b);
    String? best;
    var bestScore = 0;
    for (final id in candidates) {
      final have = keys(id, mine);
      var score = 0;
      wanted.forEach((k, n) => score += min<int>(n, have[k] ?? 0));
      if (score > bestScore) {
        best = id;
        bestScore = score;
      }
    }
    return bestScore * 2 >= total ? best : null;
  }
}
