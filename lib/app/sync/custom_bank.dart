/// A bank the user added: fills the login, remembers which look-up links the user presses, presses
/// them again next time, and reads any statement that shows. Signing in stays with the user.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/ledger_book.dart';
import '../l10n.dart';
import '../version.dart';
import 'center.dart';
import 'scripts.dart';
import 'web.dart';

const _docs =
    'var docs = []; (function visit(w) { try { docs.push(w.document); for (var i = 0; i < w.frames.length; i++) visit(w.frames[i]); } catch (e) {} })(window);';

/// Listens in every same-site frame for links the user's own finger pressed.
const _watch =
    '''
(function(){ $_docs
docs.forEach(function(d){
  if (d.__smbWatch) return;
  d.__smbWatch = true;
  d.addEventListener('click', function(event) {
    if (!event.isTrusted) return;
    var e = event.target.closest && event.target.closest('a,button,input[type=button]');
    if (e) try { window.smbStep.postMessage((e.innerText || e.value || '').replace(/\\s/g, '')); } catch (x) {}
  }, true);
});
})()''';

const _password =
    "(function(){$_docs return docs.some(function(d){ return d.querySelector('input[type=password]'); }); })()";

/// The boxes before the password, nearest last, take the ID and user code.
const _fill =
    '''
(function(v){ $_docs
for (var i = 0; i < docs.length; i++) {
  var all = Array.from(docs[i].querySelectorAll('input')).filter(function(e){
    return e.offsetParent && /^(text|tel|password|)\$/.test(e.getAttribute('type') || ''); });
  var p = all.findIndex(function(e){ return e.type === 'password'; });
  if (p < 0) continue;
  var boxes = all.slice(Math.max(0, p - 2), p + 1), values = v.slice(3 - boxes.length);
  boxes.forEach(function(e, k){ e.value = values[k];
    e.dispatchEvent(new Event('input', {bubbles: true})); e.dispatchEvent(new Event('change', {bubbles: true})); });
  return true;
}
return false; })''';

const _press =
    '''
(function(label){ $_docs
for (var i = 0; i < docs.length; i++) {
  var found = Array.from(docs[i].querySelectorAll('a,button,input[type=button]')).find(function(e){
    return (e.innerText || e.value || '').replace(/\\s/g, '') === label && e.offsetParent; });
  if (found) { found.click(); return true; }
}
return false; })''';

class CustomPortal extends ChangeNotifier {
  CustomPortal(this.center, CustomBank bank)
    : bank = center.state.customBanks.where((b) => b.id == bank.id).firstOrNull ?? bank {
    web = PortalWeb(
      allows: (url) => url.scheme == 'https',
      onAlert: (message) {
        status = message;
        _notify();
      },
      channels: {'smbStep': _stepped},
    );
    web.load(this.bank.url);
  }

  final SyncCenter center;
  final CustomBank bank;
  late final PortalWeb web;

  List<BankRow> rows = [];
  String status = T('請登入。走到交易明細頁一次，下次就會自動前往。');
  var _next = 0, _idle = 0;
  var _filled = false, _disposed = false, _ticking = false;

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
    _next = _idle = 0;
    _filled = false;
    rows = [];
    _notify();
    await web.load(bank.url);
  }

  void _save() {
    center.state.customBanks = [for (final b in center.state.customBanks) b.id == bank.id ? bank : b];
  }

  Future<void> forgetSteps() async {
    bank.steps = [];
    _save();
    await reload();
  }

  bool get _onSite => web.url?.scheme == 'https' && bank.owns(web.url?.host ?? '');

  void _stepped(String label) {
    if (!_onSite ||
        !CustomBankRules.isSafeStep(label) ||
        rows.isNotEmpty ||
        bank.steps.length >= 8 ||
        bank.steps.lastOrNull == label) {
      return;
    }
    // A press by hand while replaying starts the path again from where it differs.
    bank.steps = [...bank.steps.take(_next), label];
    _next = bank.steps.length;
    _save();
  }

  Future<List<List<List<String>>>> _tables() async => PortalWeb.tables(
    await web.eval(
      "(function(){$gridScript $_docs var out=[]; docs.forEach(function(d){ d.querySelectorAll('table').forEach(function(t){ out.push(smbGrid(t)); }); }); return out; })()",
    ),
  );

  Future<void> tick() async {
    if (_ticking || _disposed || !_onSite || web.loading) return;
    _ticking = true;
    try {
      await web.eval(_watch);
      await _step();
    } finally {
      _ticking = false;
      _notify();
    }
  }

  Future<void> _step() async {
    // Only the page on screen: two accounts looked at in turn are never mixed.
    rows = customBankRows(bank, await _tables());
    if (rows.isNotEmpty) {
      status = T('找到明細，可以匯入。');
      return;
    }
    if (await web.eval(_password) == true) {
      _next = 0;
      final site = 'bank-${bank.id}';
      if (!_filled && center.vault.has(site)) {
        final saved = await center.vault.load(site);
        if (saved != null && saved.length == 3 && _onSite) {
          _filled = true;
          await web.eval('($_fill)(${jsonEncode(saved)})');
          status = T('帳密已填好，請檢查後完成驗證並登入。');
        }
      }
      return;
    }
    if (_next >= bank.steps.length) return;
    _idle++;
    if (await web.eval('($_press)(${jsonEncode(bank.steps[_next])})') == true) {
      _next++;
      _idle = 0;
      status = T('自動前往明細頁…');
    } else if (_idle > 10) {
      status = T('找不到上次的按鈕，請手動前往明細頁。');
    }
  }

  /// Names and shapes only: no values, amounts or account numbers.
  Future<String> report() async {
    final fields =
        await web.eval(
          "(function(){$_docs return docs.map(function(d){ return d.location.pathname + ' [' + Array.from(d.querySelectorAll('input:not([type=hidden]),select')).slice(0,30).map(function(e){ return (e.name || e.id) + ':' + e.type; }).join(',') + ']'; }).join('\\n'); })()",
        ) as String? ??
        '';
    final text =
        'StrawMB $appVersion\n銀行：${bank.name}\n網域：${bank.domain ?? ''}\n查詢步驟：${bank.steps.join(' → ')}\n'
        '讀到明細：${rows.length} 筆\n頁面與欄位：\n${fields.replaceAll(RegExp('[0-9]{4,}'), '9999')}\n'
        '${BankParse.layout(await _tables())}';
    return text.replaceAll(RegExp('[0-9]{6,}'), '999999');
  }
}
