/// The bank screen's driver against a stand-in web view: the page's warnings, the time limit and
/// the card-statement-only run.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:strawmoneybook2/app/services.dart';
import 'package:strawmoneybook2/app/store.dart';
import 'package:strawmoneybook2/app/sync/bank.dart';
import 'package:strawmoneybook2/app/sync/scripts.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

const _statement = [
  [
    ['No.', '消費日', '入帳日', '消費明細', '新臺幣金額'],
    ['1', '2031/12/01', '', '測試商店', '120'],
  ],
];

/// What the bank page answers.
class _Bank {
  /// The `range` of every card query, and whether an account statement was ever submitted.
  final cardQueries = <int>[];
  var accountSubmits = 0, stops = 0;
  var cardAnswer = 'submitted';
  Object? tables = _statement;
  _Controller? page;
}

class _Platform extends WebViewPlatform {
  _Platform(this.bank);
  final _Bank bank;

  @override
  PlatformWebViewController createPlatformWebViewController(PlatformWebViewControllerCreationParams params) =>
      bank.page = _Controller(params, bank);

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(PlatformNavigationDelegateCreationParams params) =>
      _Delegate(params);

  @override
  PlatformWebViewCookieManager createPlatformCookieManager(PlatformWebViewCookieManagerCreationParams params) =>
      _Cookies(params);
}

class _Cookies extends PlatformWebViewCookieManager {
  _Cookies(super.params) : super.implementation();

  @override
  Future<bool> clearCookies() async => true;
}

class _Delegate extends PlatformNavigationDelegate {
  _Delegate(super.params) : super.implementation();
  PageEventCallback? finished;

  @override
  Future<void> setOnNavigationRequest(NavigationRequestCallback onNavigationRequest) async {}
  @override
  Future<void> setOnPageStarted(PageEventCallback onPageStarted) async {}
  @override
  Future<void> setOnPageFinished(PageEventCallback onPageFinished) async => finished = onPageFinished;
  @override
  Future<void> setOnUrlChange(UrlChangeCallback onUrlChange) async {}
  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback onWebResourceError) async {}
}

class _Controller extends PlatformWebViewController {
  _Controller(super.params, this.bank) : super.implementation();
  final _Bank bank;
  _Delegate? delegate;
  void Function(JavaScriptAlertDialogRequest)? alert;
  final channels = <String, void Function(JavaScriptMessage)>{};

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}
  @override
  Future<void> setPlatformNavigationDelegate(PlatformNavigationDelegate handler) async =>
      delegate = handler as _Delegate;
  @override
  Future<void> setOnJavaScriptAlertDialog(Future<void> Function(JavaScriptAlertDialogRequest) callback) async =>
      alert = callback;
  @override
  Future<void> setOnJavaScriptConfirmDialog(Future<bool> Function(JavaScriptConfirmDialogRequest) callback) async {}
  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams params) async =>
      channels[params.name] = params.onMessageReceived;
  @override
  Future<void> loadRequest(LoadRequestParams params) async => delegate?.finished?.call('${params.uri}');
  @override
  Future<void> clearCache() async {}
  @override
  Future<void> clearLocalStorage() async {}

  @override
  Future<void> runJavaScript(String javaScript) async {
    if (javaScript == 'window.stop()') bank.stops++;
    final id = RegExp(r'smbReply.postMessage\(JSON.stringify\(\{id: "(\d+)", r').firstMatch(javaScript)?.group(1);
    if (id == null) return;
    Map<String, Object?> answer;
    if (javaScript.contains('const cfg = ')) {
      if (javaScript.contains('"submit":true')) bank.accountSubmits++;
      answer = {
        'state': 'form',
        'accounts': [
          ['001', '測試帳戶'],
        ],
      };
    } else {
      bank.cardQueries.add(int.parse(RegExp(r'const range = (\d+);').firstMatch(javaScript)![1]!));
      answer = {'state': bank.cardAnswer};
    }
    channels['smbReply']!(JavaScriptMessage(message: jsonEncode({'id': id, 'r': answer})));
  }

  @override
  Future<Object> runJavaScriptReturningResult(String javaScript) async {
    if (javaScript.contains(tablesScript.replaceFirst(RegExp(r';\s*$'), '').trim())) return jsonEncode(bank.tables);
    return 'false';
  }
}

