/// 帳本同步與共享：one CloudKit record zone per ledger, one record per item. Own ledgers live in the
/// private database; ledgers shared with this user in the shared database. The Swift side only moves
/// records; what to read, merge and write is decided here.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/ledger_book.dart';
import '../core/ledger_file.dart';
import 'app_log.dart';
import 'l10n.dart';
import 'services.dart';
import 'store.dart';

class SyncEntry {
  SyncEntry({required this.enabled, required this.owner, required this.shared, SyncItems? base, this.off})
    : base = base ?? {};
  bool enabled;
  final String owner;
  final bool shared;

  /// Items as of the last successful sync.
  SyncItems base;

  /// Switched off by the user, so it is not brought back on its own.
  bool? off;

  factory SyncEntry.fromJson(Map<String, dynamic> j) => SyncEntry(
    enabled: j['enabled'] == true,
    owner: j['owner'] as String,
    shared: j['shared'] == true,
    base: (j['base'] as Map?)?.cast<String, String>(),
    off: j['off'] as bool?,
  );

  Map<String, dynamic> toJson() => {'enabled': enabled, 'owner': owner, 'shared': shared, 'base': base, 'off': ?off};
}

class CloudSync extends ChangeNotifier {
  CloudSync(this.directory, this.settings, this.native, {required bool Function() isMember}) : _isMember = isMember {
    try {
      final saved = jsonDecode(File(_file).readAsStringSync()) as Map<String, dynamic>;
      entries = {for (final e in saved.entries) e.key: SyncEntry.fromJson(e.value as Map<String, dynamic>)};
    } catch (_) {}
  }

  final String directory;
  final Settings settings;
  final NativeBridge native;
  final bool Function() _isMember;

  static const zonePrefix = 'ledger-';
  static const defaultOwner = '__defaultOwner__';

  Map<String, SyncEntry> entries = {};
  bool busy = false;
  String? message;
  var _again = false;

  /// Counts restores, erases and switching off: a sync started before one must not write after it.
  var _generation = 0;

  String get _file => '$directory/sync.json';

  void _persist() {
    try {
      LedgerFile.writeAtomically(_file, jsonEncode({for (final e in entries.entries) e.key: e.value.toJson()}));
    } catch (e) {
      AppLog.write('無法寫入同步狀態：$e');
    }
    notifyListeners();
  }

  bool isEnabled(String ledgerId) => entries[ledgerId]?.enabled == true;
  bool get anyEnabled => entries.values.any((e) => e.enabled);

  Future<void> setEnabled(BookStore store, String ledgerId, bool on) async {
    final entry = entries[ledgerId] ?? SyncEntry(enabled: on, owner: defaultOwner, shared: false);
    // `base` stays while off, so that what changed meanwhile still merges instead of being lost.
    entry.enabled = on;
    entry.off = on ? null : true;
    if (!on) _generation++;
    entries[ledgerId] = entry;
    _persist();
    if (on) await sync(store);
  }

  /// Used before a restore: an older book must not be pushed over newer cloud data as deletions.
  void disableAll() {
    _generation++;
    for (final id in entries.keys) {
      _stop(id);
    }
  }

  /// Drops the entries of ledgers this phone no longer has.
  void forget(Set<String> keeping) {
    entries.removeWhere((id, _) => !keeping.contains(id));
    _persist();
  }

  void _stop(String ledgerId) {
    entries[ledgerId]
      ?..enabled = false
      ..base = {};
    _persist();
  }

  Map<String, Object> _zone(String ledgerId, SyncEntry entry) => {
    'zone': '$zonePrefix$ledgerId',
    'owner': entry.owner,
    'shared': entry.shared,
  };

