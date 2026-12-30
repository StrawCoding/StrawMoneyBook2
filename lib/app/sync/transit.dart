/// 電子票證: fills the saved card on the company's query page and reads the result. iPASS uses
/// reCAPTCHA, which is left to the user.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/ledger_book.dart';
import '../app_log.dart';
import '../l10n.dart';
import 'center.dart';
import 'scripts.dart';
import 'web.dart';

extension TransitSite on TransitCard {
  String get title => switch (this) {
    TransitCard.easycard => T('悠遊卡'),
    TransitCard.ipass => T('一卡通'),
    TransitCard.icash => 'icash 2.0',
  };

  String get queryUrl => switch (this) {
    TransitCard.easycard => 'https://ezweb.easycard.com.tw/search/CardSearch.php',
    TransitCard.ipass => 'https://www.i-pass.com.tw/Inquire/Index',
    TransitCard.icash => 'https://www.icash.com.tw/cardquery/cardhistory',
  };

  /// What the site asks for, in the order saved: label and whether it is secret.
  List<(String, bool)> get fields => switch (this) {
    TransitCard.easycard => [(T('卡片外觀卡號'), false), (T('生日月日 4 碼（記名卡）'), true)],
    TransitCard.ipass => [(T('卡片背面卡號'), false), (T('身分證末 4 碼（記名卡）'), true)],
    TransitCard.icash => [(T('卡片背面卡號 16 碼'), false), (T('身分證字號'), true)],
  };

  /// An unregistered card has no birthday or ID digits.
  Set<int> get optionalFields => this == TransitCard.icash ? const {} : const {1};

  /// The site's inputs for [fields], and its longest ready-made period.
  List<String> get selectors => switch (this) {
    TransitCard.easycard => ['#cardIdInput', '#birthdayInput', '#date3m'],
    TransitCard.ipass => ['#CardId', '#IDL4', '#gridRadios3'],
    TransitCard.icash => ['#cardNo', '#twid', 'input[name=period][value="3"]'],
  };

  /// The picture code, its field, the query button and the new-picture control.
  List<String>? get captchaSelectors => switch (this) {
    TransitCard.easycard => ['#imgcode', '#checkword', '#btnSearch', '#reloadCaptcha'],
    TransitCard.ipass => null,
    TransitCard.icash => [
      '#CardHistoryCaptcha_CaptchaImage',
      'input[name=CaptchaCode]',
      'input[type=submit][value="開始查詢"]',
      '#CardHistoryCaptcha_ReloadLink',
    ],
  };

  String get accountKey => 'transit.$name.account';
  String get topUpKey => 'transit.$name.topup';
}

/// What can be booked: a top-up needs the account it came from, and becomes a transfer.
List<BankRow> bookableRows(List<BankRow> rows, {required String accountId, required String topUpFrom}) => [
  for (final row in rows)
    if (!row.isTopUp)
      row
    else if (topUpFrom.isNotEmpty && topUpFrom != accountId)
      BankRow.fromJson(row.toJson())..transferFrom = topUpFrom,
];

class TransitPortal extends ChangeNotifier {
  TransitPortal(this.center, this.card) {
    final host = Uri.parse(card.queryUrl).host;
    // The page itself stays on the card company's site; the verification widgets are frames.
    web = PortalWeb(
      allows: (url) => url.scheme == 'https' && url.host == host,
      onError: (message) {
        note = web.connectionError(message);
        AppLog.write('${card.name} 連線失敗：$message');
        _notify();
      },
      // The sites report a wrong code with an alert.
      onAlert: (message) {
        note = message;
        _notify();
      },
    );
    web.load(card.queryUrl);
  }

  final SyncCenter center;
  final TransitCard card;
  late final PortalWeb web;

  /// Everything found so far, so that turning the result's pages adds up.
  List<BankRow> rows = [];
  String? note;

  /// The picture code (base64 PNG), when reading it did not work and the user has to type it.
  String? picture;

  /// iPASS: the site's query button is showing and waits for the user's finger.
  var waitingTap = false;
  var answered = false;

  /// The site itself says there is nothing to show.
  var empty = false;

