/// A list that could not be written must say so, and be written by the next change.
library;

import 'dart:io';
import 'package:strawmoneybook2/core/models.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:strawmoneybook2/app/pending.dart';

void main() {
  test('change() is false until the list is on disk', () {
    final directory = Directory.systemTemp.createTempSync('smb');
    addTearDown(() => directory.deleteSync(recursive: true));
    final inbox = PendingInbox('${directory.path}/later/pending.json');
    final rows = [BankRow(id: 'a', dayKey: '2031-01-02', amountMinor: -1100, summary: '刷卡 甲')];
    expect(inbox.change((d) => d.discard({for (final r in rows) r.id}, {})), isFalse);
    Directory('${directory.path}/later').createSync();
    expect(inbox.change((d) {}), isTrue);
    expect(File(inbox.path).existsSync(), isTrue);
  });
}
