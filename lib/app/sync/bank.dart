/// 華南銀行: fills the saved login, waits for the human check, then asks for each account's lines.
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../core/ledger_book.dart';
import '../../core/sync_timing.dart';
import '../app_log.dart';
import '../l10n.dart';
import '../store.dart';
import 'card_statement.dart';
import 'center.dart';
import 'scripts.dart';
import 'web.dart';

typedef BankAccount = ({String id, String name});

/// Lines to be confirmed before they are booked.
class ImportPreview {
  const ImportPreview(this.rows, {this.bankAccount, this.accountId = '', this.card, this.remember});
  final List<BankRow> rows;
  final String? bankAccount;
  final String accountId;
  final TransitCard? card;

  /// Where to keep the account chosen for this source.
  final String? remember;
}

class BankPortal extends ChangeNotifier {
  /// [now] is only for tests of the statement page's time limit.
  BankPortal(this.center, this.store, {this.quiet = false, Future<bool> Function(String)? onConfirm, this.now}) {
    web = PortalWeb(
      allows: (url) => url.scheme == 'https' && _isBank(url.host),
      onError: (message) {
        status = web.connectionError(message);
        AppLog.write('華南連線失敗：$message');
        _notify();
      },
      onAlert: (message) {
        // Closed without a word: there is nothing for the user to decide.
        if (_cards.alert(message)) return;
        if (!quiet) {
          status = message;
          _notify();
        }
      },
      onConfirm: quiet ? null : onConfirm,
      onFinished: () => _filled = false,
    );
    _start =
        center.state.date('bank.hncb.lastRun') ??
        center.state.date('bank.hncb.first') ??
        DateTime(DateTime.now().year, DateTime.now().month);
    needsStart = center.state.date('bank.hncb.lastRun') == null && center.state.date('bank.hncb.first') == null;
    _seen = center.settingsStamp;
    web.load(_login);
  }

  final SyncCenter center;
  final BookStore store;
  final DateTime Function()? now;

  /// Running behind the app: the site's messages are answered without being shown.
  final bool quiet;
  late final PortalWeb web;

  static const _login =
      'https://netbank.hncb.com.tw/netbank/servlet/TrxDispatcher'
      '?Recognition=private&state=prompt&target=InsAnTr&trx=com.lb.wibc.trx.Login';

  /// For now a run reads only the card statement, for the periods the user picked; the account
  /// statements are kept for a later step.
  static const cardOnly = true;

  static bool _isBank(String host) => host == 'hncb.com.tw' || host.endsWith('.hncb.com.tw');

  /// How far back the date can be set.
  static DateTime get earliest {
    final now = DateTime.now();
    return DateTime(now.year - 1, now.month, now.day);
  }

  String status = T('正在連線…');
  ImportPreview? preview;
  var needsMapping = false;
  var verifying = false, verified = false, finished = false;

  /// The saved login did not get in last time: it is sent again only when the user says so.
  var needsConfirm = false;
  var needsStart = true;
  List<BankAccount> bankAccounts = [];
  var added = 0;

  /// Why this run did not get everything, for the sync that runs unseen.
  String? problem;

  late DateTime _start;
  DateTime? _picked;
  late String _seen;
  var _disposed = false, _ticking = false;

  /// The day the date field shows.
  DateTime get start => _start;
  set start(DateTime day) {
    _start = day;
    _picked = day;
    // Kept even if this run fails or is closed half way.
    if (center.state.date('bank.hncb.lastRun') == null) center.state.setDate('bank.hncb.first', day);
    _notify();
  }

  var _idle = 0, _part = 0, _waited = 0, _clicks = 0;
  var _collected = <BankRow>[];
  var _filled = false;

  /// The saved login is in the page's boxes; without it the page is left as it is.
  var _entered = false;

  /// Submit once after the user completes Turnstile; the challenge itself stays user-operated.
  var _verificationSubmitted = false;
  var _asked = false;
  String? _queried;

