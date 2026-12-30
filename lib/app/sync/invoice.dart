/// 電子發票: collects invoices from the government platform's own query responses.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/ledger_book.dart';
import '../../core/sync_timing.dart';
import '../app_log.dart';
import '../l10n.dart';
import '../store.dart';
import 'center.dart';
import 'scripts.dart';
import 'web.dart';

class InvoicePortal extends ChangeNotifier {
  InvoicePortal(this.center) {
    web = PortalWeb(
      allows: (url) => url.scheme == 'https',
      onError: (message) {
        status = web.connectionError(message);
        _notify();
      },
      onFinished: _hook,
      channels: {'smbInvoices': _received},
    );
    _start = _lastRun ?? _firstChosen ?? DateTime(DateTime.now().year, DateTime.now().month);
    needsStart = _lastRun == null && _firstChosen == null;
    _seen = center.settingsStamp;
    web.load(login);
  }

  static const login = 'https://www.einvoice.nat.gov.tw/accounts/login/mw';
  final SyncCenter center;
  late final PortalWeb web;

  /// The platform keeps about six months.
  static DateTime get earliest => DateTime(DateTime.now().year, DateTime.now().month - 5);

  List<EInvoice> invoices = [];
  String status = T('正在連線…');

  /// The picture code (base64 PNG) when it is on the page.
  String? captcha;
  var finished = false, needsStart = true, needsConfirm = false;

  /// The query page was not recognised: the website is shown for the user to press 查詢.
  var needsHelp = false;

  /// Some month was not answered: the next sync asks from the same day again.
  var incomplete = false;

  late DateTime _start;
  DateTime? _picked;
  late String _seen;
  var _filled = false, _queried = false, _directTried = false, _disposed = false, _ticking = false;
  var _codeTries = 0, _waited = 0, _month = 0, _clicks = 0, _stuck = 0, _answers = 0, _answersAsked = 0;
  String? _codeTried;

  DateTime? get _lastRun => center.state.date('einvoice.last');
  DateTime? get _firstChosen => center.state.date('einvoice.first');

  DateTime get start => _start;
  set start(DateTime day) {
    _start = day;
    _picked = day;
    if (_lastRun == null) center.state.setDate('einvoice.first', day);
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    web.forget();
    super.dispose();
  }

  /// Only the government platform may be scripted or hand over invoices.
  bool get _onSite {
    final url = web.url;
    return url != null &&
        url.scheme == 'https' &&
        (url.host == 'einvoice.nat.gov.tw' || url.host.endsWith('.einvoice.nat.gov.tw'));
  }

  /// The page's own requests are watched; installed again after every load.
  Future<void> _hook() async {
    if (!_onSite) return;
    // Put in directly: a page may forbid eval. The flag is set only once the script has run.
    await web.run('if (!window.__smbHooked) {\n$invoiceHookScript\n;window.__smbHooked = true; }');
    await web.run('if (!window.__smbCaptured) {\n$invoiceCaptureScript\n;window.__smbCaptured = true; }');
  }

  void _received(String text) {
    if (!_onSite) return;
    if (text.contains('"content"')) _answers++;
    _add(parseInvoices(text));
  }

  void _add(List<EInvoice> found) {
    final known = {for (final i in invoices) i.number};
    final fresh = [
      for (final i in found)
        if (known.add(i.number)) i,
    ];
    if (fresh.isEmpty) return;
    invoices = [...invoices, ...fresh]..sort((a, b) => b.dayKey.compareTo(a.dayKey));
    _notify();
  }

  void confirmStart() {
    _picked = _start;
    center.state.setDate('einvoice.first', _start);
    needsStart = false;
    _notify();
  }

  void confirmLogin() {
    center.vault.clearGate('einvoice');
    needsConfirm = false;
    _codeTries = 0;
    _codeTried = null;
    _notify();
  }

  void _signedIn() {
    needsConfirm = false;
    center.vault.clearGate('einvoice');
  }

  void markSynced() => center.state.setDate('einvoice.last', DateTime.now());

