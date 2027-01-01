/// The sync on opening the app. Nothing is shown: the websites sit behind the app's own screens,
/// and whatever needs the user is only reported by a notification.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/ledger_book.dart';
import '../../core/sync_timing.dart';
import '../app_log.dart';
import '../l10n.dart';
import '../store.dart';
import 'bank.dart';
import 'center.dart';
import 'invoice.dart';
import 'transit.dart';
import 'web.dart';

typedef _Source = ({String key, TransitCard? card});

class BackgroundSync extends ChangeNotifier {
  BackgroundSync(this.center, this.notify);
  final SyncCenter center;

  /// Shows the notification that a run is over.
  final Future<void> Function(String title, String body) notify;

  /// The page being worked on, to be placed behind the app's screens so that iOS keeps it running.
  PortalWeb? web;

  var _running = false, _run = 0;

  /// Sync screens open by hand. While one is, nothing signs in behind it.
  final _held = <String>{};

  void hold(String screen) {
    _held.add(screen);
    cancel();
  }

  void release(String screen) => _held.remove(screen);

  void cancel() {
    _run++;
    _running = false;
    web?.close();
    _show(null);
  }

  void _show(PortalWeb? next) {
    if (web == next) return;
    web = next;
    // A screen may be opening or closing right now.
    scheduleMicrotask(notifyListeners);
  }

  /// The sources to run now that the app was opened.
  List<_Source> _due() {
    final auto = center.automation;
    if (!auto.login || !auto.sync || !center.consent.signed) return [];
    final sources = <_Source>[
      if (center.vault.has('hncb')) (key: 'hncb', card: null),
      if (center.vault.has('einvoice')) (key: 'einvoice', card: null),
      // A card joins once it has been imported by hand, which says which account it is.
      // iPASS is left out: its query button is for the user to press.
      for (final card in [TransitCard.easycard, TransitCard.icash])
        if (center.vault.has(card.name) && center.state.string(card.accountKey) != null) (key: card.name, card: card),
    ];
    final now = DateTime.now().millisecondsSinceEpoch / 1000;
    return sources
        .where(
          (s) => SyncThrottle.due(
            now: now,
            succeeded: center.state.number('auto.ok.${s.key}'),
            tried: center.state.number('auto.try.${s.key}'),
            failures: center.state.integer('auto.fail.${s.key}'),
          ),
        )
        .toList();
  }

  Future<void> start(BookStore store, {required bool isMember}) async {
    if (!isMember || _running || _held.isNotEmpty) return;
    final sources = _due();
    if (sources.isEmpty) return;
    _running = true;
    final run = ++_run;
    final waiting = center.pending.items.count;
    var added = 0;
    var finished = false;
    final problems = <String>[];
    for (final source in sources) {
      center.state.setDate('auto.try.${source.key}', DateTime.now());
      String? problem;
      try {
        final (String? p, int n) = switch (source.key) {
          'hncb' => await _bank(store, run),
          'einvoice' => await _invoices(store, run),
          _ => await _transit(source.card!, store, run),
        };
        problem = p;
        added += n;
      } catch (e, s) {
        AppLog.write('自動同步失敗 ${source.key}：$e\n$s');
        problem = T('同步失敗：{0}', ['$e']);
      }
      if (run != _run) return;
      _show(null);
      if (problem == null) {
        finished = true;
        center.state.set('auto.fail.${source.key}', null);
        center.state.setDate('auto.ok.${source.key}', DateTime.now());
      } else {
        problems.add(problem);
        center.state.set('auto.fail.${source.key}', center.state.integer('auto.fail.${source.key}') + 1);
      }
    }
    _running = false;
    if (!center.automation.notify) return;
    final more = (center.pending.items.count - waiting).clamp(0, 1 << 30);
    final lines = [
      if (finished) added + more == 0 ? T('沒有新明細') : T('新增 {0} 筆，{1} 筆待確認', [added, more]),
      ...problems,
    ];
    await notify(finished ? T('同步完成') : T('同步未完成'), lines.join('\n'));
  }

  Future<void> _pause() => Future<void>.delayed(const Duration(milliseconds: 1500));