  /// Set once a background request has failed; the page is then submitted the ordinary way.
  var _directOff = false;
  final _done = <String>{};

  // The debit card statement page.
  late CardStatementReader _cards = _newReader();

  /// Where the card's purchases go, and the first day wanted.
  ({String bank, String since})? _cardAccount;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    web.forget();
    super.dispose();
  }

  void confirmStart() {
    _picked = _start;
    center.state.setDate('bank.hncb.first', _start);
    needsStart = false;
    _notify();
  }

  void confirmLogin() {
    center.vault.clearGate('hncb');
    needsConfirm = false;
    _notify();
  }

  /// Starts over when the saved login or the switches changed while another screen was up.
  void restartIfChanged() {
    if (_seen == center.settingsStamp) return;
    _seen = center.settingsStamp;
    reload();
  }

  Map<String, String> get mapping => center.state.map('bank.hncb.map');

  void synced(String bankAccount) => markSynced(center, bankAccount);

  static void markSynced(SyncCenter center, String bankAccount) {
    center.state.setDate('bank.hncb.last.$bankAccount', DateTime.now());
    center.state.setDate('bank.hncb.lastRun', DateTime.now());
  }

  void map(Map<String, String> picked) {
    // Unpicked accounts are stored as "" so the question is not asked again.
    center.state.set('bank.hncb.map', {for (final a in bankAccounts) a.id: picked[a.id] ?? ''});
    needsMapping = false;
    _notify();
  }

  void cancelMapping() {
    needsMapping = false;
    _notify();
  }

  void resetMapping() {
    center.state.forgetBankMapping();
    needsStart = true;
    _done.clear();
    _part = 0;
    _collected = [];
    _resetCards();
    _clicks = 0;
    _asked = false;
    _notify();
  }

  Future<void> reload() async {
    _queried = null;
    _done.clear();
    _clicks = added = _idle = _part = 0;
    _collected = [];
    _filled = _entered = _verificationSubmitted = finished = verifying = needsConfirm = false;
    problem = null;
    _resetCards();
    status = T('正在連線…');
    _notify();
    await web.load(_login);
  }

  /// One step of the script per call: fill the login, open the inquiry, query, read.
  Future<void> tick() async {
    if (_ticking || _disposed || preview != null || needsMapping) return;
    // Checked before waiting on the page, so that one that never finishes loading is retried too.
    final overdue = center.automation.sync && _cards.overdue;
    final host = web.url?.host;
    if (!overdue && (host == null || !_isBank(host) || web.loading)) return;
    _ticking = true;
    try {
      if (overdue) {
        await _advanceCards((cards) => cards.retry());
        if (_cards.done) finished = true;
      } else {
        await _step();
      }
    } finally {
      _ticking = false;
      _notify();
    }
  }

  Future<void> _step() async {
    if (_queried case final account?) return _readResult(account);
    final syncing = center.automation.sync;
    if (cardOnly && syncing && _cardAccount != null && !finished) return _readCardsOnly();
    final mapped = mapping;
    final next = !syncing || needsStart
        ? null
        : bankAccounts.where((a) => (mapped[a.id] ?? '').isNotEmpty && !_done.contains(a.id)).firstOrNull;
    DayRange? range;
    if (next != null) {
      final windows = _windows(next.id);
      range = windows[min(_part, windows.length - 1)];
    }
    if (syncing && !cardOnly && next == null && _done.isNotEmpty && !finished) {
      if (!_cards.done) return _readCards();
      finished = true;
    }
    // ROC year, month, day of both ends, as the bank's form wants them.
    List<int> roc(CivilDate d) => [d.year - 1911, d.month, d.day];
    final step = await _send('($bankStepScript)(cfg)', {
      'cfg': {
        'submit': !cardOnly && next != null,
        'account': next?.id ?? '',
        'direct': !_directOff,
        'start': range == null ? [] : roc(range.start),
        'end': range == null ? [] : roc(range.end),
        'click': syncing && !finished && _clicks < 8,
      },
    });
    switch (step['state']) {
      case 'login':
        _done.clear();
        added = _clicks = _part = _idle = 0;
        finished = false;
        _collected = [];
        _resetCards();
        await _fill();
        final check = _entered ? await web.eval(turnstileScript) as String? ?? 'none' : 'none';
        verifying = _entered;
        verified = check != 'wait';
        if (check == 'ok' && !_verificationSubmitted && center.vault.blocked('hncb')) {
          needsConfirm = true;
          status = T('上次登入沒有成功。請確認帳密後再送出。');
        } else if (check == 'ok' && !_verificationSubmitted) {
          _verificationSubmitted = true;
          center.vault.attempt('hncb');
          status = T('驗證完成，正在登入並同步…');
          await submit();
        }
      case 'clicked':
        needsConfirm = false;
        center.vault.clearGate('hncb');
        verifying = false;
        _clicks++;
        status = T('正在開啟帳務查詢…');
      case 'form':
        needsConfirm = false;
        center.vault.clearGate('hncb');
        verifying = false;
        _idle = 0;
        if (!syncing) {
          status = T('自動同步已關閉：查詢後按「擷取本頁明細」。');
          break;
        }
        final found = <BankAccount>[
          for (final a in (step['accounts'] as List? ?? const []))
            if (a is List && a.length == 2 && '${a[0]}'.isNotEmpty) (id: '${a[0]}', name: '${a[1]}'),
        ];
        if (!listEquals([for (final a in bankAccounts) a.id], [for (final a in found) a.id])) bankAccounts = found;
        final current = mapping;
        if (found.isNotEmpty && found.every((a) => !current.containsKey(a.id)) && !_asked) {
          _asked = true; // cancelling does not bring it straight back
          needsMapping = true;
        }
        if (cardOnly && !needsStart && !needsMapping && !finished) await _readCardsOnly();
      case 'submitted':
        _queried = next?.id;
        _waited = 0;
        status = T('查詢中…');
      case 'answer':
        final account = next?.id;
        if (account == null) break;
        final tables = PortalWeb.tables(step['tables']);
        final found = BankParse.huaNan(tables);
        if (found.isEmpty && step['empty'] != true) {
          _directOff = true;
          AppLog.write('華南直接查詢讀不到明細，表格結構：${BankParse.layout(tables)}');
          break;
        }
        AppLog.write('華南直接查詢 ${found.length} 筆');
        verifying = false;
        _clicks = 0;
        await _take(found, failed: false, account: account);
      default:
        verifying = false;
        _idle++;
        if (_idle == 20 && !finished) {
          final inputs = await web.eval(
            "Array.from(document.querySelectorAll('input:not([type=hidden])')).map(function(e){return e.name}).join(',')",
          );
          AppLog.write('華南停在未知頁面：${web.url?.path ?? ''} 欄位=${inputs ?? ''}');
          status = T('找不到登入頁或明細頁。可按「重新連線」，或在右上角顯示網頁查看。');
        }
    }
  }

  /// Calls the bank page's own login handler after the user completes Turnstile.
  Future<void> submit() async {
    verifying = false;
    await web.eval("(typeof doSubmit === 'function') && (doSubmit(), true)");
  }

  Future<void> _fill() async {
    if (_filled || !center.automation.login || !center.vault.has('hncb')) {
      if (!_filled) status = T('請登入；可在右上角設定自動登入。');
      return;
    }
    _filled = true; // once per page visit
    final fields = await center.vault.load('hncb');
    final host = web.url?.host;
    if (fields == null || fields.length != 3 || host == null || !_isBank(host)) return;
    await web.eval('($bankFillScript)(${jsonEncode(fields)})');
    _entered = true;
    status = T('帳密已填好，請完成驗證後按登入。');
  }

  Future<void> _readResult(String account) async {
    final rows = await _rows(fresh: true);
    final empty = await web.eval(nothingFoundScript) == true;
    _waited++;
    if (rows.isEmpty && !empty && _waited <= 12) return;
    _queried = null;
    _clicks = 0;
    // No result after the handler ran here: try the page as it is next time.
    if (rows.isEmpty && !empty) _directOff = true;
    await _take(rows, failed: rows.isEmpty && !empty, account: account);
  }

  /// One period of one account has been read; books the account after its last period.
  Future<void> _take(List<BankRow> rows, {required bool failed, required String account}) async {
    _collected.addAll(rows);
    // Statements post about a week late, so a little before the last sync is asked for too.
    final since = center.state.date('bank.hncb.last.$account')?.subtract(const Duration(days: 10));
    final from = '${taipeiDay(_picked ?? since ?? center.state.date('bank.hncb.first') ?? _start)}';
    // A long range is asked for three months at a time.
    if (!failed && _part + 1 < _windows(account).length) {
      _part++;
      return;
    }
    final found = _collected;
    _collected = [];
    _part = 0;
    _done.add(account);
    // The card belongs to the account that shows card payments, else the first one.
    if ((mapping[account] ?? '').isNotEmpty &&
        (_cardAccount == null || found.any((r) => r.summary.contains('簽帳扣') || r.isCardRecord == true))) {
      _cardAccount = (bank: account, since: from);
    }
    if (failed) {
      problem = T('這一頁沒有找到交易明細');
      AppLog.write('華南自動查詢 0 筆，表格結構：${BankParse.layout(PortalWeb.tables(await web.eval(tablesScript)))}');
    }
    if (found.isEmpty) {
      if (!failed) synced(account);
      status = failed ? T('這一頁沒有找到交易明細') : T('這個帳戶沒有新明細');
      return;
    }
    _book(found, bankAccount: account, complete: !failed);
  }

  void _book(List<BankRow> found, {required String bankAccount, required bool complete}) {
    final accountId = mapping[bankAccount];
    if (accountId == null) return;
    final pending = center.pending;
    final unkept = T('待匯入清單無法儲存，下次同步會再試');
    if (center.automation.write && pending.ready) {
      final ledgerId = store.book.account(accountId)?.ledgerId ?? store.activeLedgerId;
      var count = 0;
      // What an invoice seems to have booked waits for the user instead.
      final wanted = {for (final r in pending.items.wanted(found, accountId)) r.id};
      final gone = {for (final r in found) r.id}.difference(wanted);
      final doubtful = {
        ...store.book.doubtfulRows(found),
        ...store.book.doubtfulTopUps(found, accountId),
        for (final r in found)
          if (r.maybeRepeat == true) r.id,
      };
      if (store.run(
        (b) => count = b.importBankRows(
          found,
          ledgerId,
          accountId,
          learn: center.automation.learn,
          skip: {...doubtful, ...gone},
        ),
      )) {
        final kept = pending.change(
          (d) => d.addRows(
            [
              for (final r in found)
                if (doubtful.contains(r.id)) r,
            ],
            accountId,
            store.book,
          ),
        );
        // An unfinished range is asked for again next time.
        if (complete && kept) synced(bankAccount);
        added += count;
        status = T('已自動匯入 {0} 筆', [added]);
        if (!kept) problem = status = unkept;
      } else {
        problem = store.takeError();
        status = problem!;
      }
    } else {
      // Entries already in the book still take the statement's date.
      final moved = store.book.clone()..redateCardEntries(found, accountId);
      if (moved.encode() != store.book.encode() && pending.ready) {
        store.run((b) => b.redateCardEntries(found, accountId));
      }
      final kept = pending.change((d) => d.addRows(found, accountId, store.book));
      // Kept on the phone from here on, so the next run can continue after it.
      if (complete && kept) synced(bankAccount);
      status = T('已放入暫存清單，共 {0} 筆待確認', [pending.items.count]);
      if (!kept) problem = status = unkept;
    }
  }

  void _resetCards() {
    _cards = _newReader();
    _cardAccount = null;
  }

  CardStatementReader _newReader() => CardStatementReader(
    ranges: center.state.cardRanges,
    eval: web.eval,
    send: _send,
    stop: web.stop,
    direct: () => !_directOff,
    directFailed: () => _directOff = true,
    now: now,
  );

  /// Card purchases go to the mapped account that already holds some, else the first mapped one.
  Future<void> _readCardsOnly() async {
    if (_cardAccount == null) {
      final current = mapping;
      final mapped = bankAccounts.where((a) => (current[a.id] ?? '').isNotEmpty).toList();
      final used = mapped.where(
        (bank) => store.book.transactions.any(
          (t) =>
              t.accountId == current[bank.id] &&
              t.id.startsWith('bank-hncb-') &&
              (t.note.startsWith('刷卡') || t.note.contains('簽帳扣')),
        ),
      );
      final account = (used.firstOrNull ?? mapped.firstOrNull)?.id;
      if (account == null) return;
      // The picked periods say how far back to go; a date set for this run still narrows them.
      _cardAccount = (bank: account, since: _picked == null ? '' : '${taipeiDay(_picked!)}');
    }
    if (!_cards.done) await _readCards();
    if (_cards.done) finished = true;
  }

  Future<void> _readCards() async {
    if (_cardAccount == null) return _cards.skip();
    status = T('讀取簽帳卡刷卡紀錄…');
    await _advanceCards((cards) => cards.step());
  }

  /// Runs one step of the reader and books what it got once it is through.
  Future<void> _advanceCards(Future<void> Function(CardStatementReader cards) act) async {
    final cards = _cards;
    final was = cards.done;
    await act(cards);
    // Started over while the page was answering.
    if (!identical(cards, _cards) || was || !cards.done) return;
    _finishCards(cards);
  }

  void _finishCards(CardStatementReader cards) {
    final target = _cardAccount;
    if (target == null) return;
    final found = [
      for (final r in cards.rows)
        if (r.dayKey.compareTo(target.since) >= 0) r,
    ];
    if (found.isNotEmpty) {
      _book(found, bankAccount: target.bank, complete: false);
    } else if (added == 0 && cards.complete) {
      status = T('刷卡紀錄沒有新明細');
    }
    if (!cards.complete) {
      problem = T('簽帳卡刷卡紀錄沒有讀完，下次同步會再試');
      status = problem!;
    }
  }

  /// Books what the statement periods read so far; for a run that is being given up.
  void keepCards() {
    if (_cards.done) return;
    _cards.giveUp();
    _finishCards(_cards);
  }

  Future<void> scrapeByHand() async {
    final found = await _rows();
    if (found.isEmpty) {
      status = T('找不到明細。已記錄頁面結構，請到 設定 → 執行紀錄 分享給開發者。');
    } else {
      preview = ImportPreview(found);
    }
    _notify();
  }

  void closePreview() {
    preview = null;
    _notify();
  }

  Future<List<BankRow>> _rows({bool fresh = false}) async {
    final host = web.url?.host;
    if (host == null || !_isBank(host)) return [];
    await web.eval('window.__smbFresh = $fresh');
    final tables = PortalWeb.tables(await web.eval(tablesScript));
    final rows = BankParse.huaNan(tables);
    // Without a real sample of the page, this is what a fix is made from. No contents.
    if (rows.isEmpty && !fresh) AppLog.write('華南擷取 0 筆，表格結構：${BankParse.layout(tables)}');
    return rows;
  }

  Future<Map<String, dynamic>> _send(String call, Map<String, Object?> arguments) async {
    final result = await web.callAsync('$bankSendScript\nreturn await $call;', arguments);
    if (result.isEmpty) _directOff = true;
    if (result['why'] case final why?) {
      _directOff = true;
      AppLog.write('華南直接查詢改用一般送出：$why');
    }
    return result;
  }

  List<DayRange> _windows(String account) {
    var since =
        _picked ?? center.state.date('bank.hncb.last.$account') ?? center.state.date('bank.hncb.first') ?? _start;
    if (since.isBefore(earliest)) since = earliest;
    return SyncRange.split(taipeiDay(since), taipeiDay(DateTime.now()), 89);
  }
}
