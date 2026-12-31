/// The card statement reader and its settings.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:strawmoneybook2/app/services.dart';
import 'package:strawmoneybook2/app/sync/card_statement.dart';
import 'package:strawmoneybook2/app/sync/scripts.dart';
import 'package:strawmoneybook2/app/sync/sync_state.dart';

const _table = [
  ['No.', '消費日', '入帳日', '消費明細', '新臺幣金額'],
  ['1', '2026/12/01', '2026/12/03', '測試商店', '120'],
];

class _Page {
  var clock = DateTime(2026, 12, 31, 12);
  final sent = <Map<String, Object?>>[];
  final answers = <Map<String, dynamic>>[];
  var tables = <Object>[];
  var busy = false, stops = 0;
  void Function(Map<String, Object?> arguments)? onSend;

  late final reader = CardStatementReader(
    ranges: [0, 2],
    now: () => clock,
    eval: (script) async {
      if (script == tablesScript) return tables;
      if (script == hostBusyScript) return busy;
      return false;
    },
    send: (call, arguments) async {
      sent.add(arguments);
      onSend?.call(arguments);
      return answers.isEmpty ? {'state': 'waiting'} : answers.removeAt(0);
    },
    stop: () async => stops++,
    direct: () => true,
    directFailed: () {},
  );

  void later(int seconds) => clock = clock.add(Duration(seconds: seconds));
}

class _Native extends NativeBridge {
  _Native(this.old);
  final Map<Object?, Object?> old;

  @override
  bool get available => true;

  @override
  Future<R?> call<R>(String method, [Object? arguments]) async => old as R;
}

void main() {
  late Directory directory;
  setUp(() => directory = Directory.systemTemp.createTempSync('smb'));
  tearDown(() => directory.deleteSync(recursive: true));

  group('periods', () {
    test('only the unposted lines until more are picked, kept in the page order', () {
      final state = SyncState('${directory.path}/s.json');
      expect(state.cardRanges, [0]);
      state.cardRanges = [3, 1];
      expect(SyncState('${directory.path}/s.json').cardRanges, [1, 3]);
      state.cardRanges = [];
      expect(state.cardRanges, [0]);
    });

    test('the array the SwiftUI app kept is taken over, and survives resetting the mapping', () async {
      final state = SyncState('${directory.path}/s.json');
      await state.migrate(
        _Native({
          'bank.hncb.card.ranges': <Object?>[2, 0],
          'bank.hncb.first': 1.0,
        }),
      );
      final reopened = SyncState('${directory.path}/s.json');
      expect(reopened.cardRanges, [0, 2]);
      reopened.forgetBankMapping();
      expect(reopened.cardRanges, [0, 2]);
      expect(reopened.date('bank.hncb.first'), isNull);
    });

    test('the native side hands arrays over', () {
      // Swift is not compiled here; this only guards against the case being dropped.
      expect(File('ios/Runner/Native.swift').readAsStringSync(), contains('is [NSNumber]'));
    });
  });

  group('reader', () {
    test('reads each picked period and no other', () async {
      final page = _Page()..tables = [_table];
      page.onSend = (arguments) {
        if (arguments['range'] == 2) {
          page.tables = [
            [_table.first, ['1', '2026/11/02', '2026/11/04', '另一家', '80']],
          ];
        }
      };
      page.answers.addAll([
        {'state': 'opened'},
        {'state': 'submitted'},
        {'state': 'submitted'},
      ]);
      for (var i = 0; i < 10 && !page.reader.done; i++) {
        await page.reader.step();
      }
      expect(page.reader.complete, isTrue);
      expect([for (final a in page.sent) a['range']], [0, 0, 2]);
      expect([for (final a in page.sent) a['open']], [true, false, true]);
      expect(page.reader.rows, hasLength(2));
    });

    test('loads again after 30 seconds, twice, then gives up', () async {
      final page = _Page();
      final reader = page.reader;
      await reader.step();
      for (var retry = 1; retry <= 2; retry++) {
        page.later(30);
        expect(reader.overdue, isFalse);
        page.later(1);
        expect(reader.overdue, isTrue);
        await reader.retry();
        expect(page.stops, retry);
        await reader.step();
        expect(page.sent.last['reload'], isTrue);
      }
      page.later(31);
      await reader.retry();
      expect(reader.done, isTrue);
      expect(reader.complete, isFalse);
    });

    for (final when in ['before sending', 'after sending']) {
      test('a busy bank $when is asked again in 5 seconds', () async {
        final page = _Page()..busy = true;
        final reader = page.reader;
        page.answers.add({'state': when == 'before sending' ? 'busy' : 'submitted'});
        await reader.step();
        if (when == 'after sending') await reader.step();
        final asked = page.sent.length;
        await reader.step();
        expect(page.sent, hasLength(asked), reason: 'nothing is asked while waiting');
        page.later(4);
        expect(reader.overdue, isFalse);
        page.later(2);
        expect(reader.overdue, isTrue);
      });
    }

    test('the already-showing warning is taken and the page loaded afresh', () async {
      final page = _Page();
      final reader = page.reader;
      expect(reader.alert('目前查詢結果和查詢條件相符'), isFalse, reason: 'nothing is being read yet');
      page.answers.add({'state': 'submitted'});
      await reader.step();
      expect(reader.alert('其他訊息'), isFalse);
      expect(reader.alert('目前查詢結果和查詢條件相符'), isTrue);
      await reader.step();
      await reader.step();
      expect(page.sent.last['reload'], isTrue);
    });

    test('a signed-out page ends the run unfinished', () async {
      final page = _Page()..answers.add({'state': 'login'});
      await page.reader.step();
      expect(page.reader.done, isTrue);
      expect(page.reader.complete, isFalse);
    });
  });
}