  /// Problem (null when finished) and how many entries were booked.
  Future<(String?, int)> _bank(BookStore store, int run) async {
    if (center.vault.blocked('hncb')) return (T('華南銀行：上次登入沒有成功，請開啟「銀行同步」確認帳密'), 0);
    final portal = BankPortal(center, store, quiet: true);
    try {
      if (portal.needsStart || portal.mapping.values.every((v) => v.isEmpty)) {
        return (T('華南銀行：請先手動同步一次並設定帳戶'), 0);
      }
      _show(portal.web);
      var unticked = 0;
      for (var i = 0; i < 160 && run == _run; i++) {
        await portal.tick();
        if (portal.finished) {
          return (portal.problem == null ? null : '${T('華南銀行')}：${portal.problem}', portal.added);
        }
        // The "are you human" box did not pass by itself; only the user may tick it.
        unticked = portal.verifying && !portal.verified ? unticked + 1 : 0;
        if (unticked > 20 || portal.needsMapping) break;
        await _pause();
      }
      // Periods already read are not thrown away with the run.
      if (run == _run) portal.keepCards();
      return (T('華南銀行：需要您開啟「銀行同步」完成'), portal.added);
    } finally {
      portal.dispose();
    }
  }

  Future<(String?, int)> _invoices(BookStore store, int run) async {
    if (center.vault.blocked('einvoice')) return (T('電子發票：上次登入沒有成功，請開啟「電子發票」確認帳密'), 0);
    final portal = InvoicePortal(center);
    try {
      if (portal.needsStart) return (T('電子發票：請先手動同步一次'), 0);
      _show(portal.web);
      for (var i = 0; i < 160 && run == _run; i++) {
        await portal.tick();
        if (portal.finished) {
          final added = portal.autoImport(store);
          // What was not booked automatically waits in the list for the user.
          if (!center.pending.change((d) => d.addInvoices(portal.invoices, store.book))) {
            return (T('待匯入清單無法儲存，下次同步會再試'), added);
          }
          if (portal.incomplete) return (T('部分月份沒有查到回應，下次會再查'), added);
          portal.markSynced();
          return (null, added);
        }
        if (portal.needsHelp) break;
        await _pause();
      }
      return (T('電子發票：需要您開啟「電子發票」完成'), 0);
    } finally {
      portal.dispose();
    }
  }

  Future<(String?, int)> _transit(TransitCard card, BookStore store, int run) async {
    final portal = TransitPortal(center, card);
    try {
      _show(portal.web);
      for (var i = 0; i < 40 && run == _run; i++) {
        await portal.tick();
        if (portal.rows.isNotEmpty) {
          final before = center.pending.items.count;
          final (problem, added) = _bookCard(portal.rows, card, store);
          if (problem != null) return (problem, added);
          // With nothing new on this page there is nothing to tell about the next.
          if (added == 0 && center.pending.items.count == before) return (null, 0);
          return (await portal.hasMorePages() ? T('{0}：還有下一頁，請開啟查詢', [card.title]) : null, added);
        }
        // Only the site saying there is nothing is a finished run.
        if (portal.empty) return (null, 0);
        if (portal.picture != null || portal.answered) break;
        await _pause();
      }
      return (T('{0}：需要您開啟查詢', [card.title]), 0);
    } finally {
      portal.dispose();
    }
  }

  (String?, int) _bookCard(List<BankRow> found, TransitCard card, BookStore store) {
    final accountId = center.state.string(card.accountKey);
    final account = store.book.accounts
        .where((a) => a.id == accountId && a.archived != true && a.deleted != true)
        .firstOrNull;
    if (accountId == null || account == null) return (T('{0}：請開啟查詢重新選擇帳戶', [card.title]), 0);
    final rows = bookableRows(found, accountId: accountId, topUpFrom: center.state.string(card.topUpKey) ?? '');
    final pending = center.pending;
    final unkept = '${card.title}：${T('待匯入清單無法儲存，下次同步會再試')}';
    // Thrown away lines are still matched against, only not booked.
    final wanted = {for (final r in pending.items.wanted(rows, accountId)) r.id};
    final gone = {for (final r in rows) r.id}.difference(wanted);
    if (!center.automation.write || !pending.ready) {
      return (pending.change((d) => d.addRows(rows, accountId, store.book)) ? null : unkept, 0);
    }
    final doubtful = {...store.book.doubtfulRows(rows), ...store.book.doubtfulTopUps(rows, accountId)};
    var count = 0;
    if (!store.run(
      (b) => count = b.importBankRows(
        rows,
        account.ledgerId,
        accountId,
        learn: center.automation.learn,
        skip: {...doubtful, ...gone},
      ),
    )) {
      return ('${card.title}：${store.takeError()}', 0);
    }
    final kept = pending.change(
      (d) => d.addRows(
        [
          for (final r in rows)
            if (doubtful.contains(r.id)) r,
        ],
        accountId,
        store.book,
      ),
    );
    return (kept ? null : unkept, count);
  }
}
