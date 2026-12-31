/// What the sync sources remember (progress, choices, added banks). The keys are the SwiftUI app's
/// preference keys; several are made up at run time, so they live in a file instead of the plugin's
/// preferences, and are carried over once from the old preferences on the first run.
library;

import 'dart:convert';
import 'dart:io';

import '../../core/ledger_file.dart';
import '../../core/ledger_book.dart';
import '../app_log.dart';
import '../services.dart';

class SyncState {
  SyncState(this.path) {
    try {
      _values = jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
    } catch (_) {
      _values = {};
    }
  }
  final String path;
  late Map<String, dynamic> _values;

  static const legacyPrefixes = [
    'bank.',
    'einvoice.',
    'transit.',
    'auto.try.',
    'auto.ok.',
    'auto.fail.',
    'auth.pending.',
    'consent.',
  ];

  /// Once, before anything is written.
  Future<void> migrate(NativeBridge native) async {
    if (!native.available || flag('legacy.migrated')) return;
    try {
      final old = await native.call<Map<Object?, Object?>>('legacy.defaults', legacyPrefixes);
      if (old == null) return;
      for (final e in old.entries) {
        _values.putIfAbsent(e.key as String, () => e.value);
      }
      set('legacy.migrated', true);
    } on CoreError catch (e) {
      AppLog.write('舊同步設定讀取失敗：${e.message}');
    }
  }

  void _save() {
    try {
      LedgerFile.writeAtomically(path, jsonEncode(_values));
    } catch (e) {
      AppLog.write('無法寫入同步設定：$e');
    }
  }

  String? string(String key) => _values[key] is String ? _values[key] as String : null;
  bool flag(String key) => _values[key] == true || _values[key] == 1;
  double number(String key) => (_values[key] as num?)?.toDouble() ?? 0;
  int integer(String key) => number(key).toInt();
  Map<String, String> map(String key) => {
    if (_values[key] case final Map m)
      for (final e in m.entries) '${e.key}': '${e.value}',
  };

  void set(String key, Object? value) {
    value == null ? _values.remove(key) : _values[key] = value;
    _save();
  }

  void removeWhere(bool Function(String key) test) {
    _values.removeWhere((key, _) => test(key));
    _save();
  }

  /// Which account goes where and how far each was read. The picked statement periods are a
  /// setting and stay.
  void forgetBankMapping() => removeWhere((k) => k.startsWith('bank.hncb.') && k != cardRangesKey);

  /// Seconds since the epoch, as the old preferences kept them.
  DateTime? date(String key) {
    final t = number(key);
    return t > 0 ? DateTime.fromMillisecondsSinceEpoch((t * 1000).round()) : null;
  }

  void setDate(String key, DateTime at) => set(key, at.millisecondsSinceEpoch / 1000);

  static const cardRangesKey = 'bank.hncb.card.ranges';

  /// Which periods of the debit card statement a sync asks for (the page's 期別 box, 0 to 3).
  /// Never empty, in the page's order; only the unposted lines until the user picks more.
  List<int> get cardRanges {
    final saved = [
      if (_values[cardRangesKey] case final List list)
        for (var range = 0; range <= 3; range++)
          if (list.contains(range)) range,
    ];
    return saved.isEmpty ? [0] : saved;
  }

  set cardRanges(List<int> ranges) => set(cardRangesKey, [...ranges]..sort());

  List<CustomBank> get customBanks {
    try {
      var raw = _values['bank.custom'];
      // Carried over as the old JSON data.
      if (raw is String) raw = jsonDecode(utf8.decode(base64.decode(raw)));
      return [for (final b in raw as List) CustomBank.fromJson((b as Map).cast<String, dynamic>())];
    } catch (_) {
      return [];
    }
  }

  set customBanks(List<CustomBank> banks) => set('bank.custom', [for (final b in banks) b.toJson()]);
}
