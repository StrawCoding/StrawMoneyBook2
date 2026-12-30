/// Lines fetched from the bank and the e-invoice platform that wait for the user to book or discard them.
library;

import 'ledger_book.dart';

class BankLine {
  BankLine(this.row, this.accountId);
  final BankRow row;
  final String accountId;
  String get id => '${row.id}-$accountId';

  factory BankLine.fromJson(Json j) => BankLine(BankRow.fromJson(j['row']), j['accountId']);
  Json toJson() => {'row': row.toJson(), 'accountId': accountId};
}

class PendingImports {
  List<BankLine> bank = [];
  List<EInvoice> invoices = [];

  /// Bank lines the user threw away, so that the next fetch of the same days leaves them out.
  List<String> discarded = [];

  PendingImports();

  factory PendingImports.fromJson(Json j) => PendingImports()
    ..bank = [for (final e in (j['bank'] as List? ?? const [])) BankLine.fromJson(e)]
    ..invoices = [for (final e in (j['invoices'] as List? ?? const [])) EInvoice.fromJson(e)]
    ..discarded = [...?(j['discarded'] as List?)?.cast<String>()];

  Json toJson() => {
    'bank': [for (final b in bank) b.toJson()],
    'invoices': [for (final i in invoices) i.toJson()],
    if (discarded.isNotEmpty) 'discarded': discarded,
  };

  int get count => bank.length + invoices.length;

  List<BankRow> rows(String accountId) => [
    for (final b in bank)
      if (b.accountId == accountId) b.row,
  ];

  /// Without what the user has thrown away; used before booking by itself.
  List<BankRow> wanted(List<BankRow> rows, String accountId) {
    final gone = discarded.toSet();
    return rows.where((r) => !gone.contains('${r.id}-$accountId')).toList();
  }

  List<EInvoice> wantedInvoices(List<EInvoice> found) {
    final gone = discarded.toSet();
    return found.where((i) => !gone.contains('einvoice-${i.number}')).toList();
  }

  /// Fetching the same days again adds nothing; what the book already has is left out.
  void addRows(List<BankRow> fresh, String accountId, LedgerBook book) {
    final all = rows(accountId);
    final have = {for (final r in all) r.id};
    final gone = discarded.toSet();
    all.addAll(fresh.where((r) => !have.contains(r.id) && !gone.contains('${r.id}-$accountId')));
    bank.removeWhere((b) => b.accountId == accountId);
    // Matched against the book as one set, so two equal payments stay two.
    bank.addAll([for (final r in book.newBankRows(all, accountId)) BankLine(r, accountId)]);
  }

  void addInvoices(List<EInvoice> found, LedgerBook book) {
    final have = {for (final i in invoices) i.number};
    final gone = discarded.toSet();
    invoices.addAll(
      found.where(
        (i) => !have.contains(i.number) && !book.hasInvoice(i.number) && !gone.contains('einvoice-${i.number}'),
      ),
    );
  }

  /// Drops what has been booked since it was fetched.
  void prune(LedgerBook book) {
    for (final accountId in {for (final b in bank) b.accountId}) {
      addRows(const [], accountId, book);
    }
    invoices.removeWhere((i) => book.hasInvoice(i.number));
  }

  void discard(Set<String> bankIds, Set<String> invoiceNumbers) {
    bank.removeWhere((b) => bankIds.contains(b.id));
    invoices.removeWhere((i) => invoiceNumbers.contains(i.number));
    final thrown = [...bankIds.toList()..sort(), for (final n in invoiceNumbers.toList()..sort()) 'einvoice-$n'];
    if (thrown.isEmpty) return;
    final all = [...discarded, ...thrown];
    discarded = all.sublist(all.length > 500 ? all.length - 500 : 0);
  }
}