  void restartIfChanged() {
    if (_seen == center.settingsStamp) return;
    _seen = center.settingsStamp;
    reload();
  }

  Future<void> reload() async {
    _filled = _queried = finished = _directTried = needsHelp = incomplete = needsConfirm = false;
    _clicks = _month = _codeTries = _stuck = _answers = _answersAsked = 0;
    captcha = _codeTried = null;
    status = T('正在連線…');
    _notify();
    await web.load(login);
  }

  /// Fills the login, then opens the carrier query and runs it (SMB `NatGovEInvoiceAutomation`).
  Future<void> tick() async {
    if (_ticking || _disposed || web.loading || !_onSite) return;
    _ticking = true;
    try {
      await _hook();
      await _step();
    } finally {
      _ticking = false;
      _notify();
    }
  }

  Future<void> _step() async {
    if (await web.eval("!!document.querySelector('#mobile_phone')") == true) {
      _queried = finished = _directTried = needsHelp = false;
      _clicks = _month = _stuck = 0;
      if (!_filled && center.automation.login && center.vault.has('einvoice')) {
        _filled = true;
        final fields = await center.vault.load('einvoice');
        if (fields != null && fields.length == 2) {
          await web.eval('($invoiceFillScript)(${jsonEncode(fields)})');
          status = T('帳密已填好，請輸入驗證碼並按登入。');
        }
      }
      if (_filled) {
        captcha = await web.picture("img[alt*='驗證'], img[src^='data:image'], img[src*='captcha']");
        await _enterCode();
      }
      return;
    }
    captcha = null;
    // Proof of being in: the page asked for invoices. A blank or error page is not.
    final asked = await web.eval('!!window.__smbApi') == true;
    if (invoices.isNotEmpty || asked) _signedIn();
    if (!center.automation.sync || finished || needsStart) return;
    // Once the page has asked for invoices itself, every month is asked for the same way.
    if (!_directTried && asked) {
      _directTried = true;
      if (await _queryDirect()) {
        needsHelp = false;
        finished = true;
        return;
      }
    }
    if (needsHelp) {
      // The user queries by hand; once something has arrived, carry on as usual.
      if (invoices.isNotEmpty) {
        _waited++;
        // Only the dates on the page were asked for.
        if (_waited >= 6) incomplete = finished = true;
      }
      return;
    }
    String roc(CivilDate d) =>
        '${'${d.year - 1911}'.padLeft(3, '0')}/${'${d.month}'.padLeft(2, '0')}/${'${d.day}'.padLeft(2, '0')}';
    final ranges = [
      for (final r in _ranges()) [roc(r.start), roc(r.end)],
    ];
    if (_queried) {
      // Give the platform's answer time to arrive before the next month.
      _waited++;
      if (_waited < 6) return;
      if (_answers == _answersAsked) {
        if (_waited < 20) return;
        incomplete = true;
      }
      _month++;
      if (_month >= ranges.length) {
        finished = true;
        return;
      }
      _queried = false;
      _clicks = 0;
    }
    _answersAsked = _answers;
    final result = await web.eval('($invoiceClickScript)(${jsonEncode([ranges[_month], _clicks < 3])})') as String?;
    if (result == 'queried' || result == 'pressed' || result == 'clicked') _signedIn();
    if (result == 'queried') {
      _queried = true;
      _waited = 0;
      status = T('已送出查詢');
    } else if (result == 'pressed') {
      // Pressed 查詢 without knowing the date fields, so there is only the one query.
      _queried = true;
      _waited = 0;
      _month = ranges.length - 1;
      incomplete = true;
      status = T('已送出查詢');
    } else if (result == 'clicked') {
      _clicks++;
    } else if (_filled) {
      _stuck++;
      if (_stuck == 8) {
        needsHelp = true;
        _waited = 0;
        status = T('認不出查詢頁。請在下方網頁按「查詢」，查到的發票會自動收下。');
        AppLog.write('發票查詢頁結構：${await web.eval(invoiceShapeScript) ?? ''}');
      }
    }
  }

