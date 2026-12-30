// Expected values were produced by the original Swift core (tools/swift-parity/Gen.swift).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:strawmoneybook2/app/store.dart';
import 'package:strawmoneybook2/core/ledger_book.dart';

String read(String name) => File('test/fixtures/swift/$name').readAsStringSync();

/// Order-independent JSON text, with whole doubles written as integers.
String canon(Object? v) {
  Object? norm(Object? v) {
    if (v is Map) return {for (final k in v.keys.cast<String>().toList()..sort()) k: norm(v[k])};
    if (v is List) return [for (final e in v) norm(e)];
    if (v is double && v == v.roundToDouble()) return v.toInt();
    return v;
  }

  return jsonEncode(norm(v));
}

void main() {
  final expected = jsonDecode(read('swift-expected.json')) as Map<String, dynamic>;
  final inputs = expected['inputs'] as Map<String, dynamic>;
  LedgerBook book() => LedgerBook.fromJson(jsonDecode(read('swift-book.json')));
  const today = CivilDate(2026, 12, 15);
  final range = PayCycle.calendarMonth(2026, 12).range;
  List<List<List<String>>> tables(String key) => [
    for (final t in inputs[key] as List) [for (final r in t as List) (r as List).cast<String>()],
  ];
  void same(String key, Object? actual) => expect(canon(actual), canon(expected[key]), reason: key);
  List<List<Object>> entries(LedgerBook b) => [
    for (final t in b.transactions) [t.dayKey, t.amountMinor, t.kind.name, b.account(t.accountId)?.name ?? '', t.note],
  ];
  void sameRows(String key, List<List<Object>> actual) =>
      expect(actual.map(canon).toList()..sort(), (expected[key] as List).map(canon).toList()..sort(), reason: key);

  test('a Swift file survives a load and save unchanged', () {
    for (final name in ['swift-book.json', 'swift-imported.json']) {
      final original = jsonDecode(read(name));
      expect(canon(LedgerBook.fromJson(original).toJson()), canon(original), reason: name);
    }
  });

  test('balances, summaries and reports', () {
    final b = book();
    same('balances', {for (final a in b.accounts) a.id: b.balance(a.id)});
    final s = b.summary('L', range);
    same('summary', [s.incomeMinor, s.expenseMinor]);
    final a = b.assetSummary('L');
    same('assets', [a.totalMinor, a.disposableMinor, a.liabilityMinor]);
    final h = b.homeTotals(b.transactionsIn('L', range));
    same('homeTotals', [h.incomeMinor, h.expenseMinor]);
    for (final (key, kind) in [('expenseShares', CategoryKind.expense), ('incomeShares', CategoryKind.income)]) {
      final r = b.breakdown('L', kind, range);
      final actual = [
        r.total,
        for (final x in r.shares) [x.categoryId, x.amountMinor, x.count],
      ];
      expect(actual.map(canon).toList()..sort(), (expected[key] as List).map(canon).toList()..sort(), reason: key);
    }
    final o = b.budgetOverview('L', '2026-12', range);
    same('budget', [o.budgetMinor, o.spentMinor]);
    same('reserved', [
      b.reservedMinor('L', '2026-12', range, today, includeDay: true),
      b.reservedMinor('L', '2026-12', range, today, includeDay: false),
    ]);
    final lt = b.loanTotals('L');
    same('loanTotals', [lt.receivable, lt.payable]);
    same('claims', [
      for (final c in b.claims) [b.claimTotal(c), b.claimPaid(c), b.claimRemaining(c)],
    ]);
    same('history', [
      for (final r in b.history('bank')) [r.transaction.id, r.changeMinor, r.balanceAfterMinor],
    ]);
    same('csv', b.exportCSV('L'));
    same('syncKeys', b.syncItems('L').keys.toList()..sort());
    same('search', b.search('L', '餐').map((t) => t.id).toList()..sort());
  });

  test('text bookkeeping', () {
    final b = book();
    same('text', [
      for (final t in (inputs['texts'] as List).cast<String>())
        [
          for (final d in b.parseEntries(t, 'L', today))
            [
              d.kind.name,
              d.amountMinor,
              d.dayKey,
              d.accountId,
              d.peerAccountId ?? '',
              d.categoryId,
              d.note,
              d.includeInBudget,
              d.includeInAnalysis,
              d.isReimbursable,
            ],
        ],
    ]);
  });

  test('statement parsing and imports', () {
    final b = book();
    final rows = BankParse.huaNan(tables('tables'), today: today);
    same('bankRows', [for (final r in rows) r.toJson()]);
    final transit = TransitCard.easycard.rows(tables('transit'));
    same('transitRows', [for (final r in transit) r.toJson()]);
    final invoices = parseInvoices(inputs['invoiceJSON']);
    same('invoices', [for (final i in invoices) i.toJson()]);
    same('layout', BankParse.layout(tables('tables')));
    final imported = b.clone();
    same('newRows', [for (final r in imported.newBankRows(rows, 'bank')) r.id]);
    imported.importBankRows(rows, 'L', 'bank', batch: '2026-12-15 00:00:00');
    imported.importBankRows(transit, 'L', 'easy', batch: '2026-12-15 00:00:01');
    imported.importInvoices(invoices, 'L', 'cash', 'food', batch: '2026-12-15 00:00:02');
    sameRows('importedEntries', entries(imported));
    same(
      'importedCategories',
      imported.transactions
          .where((t) => t.id.startsWith('bank-') || t.id.startsWith('einvoice-'))
          .map((t) => '${t.id}=${t.categoryId}')
          .toList()
        ..sort(),
    );
  });

  test('AI audit file', () {
    final b = book();
    final pending = PendingImports()..addRows(BankParse.huaNan(tables('tables'), today: today), 'bank', b);
    expect(b.auditExport('L', range, pending, today, id: 'ABCD1234').text, expected['audit']);
  });

  test('the same record written by Swift is not a change', () {
    final mine = book();
    final ledger = mine.ledgers.first.id;
    mine.transactions.first.note = 'a/b';
    final items = mine.syncItems(ledger);
    // As the SwiftUI app writes it.
    final swift = {for (final e in items.entries) e.key: e.value.replaceAll('/', r'\/')};
    for (final e in swift.entries) {
      expect(LedgerSync.same(e.value, items[e.key]), isTrue, reason: e.key);
    }
    expect(LedgerSync.same('{"a":1000}', '{"a":1000.0}'), isTrue);
    expect(LedgerSync.same('{"a":1}', '{"a":2}'), isFalse);
    // An edit on the other device still wins over text that only looks different here.
    final key = 'tx:${mine.transactions.first.id}';
    final theirs = {...swift, key: swift[key]!.replaceAll(r'a\/b', 'edited')};
    final merged = LedgerSync.merge(base: swift, local: items, remote: theirs);
    expect(merged[key], theirs[key]);
    final directory = Directory.systemTemp.createTempSync('smb');
    addTearDown(() => directory.deleteSync(recursive: true));
    File('${directory.path}/ledger.json').writeAsStringSync(mine.encode());
    final store = BookStore(directory.path);
    // What fell due was recorded on loading, so the cloud copy is taken from the loaded book.
    final cloud = {
      for (final e in store.book.syncItems(ledger).entries) e.key: e.value.replaceAll('/', r'\/'),
    };
    var saves = 0;
    store.onSaved.add(() => saves++);
    expect(store.applySync(cloud, ledger), isTrue);
    expect(saves, 0);
  });

  test('SMB backup import', () {
    final smb = LedgerBook();
    final report = smb.importSMBBackup(inputs['smb'], utcOffset: const Duration(hours: 8));
    same('smbReport', report.summary);
    sameRows('smbEntries', entries(smb));
    same('smbBalances', {for (final a in smb.accounts) a.name: smb.balance(a.id)});
    final loans = smb.loanTotals(smb.ledgers.first.id);
    same('smbLoans', [loans.receivable, loans.payable]);
    same('smbCounts', [
      smb.categories.length,
      smb.budgetItems.length,
      smb.budgetPools.length,
      smb.subscriptions.length,
      smb.jars.length,
      smb.claims.length,
      smb.holdings.length,
      smb.autoRules.length,
    ]);
  });
}