  var _logged = false, _asked = false, _disposed = false, _ticking = false;
  var _tries = 0, _visit = 0, _missing = 0;
  var _tried = '';

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    web.forget();
    super.dispose();
  }

  Future<void> reload() async {
    _visit++;
    _asked = empty = answered = waitingTap = false;
    _missing = _tries = 0;
    _tried = '';
    note = picture = null;
    rows = [];
    _notify();
    await web.load(card.queryUrl);
  }

  bool get _onSite => web.url?.scheme == 'https' && web.url?.host == Uri.parse(card.queryUrl).host;

  Future<List<List<List<String>>>> _tables() async => PortalWeb.tables(
    await web.eval("(function(){$gridScript\nreturn Array.from(document.querySelectorAll('table')).map(smbGrid); })()"),
  );

  /// A "next page" control that can be pressed. Easycard keeps all its pages in one document.
  Future<bool> hasMorePages() async {
    if (card == TransitCard.easycard) return false;
    return await web.eval('''
Array.from(document.querySelectorAll('a,button,input[type=button]')).some(function(e){
  return /^(下一頁|下頁|Next|›|»)\$/.test((e.innerText || e.value || '').trim()) && e.offsetParent
    && !e.disabled && !/disabled/.test(e.className + (e.parentElement ? e.parentElement.className : '')); })''') ==
        true;
  }

  /// Fills what is saved into empty fields, then reads whatever result is showing.
  Future<void> tick() async {
    if (_ticking || _disposed || !_onSite || web.loading) return;
    _ticking = true;
    try {
      await _step();
    } finally {
      _ticking = false;
      _notify();
    }
  }

  Future<void> _step() async {
    final saved = center.vault.has(card.name) ? await center.vault.load(card.name) : null;
    if (saved != null && saved.length == 2) {
      await web.eval('($transitFillScript)(${jsonEncode(card.selectors)},${jsonEncode(saved)})');
    }
    final current = _visit;
    final tables = await _tables();
    if (current != _visit) return;
    _add(card.rows(tables));
    bool hasAmounts() => tables.any((t) => t.length > 1 && t.any((r) => r.join().contains('金額')));
    // A result table, readable or not, ends the automatic asking.
    if (hasAmounts()) answered = true;
    if (_asked && await web.eval('/查無資料|查無交易|查無紀錄|查無相關|沒有交易/.test(document.body.innerText)') == true) {
      answered = empty = true;
    }
    if (!answered && !_asked && rows.isEmpty) {
      final present = await web.eval('!!document.querySelector(${jsonEncode(card.selectors[0])})') == true;
      _missing = present ? 0 : _missing + 1;
      if (_missing == 10) {
        note = T('官網可能已改版，請在右上角顯示網頁自行查詢。');
        AppLog.write('${card.name} 找不到卡號欄位');
      }
    }
    if (answered || rows.isNotEmpty) {
      picture = null;
      waitingTap = false;
    } else if (card.captchaSelectors != null) {
      await _solve();
    } else if (center.vault.has(card.name)) {
      waitingTap = await web.eval(buttonOnlyScript) == 'ready';
    }
    // A result that cannot be read is logged once, contents blanked.
    if (rows.isEmpty && !_logged && hasAmounts()) {
      _logged = true;
      AppLog.write('${card.name} 讀不到明細，表格結構：${BankParse.layout(tables)}');
    }
  }

  /// Reads the picture code on the phone and asks; after a few failures it is shown to the user.
  Future<void> _solve() async {
    final q = card.captchaSelectors;
    if (q == null || !center.vault.has(card.name)) return;
    final source = await web.eval(
      "(function(){ var i = document.querySelector(${jsonEncode(q[0])}); return i && i.complete && i.naturalWidth ? i.src : ''; })()",
    );
    if (source is! String || source.isEmpty || source == _tried) return;
    final image = await web.picture(q[0]);
    if (image == null) return;
    _tried = source;
    if (_tries >= 3) {
      picture = image;
      return;
    }
    _tries++;
    final code = await center.readCode(image);
    if (code.length < 4 || code.length > 8) {
      // Without OCR (not on an iPhone) the picture is for the user.
      if (!center.native.available) {
        picture = image;
        return;
      }
      await web.eval('(function(e){ if (e) e.click(); })(document.querySelector(${jsonEncode(q[3])}))');
      return;
    }
    AppLog.write('${card.name} 自動輸入驗證碼（第 $_tries 次）');
    await submit(code);
  }

  /// The card is written again: a site may have left its encrypted form in the fields.
  Future<void> submit(String code) async {
    final q = card.captchaSelectors;
    final saved = await center.vault.load(card.name);
    if (!_onSite || q == null || saved == null || saved.length != 2) return;
    picture = note = null;
    _asked = true;
    _notify();
    await web.eval(
      '($transitAskScript)(${jsonEncode(card.selectors)},${jsonEncode(saved)},${jsonEncode(q)},${jsonEncode(code)})',
    );
  }

  Future<void> scrapeByHand() async {
    if (!_onSite) return;
    final tables = await _tables();
    _add(card.rows(tables));
    if (rows.isEmpty) {
      AppLog.write('${card.name} 讀不到明細，表格結構：${BankParse.layout(tables)}');
      note = T('找不到明細。已記錄頁面結構，請到 設定 → 執行紀錄 分享給開發者。');
    }
    _notify();
  }

  void _add(List<BankRow> found) {
    final merged = mergeBankRows(rows, found);
    if (merged.length != rows.length) {
      rows = merged..sort((a, b) => '${b.dayKey} ${b.time ?? ''}'.compareTo('${a.dayKey} ${a.time ?? ''}'));
    }
  }
}
