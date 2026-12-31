/// Reading the debit card statement page, one period at a time. Kept apart from the web view so that
/// the waiting, reloading and giving up can be tested.
library;

import '../../core/ledger_book.dart';
import '../app_log.dart';
import 'scripts.dart';
import 'web.dart';

class CardStatementReader {
  /// [ranges] are the values of the page's 期別 box (0 to 3), in order and never empty.
  CardStatementReader({
    required this.ranges,
    required this.eval,
    required this.send,
    required this.stop,
    required this.direct,
    required this.directFailed,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       range = ranges.first;

  final List<int> ranges;
  final Future<Object?> Function(String script) eval;
  final Future<Map<String, dynamic>> Function(String call, Map<String, Object?> arguments) send;

  /// Gives up on a load that is still going.
  final Future<void> Function() stop;

  /// Whether the query may still be sent in the background.
  final bool Function() direct;
  final void Function() directFailed;
  final DateTime Function() _now;

  /// How long one try at the page may take, and how often it is loaded again.
  static const patience = Duration(seconds: 30);
  static const maxRetries = 2;

  /// The period being read.
  int range;
  /// The card tables of every period read so far.
  final _read = <List<List<String>>>[];

  List<BankRow> get rows => BankParse.cardPurchases(_read);
  var done = false;

  /// Every picked period was read.
  var complete = false;

  var _submitted = false, _reload = false;

  /// The wait has been restarted by a send in this try.
  var _restarted = false;

  /// The bank said it is busy: nothing is asked until the page is loaded again.
  var _busy = false;

  /// The bank refused because the page already shows the period asked for.
  var _same = false;
  var _tries = 0, _opens = 0, _retries = 0;
  DateTime? _started;

  bool get overdue => !done && _started != null && _now().difference(_started!) > patience;

  /// Takes the page's "already showing" warning; false for any other message.
  bool alert(String message) {
    if (done || _started == null || !message.contains('查詢結果和查詢條件相符')) return false;
    _same = true;
    return true;
  }

  /// Nothing to read: there is no account to put it in.
  void skip() => done = complete = true;

  /// The run is over; what was read is all there will be.
  void giveUp() => done = true;

  /// One step per call: open the statement page, then ask for each picked period.
  Future<void> step() async {
    if (done) return;
    _started ??= _now();
    if (_busy || _reloadShown()) return;
    _tries++;
    if (_submitted) {
      await eval('window.__smbFresh = true');
      final tables = PortalWeb.tables(await eval(tablesScript));
      var answered = BankParse.hasCardStatement(tables);
      // A period without purchases may come back as a plain "no data" page.
      if (!answered && _tries > 2) answered = await eval(nothingFoundScript) == true;
      if (answered) return _take(tables);
      if (await eval(hostBusyScript) == true) _hold();
      return;
    }
    final answer = await send('($cardScript)(range, open, direct, reload)', {
      'range': range,
      'open': _opens == 0,
      'direct': direct(),
      'reload': _reload,
    });
    if (_reloadShown()) return;
    switch (answer['state']) {
      case 'submitted':
        _submitted = true;
        _tries = 0;
        // The query may follow a load that took most of the wait; it gets its own, once per try,
        // so that a page refusing again and again still runs out.
        if (!_restarted) {
          _restarted = true;
          _started = _now();
        }
      case 'busy':
        _hold();
      case 'answer':
        final tables = PortalWeb.tables(answer['tables']);
        if (BankParse.hasCardStatement(tables) || answer['empty'] == true) {
          _take(tables);
        } else {
          directFailed();
          AppLog.write('華南直接查詢讀不到刷卡紀錄，表格結構：${BankParse.layout(tables)}');
        }
      case 'opened':
        _opens++;
        _reload = false;
      case 'login':
        done = true;
    }
  }

  /// Loads the statement page afresh, or gives up after the second reload.
  Future<void> retry() async {
    if (done) return;
    if (_retries < maxRetries) {
      _retries++;
      _busy = _same = _submitted = _restarted = false;
      _tries = _opens = 0;
      _reload = true;
      _started = _now();
      AppLog.write('華南刷卡紀錄沒有結果，重新載入（第 $_retries 次）');
      await stop();
      return;
    }
    final tables = PortalWeb.tables(await eval(tablesScript));
    final page = await eval(cardShapeScript) ?? '';
    AppLog.write('華南刷卡紀錄讀取失敗（期別 $range，已送出 $_submitted），頁面：$page，表格結構：${BankParse.layout(tables)}');
    done = true;
  }

  /// Loads the page again in about 5 seconds, counted as one of the two reloads.
  void _hold() {
    AppLog.write('華南主機忙碌中（期別 $range），稍後重新載入');
    _busy = true;
    _started = _now().subtract(patience - const Duration(seconds: 5));
  }

  /// A page that already shows the period has to be loaded afresh before it takes the query.
  bool _reloadShown() {
    if (!_same) return false;
    _same = _submitted = false;
    _opens = 0;
    _reload = true;
    return true;
  }

  /// One period of the statement has been read.
  void _take(List<List<List<String>>> tables) {
    _read.addAll(BankParse.unseenCardTables(_read, tables));
    _submitted = _reload = _busy = _same = _restarted = false;
    _tries = _opens = _retries = 0;
    _started = null;
    final next = ranges.where((r) => r > range).firstOrNull;
    if (next != null) {
      range = next;
    } else {
      done = complete = true;
    }
  }
}