void main() {
  late Directory directory;
  late _Bank bank;
  late Services services;
  late BookStore store;
  var clock = DateTime(2031, 12, 31, 12);

  Future<BankPortal> open({bool quiet = false}) async {
    directory = Directory.systemTemp.createTempSync('smb');
    addTearDown(() => directory.deleteSync(recursive: true));
    bank = _Bank();
    WebViewPlatform.instance = _Platform(bank);
    SharedPreferences.setMockInitialValues({'membership.member': true});
    services = Services(Settings(await SharedPreferences.getInstance()), '${directory.path}/StrawMoneyBook2');
    Directory('${directory.path}/StrawMoneyBook2').createSync();
    File('test/fixtures/swift/swift-book.json').copySync('${directory.path}/StrawMoneyBook2/ledger.json');
    store = BookStore('${directory.path}/StrawMoneyBook2', isMember: () => true);
    services.sync.state.setDate('bank.hncb.first', DateTime(2031, 12));
    services.sync.state.set('bank.hncb.map', {'001': store.activeAccounts.first.id});
    final portal = BankPortal(services.sync, store, quiet: quiet, now: () => clock);
    addTearDown(portal.dispose);
    await pumpEventQueue();
    return portal;
  }

  Future<void> tick(BankPortal portal) async {
    await portal.tick();
    await pumpEventQueue();
  }

  test('reads only the card statement and keeps what it found', () async {
    final portal = await open();
    for (var i = 0; i < 6 && !portal.finished; i++) {
      await tick(portal);
    }
    expect(portal.finished, isTrue);
    expect(portal.problem, isNull);
    expect(bank.accountSubmits, 0);
    expect(bank.cardQueries, [0]);
    expect([for (final l in services.sync.pending.items.bank) l.row.summary], ['刷卡 測試商店']);
  });

  test('the already-showing warning is swallowed, any other is shown', () async {
    final portal = await open();
    bank.tables = <Object>[];
    await tick(portal);
    bank.page!.alert!(const JavaScriptAlertDialogRequest(message: '目前查詢結果和查詢條件相符', url: ''));
    expect(portal.status, isNot(contains('相符')));
    bank.page!.alert!(const JavaScriptAlertDialogRequest(message: '系統維護中', url: ''));
    expect(portal.status, '系統維護中');
  });

  test('gives up after two reloads, and a run cut short keeps the periods already read', () async {
    final portal = await open(quiet: true);
    services.sync.state.cardRanges = [0, 1];
    await portal.reload();
    for (var i = 0; i < 8 && !bank.cardQueries.contains(1); i++) {
      await tick(portal);
      if (bank.cardQueries.isNotEmpty) bank.tables = bank.cardQueries.last == 1 ? <Object>[] : _statement;
    }
    bank.tables = <Object>[];
    for (var i = 0; i < 2; i++) {
      clock = clock.add(const Duration(seconds: 31));
      await tick(portal);
      expect(portal.finished, isFalse);
    }
    expect(bank.stops, 2);
    expect(services.sync.pending.items.bank, isEmpty);
    portal.keepCards();
    expect(services.sync.pending.items.bank, hasLength(1));
    expect(portal.problem, isNotNull);
    portal.keepCards();
    expect(services.sync.pending.items.bank, hasLength(1));
  });

  test('a page that never answers ends the run', () async {
    final portal = await open(quiet: true);
    bank.tables = <Object>[];
    await tick(portal);
    for (var i = 0; i < 3; i++) {
      clock = clock.add(const Duration(seconds: 31));
      await tick(portal);
    }
    expect(portal.finished, isTrue);
    expect(portal.problem, isNotNull);
    expect(bank.stops, 2);
  });
}
