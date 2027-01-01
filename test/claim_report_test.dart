/// The claim PDF must come out for the shapes that change its layout.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:strawmoneybook2/app/store.dart';
import 'package:strawmoneybook2/ui/screens/claim_report.dart';

/// Every note in the book.
Object? _lengthen(Object? node, String note) => switch (node) {
  final Map<String, dynamic> m => {
    for (final e in m.entries) e.key: e.key == 'note' && e.value is String ? note : _lengthen(e.value, note),
  },
  final List<dynamic> l => [for (final v in l) _lengthen(v, note)],
  _ => node,
};

void main() {
  testWidgets('a claim sheet becomes a PDF, also with notes longer than a page', (tester) async {
    await tester.runAsync(() async {
      final directory = Directory.systemTemp.createTempSync('smb');
      addTearDown(() => directory.deleteSync(recursive: true));
      final text = File('test/fixtures/swift/swift-book.json').readAsStringSync();
      Future<Uint8List> report(String book) {
        File('${directory.path}/ledger.json').writeAsStringSync(book);
        final store = BookStore(directory.path, isMember: () => false);
        return claimReport(store, store.claims.first);
      }

      final short = await report(text);
      expect(String.fromCharCodes(short.take(4)), '%PDF');
      final long = await report(jsonEncode(_lengthen(jsonDecode(text), '很長的備註' * 1500)));
      expect(long.length, greaterThan(short.length));
    });
  });
}
