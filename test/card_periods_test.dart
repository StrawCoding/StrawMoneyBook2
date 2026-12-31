/// Purchases that show in more than one statement period, the pending file that cannot be read,
/// and what keeps the test app apart from the shipping one.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:strawmoneybook2/app/identity.dart';
import 'package:strawmoneybook2/app/pending.dart';
import 'package:strawmoneybook2/app/services.dart';
import 'package:strawmoneybook2/app/sync/card_statement.dart';
import 'package:strawmoneybook2/app/sync/scripts.dart';
import 'package:strawmoneybook2/core/ledger_book.dart';
import 'package:strawmoneybook2/core/sync_timing.dart';

const _header = ['No.', '消費日', '入帳日', '消費明細', '新臺幣金額'];

List<List<List<String>>> _page(List<String> names, {String posted = ''}) => [
  [
    _header,
    for (final (i, name) in names.indexed) ['${i + 1}', '2031/12/01', posted, name, '120'],
  ],
];

/// What the reader makes of one answer per period.
Future<List<BankRow>> _read(List<List<List<List<String>>>> periods) async {
  var period = 0;
  final reader = CardStatementReader(
    ranges: [for (var i = 0; i < periods.length; i++) i],
    eval: (script) async => script == tablesScript ? periods[period] : false,
    send: (call, arguments) async {
      period = arguments['range']! as int;
      return {'state': 'submitted'};
    },
    stop: () async {},
    direct: () => true,
    directFailed: () {},
  );
  for (var i = 0; i < 20 && !reader.done; i++) {
    await reader.step();
  }
  expect(reader.complete, isTrue);
  return reader.rows;
}

(LedgerBook, String, String) _book() {
  final book = LedgerBook.fromJson(
    jsonDecode(File('test/fixtures/swift/swift-book.json').readAsStringSync()) as Map<String, dynamic>,
  );
  final account = book.accounts.firstWhere(
    (a) => a.archived != true && a.deleted != true && a.currencyCode == LedgerBook.baseCurrency,
  );
  return (book, account.ledgerId, account.id);
}

