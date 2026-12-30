part of '../ledger_book.dart';

/// One ledger flattened into independently syncable items ("kind:id" → JSON).
typedef SyncItems = Map<String, String>;

/// JSON with sorted keys, so that the same record always gives the same text.
String _canonical(Object? value) {
  Object? sorted(Object? v) {
    // Swift writes a whole Double without the ".0"; both apps must give the same text.
    if (v is double && v.isFinite && v == v.truncateToDouble() && v.abs() < 9e15) return v.toInt();
    if (v is Map) return {for (final k in v.keys.cast<String>().toList()..sort()) k: sorted(v[k])};
    if (v is List) return [for (final e in v) sorted(e)];
    return v;
  }

  return jsonEncode(sorted(value));
}

Map<String, dynamic>? _jsonObject(String? text) {
  if (text == null) return null;
  final v = _tryJson(text);
  return v is Map ? v.cast<String, dynamic>() : null;
}

/// How each kind of record is read back from its JSON.
final Map<String, Json Function(Json)> _rewriters = {
  'ledger': (j) => Ledger.fromJson(j).toJson(),
  'account': (j) => Account.fromJson(j).toJson(),
  'category': (j) => LedgerCategory.fromJson(j).toJson(),
  'tx': (j) => Transaction.fromJson(j).toJson(),
  'budget': (j) => BudgetItem.fromJson(j).toJson(),
  'sub': (j) => Subscription.fromJson(j).toJson(),
  'jar': (j) => SavingsJar.fromJson(j).toJson(),
  'loan': (j) => Loan.fromJson(j).toJson(),
  'claim': (j) => ClaimSheet.fromJson(j).toJson(),
  'advance': (j) => Advance.fromJson(j).toJson(),
  'reimbursement': (j) => Reimbursement.fromJson(j).toJson(),
  'holding': (j) => Holding.fromJson(j).toJson(),
  'saverule': (j) => BudgetSaveRule.fromJson(j).toJson(),
  'pool': (j) => BudgetPool.fromJson(j).toJson(),
  'addon': (j) => AddonTemplate.fromJson(j).toJson(),
  'rule': (j) => AutoRule.fromJson(j).toJson(),
  'importrule': (j) => ImportRule.fromJson(j).toJson(),
  'import': (j) => ImportRecord.fromJson(j).toJson(),
};

/// null when this version cannot read the text.
T? _decode<T>(String text, T Function(Json) read) {
  try {
    final j = _jsonObject(text);
    return j == null ? null : read(j);
  } catch (_) {
    // A record written by a newer app may have types this one cannot read.
    return null;
  }
}

abstract final class LedgerSync {
  /// Whether two items hold the same record. The SwiftUI app writes "/" as "\\/", so texts differ
  /// although nothing changed.
  static bool same(String? a, String? b) {
    if (a == b) return true;
    if (a == null || b == null) return false;
    final x = _tryJson(a), y = _tryJson(b);
    return x != null && y != null && _canonical(x) == _canonical(y);
  }

  /// Three-way merge. A side that did not change since `base` yields to the other;
  /// when both changed, the remote edit wins, and an edit wins over a deletion.
  static SyncItems merge({required SyncItems base, required SyncItems local, required SyncItems remote}) {
    final result = <String, String>{};
    for (final key in {...base.keys, ...local.keys, ...remote.keys}) {
      final old = base[key], mine = local[key], theirs = remote[key];
      String? value;
      if (same(mine, old)) {
        value = theirs;
      } else if (same(theirs, old)) {
        value = mine;
      } else if (same(mine, theirs)) {
        value = theirs;
      } else if (mine != null && theirs != null && (key.startsWith('loan:') || key.startsWith('claim:'))) {
        value = _union(old, mine, theirs, 'payments') ?? theirs;
      } else if (mine != null && theirs != null && key.startsWith('holding:')) {
        value = _union(old, mine, theirs, 'trades') ?? theirs;
      } else if (mine != null && theirs != null && key.startsWith('advance:')) {
        value = _bothUsed(old, mine, theirs) ?? theirs;
      } else {
        value = theirs ?? mine;
      }
      if (value != null) result[key] = value;
    }
    return result;
  }

  /// Both devices spent from one advance: what each used adds up, never past its amount.
  static String? _bothUsed(String? base, String mine, String theirs) {
    final local = _jsonObject(mine), remote = _jsonObject(theirs);
    if (local == null || remote == null) return null;
    int used(Map<String, dynamic>? v) => _asInt(v?['usedMinor']) ?? 0;
    final amount = _asInt(remote['amountMinor']) ?? 0;
    final total = used(remote) + used(local) - used(_jsonObject(base));
    remote['usedMinor'] = max<int>(0, min<int>(amount, total));
    return _canonical(remote);
  }