  /// Pulls, merges and pushes every enabled ledger. [discover] also looks for ledgers from other
  /// devices or people.
  Future<void> sync(BookStore store, {bool discover = false}) async {
    // A shared ledger accepted before buying still has to be found.
    final search = discover || settings.flag('cloud.pendingDiscover');
    // An empty book must never be read as "every ledger was deleted".
    if (!native.available || !_isMember() || store.loadFailure != null || store.needsSetup) return;
    if (!search && !anyEnabled) return;
    if (busy) {
      _again = true;
      return;
    }
    busy = true;
    message = null;
    notifyListeners();
    try {
      do {
        _again = false;
        if (await native.call<bool>('cloud.available') != true) {
          message = T('請先在系統設定登入 iCloud');
          return;
        }
        if (search) {
          await _findLedgers(store);
          settings.set('cloud.pendingDiscover', false);
        }
        for (final id in entries.keys.toList()..sort()) {
          if (isEnabled(id)) await _syncLedger(store, id);
        }
        message = T('同步完成');
      } while (_again);
    } catch (e) {
      message = T('同步失敗：{0}', [L(e is CoreError ? e.message : '$e')]);
      AppLog.write(message!);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> _findLedgers(BookStore store) async {
    for (final shared in [false, true]) {
      final zones = await native.call<List<Object?>>('cloud.zones', {'shared': shared}) ?? const [];
      for (final zone in zones.cast<Map<Object?, Object?>>()) {
        final name = zone['zone'] as String;
        if (!name.startsWith(zonePrefix)) continue;
        final id = name.substring(zonePrefix.length);
        final entry = entries[id];
        // Switched off and gone from this phone (restore, erase): found again.
        if (entry == null || (!entry.enabled && entry.off != true && store.book.ledger(id) == null)) {
          entries[id] = SyncEntry(enabled: true, owner: zone['owner'] as String, shared: shared);
        }
      }
    }
    _persist();
  }

  Future<void> _syncLedger(BookStore store, String ledgerId) async {
    final entry = entries[ledgerId];
    if (entry == null) return;
    final zone = _zone(ledgerId, entry);
    final started = _generation;

    // The ledger was deleted here: remove the cloud copy (owner) or leave the share (participant).
    if (entry.base.isNotEmpty && store.book.ledger(ledgerId) == null) {
      await native.call<void>('cloud.deleteZone', zone);
      entries.remove(ledgerId);
      _persist();
      return;
    }
    if (!entry.shared && entry.base.isEmpty) await native.call<void>('cloud.createZone', zone);

    final fetched = await native.call<Map<Object?, Object?>>('cloud.fetch', zone);
    final raw = fetched?['items'];
    // The zone is gone: keep the local data and stop syncing it.
    if (fetched?['missing'] == true || raw is! Map) {
      if (fetched?['missing'] != true) throw CoreError(T('讀取失敗'));
      _stop(ledgerId);
      return;
    }
    final remote = raw.cast<String, String>();
    // The cloud copy was emptied elsewhere. Keep the local data and stop syncing it.
    if (entry.base.containsKey('ledger:$ledgerId') && !remote.containsKey('ledger:$ledgerId')) {
      _stop(ledgerId);
      return;
    }

    if (started != _generation) return;
    final local = LedgerSync.keepingUnknown(store.book.syncItems(ledgerId), base: entry.base);
    final merged = LedgerSync.merge(base: entry.base, local: local, remote: remote);
    if (!store.applySync(merged, ledgerId)) throw CoreError(store.takeError());

    final save = {
      for (final e in merged.entries)
        if (!LedgerSync.same(remote[e.key], e.value)) e.key: e.value,
    };
    final delete = [
      for (final key in remote.keys)
        if (!merged.containsKey(key)) key,
    ];
    if (save.isNotEmpty || delete.isNotEmpty) {
      await native.call<void>('cloud.push', {...zone, 'save': save, 'delete': delete});
    }

    if (started != _generation) return;
    entry.base = merged;
    _persist();
  }

  /// Opens the system sharing sheet for an own ledger, creating the zone-wide share on first use.
  Future<void> share(BookStore store, String ledgerId, String title) async {
    try {
      if (!isEnabled(ledgerId)) await setEnabled(store, ledgerId, true);
      final entry = entries[ledgerId];
      if (entry == null || entry.base.isEmpty) throw CoreError(message ?? T('請先完成同步'));
      if (entry.shared) throw CoreError(T('這是別人分享給你的帳本'));
      await native.call<void>('cloud.share', {..._zone(ledgerId, entry), 'title': title});
    } catch (e) {
      message = T('分享失敗：{0}', [L(e is CoreError ? e.message : '$e')]);
      notifyListeners();
    }
  }

  /// Ends the sharing of one of the user's own ledgers. Allowed without membership: leaving must
  /// always work.
  Future<void> stopSharing(String ledgerId) async {
    final entry = entries[ledgerId];
    if (entry == null || entry.shared) return;
    try {
      final had = await native.call<bool>('cloud.stopShare', _zone(ledgerId, entry));
      message = had == false ? T('這個帳本沒有分享') : T('已停止分享');
    } catch (e) {
      message = T('停止分享失敗：{0}', [L(e is CoreError ? e.message : '$e')]);
    }
    notifyListeners();
  }

  /// The Swift side accepted an invitation.
  Future<void> accepted(BookStore store) async {
    settings.set('cloud.pendingDiscover', true);
    await sync(store, discover: true);
    if (!_isMember()) {
      message = T('已加入共享帳本；開通會員後才會同步');
      notifyListeners();
    }
  }
}