void main() {
  group('periods', () {
    test('equal purchases posted on two days are two, and fetching again adds nothing', () async {
      final periods = [_page(['甲店'], posted: '2031/12/02'), _page(['甲店'], posted: '2031/12/03')];
      final rows = await _read(periods);
      expect({for (final r in rows) r.id}, hasLength(2));
      expect(rows.where((r) => r.maybeRepeat == true), isEmpty);
      final (book, ledger, account) = _book();
      expect(book.importBankRows(rows, ledger, account), 2);
      expect(book.importBankRows(await _read(periods), ledger, account), 0);
    });

    test('the same page or an overlap is counted once, whatever the numbering', () async {
      for (final posted in ['', '2031/12/02']) {
        final same = _page(['甲店', '甲店'], posted: posted);
        final once = await _read([same]);
        expect([for (final r in await _read([same, same])) r.id], [for (final r in once) r.id]);
      }
      final rows = await _read([
        _page(['乙店', '甲店'], posted: '2031/12/02'),
        _page(['甲店', '丙店'], posted: '2031/12/02'),
      ]);
      expect([for (final r in rows) r.summary], ['刷卡 乙店', '刷卡 甲店', '刷卡 丙店']);
    });

    test('unposted and posted alike: the extra one waits for the user', () async {
      final rows = await _read([_page(['甲店']), _page(['甲店'], posted: '2031/12/02')]);
      expect([for (final r in rows) r.maybeRepeat], [null, true]);
      final (book, ledger, account) = _book();
      expect(book.importBankRows(rows, ledger, account, skip: {rows.last.id}), 1);
      final waiting = PendingImports()..addRows([rows.last], account, book);
      expect(PendingImports.fromJson(waiting.toJson()).bank.single.row.maybeRepeat, isTrue);
      // A line already waiting is marked by the fetch that doubts it.
      final plain = BankParse.cardPurchases(_page(['甲店']));
      final list = PendingImports()..addRows(plain, account, _book().$1);
      list.addRows([BankRow.fromJson({...plain.single.toJson(), 'maybeRepeat': true})], account, _book().$1);
      expect(list.bank.single.row.maybeRepeat, isTrue);
    });
  });

  test('a normal send gets its own wait, once per try', () async {
    var clock = DateTime(2031);
    final reader = CardStatementReader(
      ranges: [0],
      now: () => clock,
      eval: (script) async => false,
      send: (call, arguments) async => {'state': 'submitted'},
      stop: () async {},
      direct: () => true,
      directFailed: () {},
    );
    reader.alert('');
    final started = clock;
    clock = started.add(const Duration(seconds: 25));
    await reader.step();
    clock = started.add(const Duration(seconds: 50));
    expect(reader.overdue, isFalse);
    // The page refuses and is asked again: the wait is not restarted a second time.
    expect(reader.alert('查詢結果和查詢條件相符'), isTrue);
    await reader.step();
    await reader.step();
    clock = started.add(const Duration(seconds: 56));
    expect(reader.overdue, isTrue);
  });

  group('pending file', () {
    late Directory directory;
    late String path;
    setUp(() {
      directory = Directory.systemTemp.createTempSync('smb');
      path = '${directory.path}/pending.json';
    });
    tearDown(() => directory.deleteSync(recursive: true));

    test('one that cannot be decoded is kept under another name', () {
      File(path).writeAsStringSync('{"bank":[{"broken":1}]}');
      final inbox = PendingInbox(path);
      inbox.change((d) => d.discarded = ['x']);
      final aside = directory.listSync().whereType<File>().singleWhere((f) => f.path.contains('.broken-'));
      expect(aside.readAsStringSync(), '{"bank":[{"broken":1}]}');
      expect(PendingInbox(path).items.discarded, ['x']);
      inbox.clear();
      expect(directory.listSync().where((f) => f.path.contains('.broken-')), isEmpty);
    });

    test('one that cannot be read is not written over, and is merged once it can', () {
      // Reading this fails even for root.
      Link(path).createSync('/proc/self/mem');
      final inbox = PendingInbox(path);
      inbox.change((d) => d.discarded = ['new']);
      expect(FileSystemEntity.isLinkSync(path), isTrue);
      expect(inbox.items.discarded, ['new']);
      Link(path).deleteSync();
      File(path).writeAsStringSync('{"bank":[],"invoices":[],"discarded":["old"]}');
      inbox.change((d) {});
      expect(PendingInbox(path).items.discarded, ['old', 'new']);
    }, skip: Platform.isLinux ? false : 'needs /proc');
  });

  group('apart from the shipping app', () {
    tearDown(() => AppIdentity.bundleId = '');

    test('membership is open only under the test bundle id, a Team ID suffix allowed', () {
      const app = 'com.strawcoding.strawmoneybook2';
      for (final (id, open) in [
        ('', false),
        (app, false),
        ('$app.test', true),
        ('$app.test.ABCDE12345', true),
        // The shipping app, signed again or not.
        ('$app.ABCDE12345', false),
        ('$app.ABCDE12345.test', false),
        ('$app.test.ABCDE1234', false),
        ('$app.test.ABCDE123456', false),
        ('$app.test.abcde12345', false),
        ('$app.test.ABCDE12345.more', false),
        ('$app.test.widget', false),
        ('other.$app.test', false),
        // Installed by xtool.
        ('XTL-ABCDE12345.$app.test', true),
        ('XTL-ABCDE12345.$app', false),
        ('XTL-ABCDE12345.$app.ABCDE12345', false),
        ('XTL-ABCDE12345.$app.test.widget', false),
        ('XTL-.$app.test', false),
        ('XTL-abcde.$app.test', false),
        ('XTL-ABCDE12345$app.test', false),
        ('XTL-ABCDE12345.other.$app.test', false),
        ('x.XTL-ABCDE12345.$app.test', false),
      ]) {
        AppIdentity.bundleId = id;
        expect(AppIdentity.testApp.membershipUnlocked, open, reason: id);
        expect(AppIdentity.shipping.membershipUnlocked, isFalse, reason: id);
      }
    });

    test('the test app never offers Google Drive', () {
      expect(AppIdentity.testApp.googleDrive, isFalse);
    });

    test('iCloud is refused on a copy signed again', () {
      // Swift only runs on a device; this guards against the checks being dropped.
      final native = File('ios/Runner/Native.swift').readAsStringSync();
      expect(native, contains('Bundle.main.bundleIdentifier == info("SMBBundleID")'));
      expect(native, contains('withExtension: "mobileprovision"'));
      expect(File('ios/Runner/Info.plist').readAsStringSync(), contains('<key>SMBBundleID</key>'));
    });

    test('the services set the backup prefix and the audit link', () async {
      BackupFiles.prefix = 'x';
      auditScheme = 'x';
      SharedPreferences.setMockInitialValues({});
      final directory = Directory.systemTemp.createTempSync('smb');
      addTearDown(() => directory.deleteSync(recursive: true));
      Services(Settings(await SharedPreferences.getInstance()), '${directory.path}/StrawMoneyBook2');
      expect(BackupFiles.prefix, AppIdentity.current.backupPrefix);
      expect(auditScheme, AppIdentity.current.urlScheme);
    });

    test('keychain group and widget bundle id follow the one setting', () {
      const group = r'$(AppIdentifierPrefix)$(SMB_BUNDLE_ID).shared';
      const entry = '<key>SMBKeychainGroup</key>';
      for (final file in ['ios/Runner/Info.plist', 'ios/Widget/Info.plist']) {
        final text = File(file).readAsStringSync();
        expect(text.substring(text.indexOf(entry) + entry.length).trimLeft(), startsWith('<string>$group</string>'));
      }
      for (final file in ['ios/Runner/Runner.entitlements', 'ios/Widget/Widget.entitlements']) {
        expect(File(file).readAsStringSync(), contains('<string>$group</string>'), reason: file);
      }
      final project = File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
      expect(RegExp(r'PRODUCT_BUNDLE_IDENTIFIER = "\$\(SMB_BUNDLE_ID\)\.widget";').allMatches(project), hasLength(3));
    });
  });
}