  /// `local` as it should take part in a merge: what a newer app wrote and this one cannot read is
  /// left as it was in `base`, so that it is neither deleted nor stripped from the other devices.
  static SyncItems keepingUnknown(SyncItems local, {required SyncItems base}) {
    final result = Map<String, String>.of(local);
    base.forEach((key, stored) {
      final readable = _rewritten(key, stored);
      if (readable == null) {
        result.putIfAbsent(key, () => stored);
        return;
      }
      final mine = result[key];
      if (same(readable, stored) || mine == null) return;
      if (same(mine, readable)) {
        result[key] = stored;
        return;
      }
      final full = _jsonObject(stored), known = _jsonObject(readable), changed = _jsonObject(mine);
      if (full == null || known == null || changed == null) return;
      full.forEach((name, value) {
        if (!known.containsKey(name)) changed[name] = value;
      });
      result[key] = _canonical(changed);
    });
    return result;
  }

  /// The item as this version would write it back; null when it cannot read it.
  static String? _rewritten(String key, String value) {
    final kind = key.split(':').first;
    if (kind == 'rate') return double.tryParse(value)?.toString();
    final rewrite = _rewriters[kind];
    if (rewrite == null) return null;
    final json = _decode(value, rewrite);
    return json == null ? null : _canonical(json);
  }

  /// Both devices changed a loan, claim or holding: keep the remote fields and every record either side added.
  static String? _union(String? base, String mine, String theirs, String list) {
    final local = _jsonObject(mine), remote = _jsonObject(theirs);
    if (local == null || remote == null) return null;
    List<_Row> rows(Map<String, dynamic>? v) => _rowList(v?[list]);
    Set<String> ids(Map<String, dynamic>? v) => {
      for (final r in rows(v))
        if (r['id'] is String) r['id'] as String,
    };
    final old = _jsonObject(base);
    final before = ids(old), here = ids(local), there = ids(remote);
    remote[list] = [
      for (final r in rows(remote))
        if (r['id'] is! String || !before.contains(r['id']) || here.contains(r['id'])) r,
      for (final r in rows(local))
        if (r['id'] is String && !there.contains(r['id']) && !before.contains(r['id'])) r,
    ];
    return _canonical(remote);
  }
}

extension Syncing on LedgerBook {
  SyncItems syncItems(String ledgerId) {
    final items = <String, String>{};
    void put<T>(String kind, Iterable<T> values, String Function(T) id, Json Function(T) json) {
      for (final v in values) {
        items['$kind:${id(v)}'] = _canonical(json(v));
      }
    }

    put<Ledger>('ledger', ledgers.where((v) => v.id == ledgerId), (v) => v.id, (v) => v.toJson());
    put<Account>('account', accounts.where((v) => v.ledgerId == ledgerId), (v) => v.id, (v) => v.toJson());
    put<LedgerCategory>('category', categories.where((v) => v.ledgerId == ledgerId), (v) => v.id, (v) => v.toJson());
    put<Transaction>('tx', transactions.where((v) => v.ledgerId == ledgerId), (v) => v.id, (v) => v.toJson());
    put<BudgetItem>('budget', budgetItems.where((v) => v.ledgerId == ledgerId), (v) => v.id, (v) => v.toJson());
    put<Subscription>('sub', subscriptions.where((v) => v.ledgerId == ledgerId), (v) => v.id, (v) => v.toJson());
    put<SavingsJar>('jar', jars.where((v) => v.ledgerId == ledgerId), (v) => v.id, (v) => v.toJson());
    put<Loan>('loan', loans.where((v) => v.ledgerId == ledgerId), (v) => v.id, (v) => v.toJson());
    put<ClaimSheet>('claim', claims.where((v) => v.ledgerId == ledgerId), (v) => v.id, (v) => v.toJson());
    put<Advance>('advance', advances.where((v) => v.ledgerId == ledgerId), (v) => v.id, (v) => v.toJson());
    put<Reimbursement>(
      'reimbursement',
      reimbursements.where((v) => v.ledgerId == ledgerId),
      (v) => v.id,
      (v) => v.toJson(),
    );
    put<Holding>('holding', holdings.where((v) => v.ledgerId == ledgerId), (v) => v.id, (v) => v.toJson());
    put<BudgetSaveRule>(
      'saverule',
      budgetSaveRules.where((v) => v.ledgerId == ledgerId),
      (v) => v.id,
      (v) => v.toJson(),
    );
    put<BudgetPool>('pool', budgetPools.where((v) => v.ledgerId == ledgerId), (v) => v.id, (v) => v.toJson());
    put<AddonTemplate>('addon', addons.where((v) => v.ledgerId == ledgerId), (v) => v.id, (v) => v.toJson());
    put<AutoRule>('rule', autoRules.where((v) => v.ledgerId == ledgerId), (v) => v.id, (v) => v.toJson());
    put<ImportRule>('importrule', importRules.where((v) => v.ledgerId == ledgerId), (v) => v.id, (v) => v.toJson());
    put<ImportRecord>('import', importLog.where((v) => v.ledgerId == ledgerId), (v) => v.id, (v) => v.toJson());
    // Rates the ledger's foreign accounts need on another device.
    for (final a in accounts.where((a) => a.ledgerId == ledgerId)) {
      final rate = rates[a.currencyCode];
      if (a.currencyCode != LedgerBook.baseCurrency && rate != null) items['rate:${a.currencyCode}'] = '$rate';
    }
    return items;
  }