  /// Reads a new picture code and logs in with it; only after the saved login was filled in.
  Future<void> _enterCode() async {
    final picture = captcha;
    if (_codeTries >= 3 ||
        !center.automation.sync ||
        !center.automation.login ||
        !center.vault.has('einvoice') ||
        needsConfirm ||
        picture == null ||
        picture == _codeTried) {
      return;
    }
    // Another try only when the site says the picture code was wrong, never the password.
    final wrongCode =
        _codeTries > 0 && await web.eval('/驗證碼.{0,8}(錯|不正確|不符|有誤)/.test(document.body.innerText)') == true;
    if (center.vault.blocked('einvoice') && !wrongCode) {
      needsConfirm = true;
      status = T('上次登入沒有成功。請確認帳密後再送出。');
      return;
    }
    _codeTried = picture;
    _codeTries++;
    final code = await center.readCode(picture);
    if (code.length < 4 || code.length > 8) return;
    status = T('驗證完成，正在登入並同步…');
    AppLog.write('發票自動輸入驗證碼（第 $_codeTries 次）');
    center.vault.attempt('einvoice');
    await submit(code);
  }

  /// All months and all pages of each, without pressing anything. false: carry on by clicking.
  Future<bool> _queryDirect() async {
    status = T('查詢中…');
    final months = [
      for (final r in _ranges()) ['${r.start}', '${r.end}'],
    ];
    final result = await web.callAsync(invoiceQueryScript, {'ranges': months});
    final pages = (result['pages'] as List?)?.cast<String>();
    final found = pages == null ? null : [for (final p in pages) ...parseInvoices(p)];
    // Nothing at all although the page itself got some: the request was not understood.
    if (found == null || (found.isEmpty && (invoices.isNotEmpty || pages!.isNotEmpty))) {
      AppLog.write('發票直接查詢失敗：${result['why'] ?? '無結果'}');
      return false;
    }
    _add(found);
    AppLog.write('發票直接查詢 ${months.length} 個月，${found.length} 張');
    return true;
  }

  Future<void> submit(String code) async {
    captcha = null;
    await web.eval('''
(function(code){ var el = document.querySelector('#captcha'), b = document.querySelector('#submitBtn');
  if (!el || !b) return;
  el.value = code; el.dispatchEvent(new Event('input', {bubbles: true})); el.dispatchEvent(new Event('change', {bubbles: true}));
  b.click(); })(${jsonEncode(code)})''');
  }

  /// The months to query. Without a date set by the user it starts two days before the last sync,
  /// because shops may upload late.
  List<DayRange> _ranges() {
    var since = _picked ?? _lastRun?.subtract(const Duration(days: 2)) ?? _firstChosen ?? _start;
    if (since.isBefore(earliest)) since = earliest;
    return SyncRange.months(taipeiDay(since), taipeiDay(DateTime.now()));
  }

  /// Once the user has imported by hand, later invoices go to the same account and category.
  /// Returns how many were booked.
  int autoImport(BookStore store) {
    final accountId = center.state.string('einvoice.account'), categoryId = center.state.string('einvoice.category');
    if (!center.automation.write ||
        accountId == null ||
        categoryId == null ||
        !store.activeAccounts.any((a) => a.id == accountId)) {
      return 0;
    }
    // What a bank or card seems to have booked waits for the user instead.
    final doubtful = store.book.doubtfulInvoices(invoices);
    final fresh = [
      for (final i in center.pending.items.wantedInvoices(invoices))
        if (!store.book.hasInvoice(i.number) && !doubtful.contains(i.number)) i,
    ];
    if (fresh.isEmpty) return 0;
    final ledgerId = store.activeLedgerId;
    if (!store.run((b) => b.importInvoices(fresh, ledgerId, accountId, categoryId, learn: center.automation.learn))) {
      store.takeError();
      return 0;
    }
    status = T('已自動匯入 {0} 張發票', [fresh.length]);
    _notify();
    return fresh.length;
  }
}