  /// Replaces the ledger's contents with `items`, keeping the existing order of rows that survive.
  void applySync(SyncItems items, String ledgerId) {
    final byKind = <String, Map<String, String>>{};
    items.forEach((key, value) {
      final at = key.indexOf(':');
      if (at > 0 && at < key.length - 1) (byKind[key.substring(0, at)] ??= {})[key.substring(at + 1)] = value;
    });
    List<T> merged<T>(
      String kind,
      List<T> current,
      String Function(T) id,
      String Function(T) owner,
      T Function(Json) read,
    ) {
      final incoming = <String, T>{};
      byKind[kind]?.forEach((key, value) {
        final item = _decode(value, read);
        if (item != null) incoming[key] = item;
      });
      final out = <T>[];
      for (final v in current) {
        if (owner(v) != ledgerId) {
          out.add(v);
        } else {
          final next = incoming.remove(id(v));
          if (next != null) out.add(next);
        }
      }
      for (final key in incoming.keys.toList()..sort()) {
        out.add(incoming[key] as T);
      }
      return out;
    }

    ledgers = merged('ledger', ledgers, (v) => v.id, (v) => v.id, Ledger.fromJson);
    accounts = merged('account', accounts, (v) => v.id, (v) => v.ledgerId, Account.fromJson);
    categories = merged('category', categories, (v) => v.id, (v) => v.ledgerId, LedgerCategory.fromJson);
    transactions = merged('tx', transactions, (v) => v.id, (v) => v.ledgerId, Transaction.fromJson);
    budgetItems = merged('budget', budgetItems, (v) => v.id, (v) => v.ledgerId, BudgetItem.fromJson);
    subscriptions = merged('sub', subscriptions, (v) => v.id, (v) => v.ledgerId, Subscription.fromJson);
    jars = merged('jar', jars, (v) => v.id, (v) => v.ledgerId, SavingsJar.fromJson);
    loans = merged('loan', loans, (v) => v.id, (v) => v.ledgerId, Loan.fromJson);
    claims = merged('claim', claims, (v) => v.id, (v) => v.ledgerId, ClaimSheet.fromJson);
    advances = merged('advance', advances, (v) => v.id, (v) => v.ledgerId, Advance.fromJson);
    reimbursements = merged('reimbursement', reimbursements, (v) => v.id, (v) => v.ledgerId, Reimbursement.fromJson);
    holdings = merged('holding', holdings, (v) => v.id, (v) => v.ledgerId, Holding.fromJson);
    budgetSaveRules = merged('saverule', budgetSaveRules, (v) => v.id, (v) => v.ledgerId, BudgetSaveRule.fromJson);
    budgetPools = merged('pool', budgetPools, (v) => v.id, (v) => v.ledgerId, BudgetPool.fromJson);
    addons = merged('addon', addons, (v) => v.id, (v) => v.ledgerId, AddonTemplate.fromJson);
    autoRules = merged('rule', autoRules, (v) => v.id, (v) => v.ledgerId, AutoRule.fromJson);
    importRules = merged('importrule', importRules, (v) => v.id, (v) => v.ledgerId, ImportRule.fromJson);
    importLog = merged('import', importLog, (v) => v.id, (v) => v.ledgerId, ImportRecord.fromJson);
    byKind['rate']?.forEach((code, text) {
      final rate = double.tryParse(text);
      if (rate != null) rates[code] = rate;
    });
    for (var i = 0; i < loans.length; i++) {
      if (loans[i].ledgerId != ledgerId) continue;
      try {
        _resplit(loans[i]);
      } on CoreError {
        // Left as the other device wrote it.
      }
    }
  }
}
