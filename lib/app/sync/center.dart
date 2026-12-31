/// Everything the website syncs share.
library;

import 'dart:convert';

import '../../core/ledger_book.dart';
import '../app_log.dart';
import '../keychain.dart';
import '../pending.dart';
import '../services.dart';
import 'accounts.dart';
import 'sync_state.dart';

/// Dates as the bank and the invoice platform see them (Taiwan has no daylight saving).
CivilDate taipeiDay(DateTime at) => CivilDate.fromDateTime(at.toUtc().add(const Duration(hours: 8)));

class SyncCenter {
  SyncCenter(String supportDirectory, this.native, this.keychain, Settings settings, this.pending)
    : state = SyncState('$supportDirectory/sync-state.json'),
      automation = Automation(settings) {
    vault = LoginVault(keychain, state);
    consent = Consent(keychain, native, state);
  }
  final NativeBridge native;
  final Keychain keychain;
  final PendingInbox pending;
  final SyncState state;
  final Automation automation;
  late final LoginVault vault;
  late final Consent consent;

  /// Once, at launch.
  Future<void> start() async {
    await state.migrate(native);
    await consent.load();
    await vault.discover([
      'hncb',
      'einvoice',
      for (final c in TransitCard.values) c.name,
      for (final b in state.customBanks) 'bank-${b.id}',
    ]);
  }

  /// Changes when the saved login, the switches or the statement periods did, so that an open screen
  /// can start over.
  String get settingsStamp => '${vault.revision}-${automation.login}-${automation.sync}-${state.cardRanges}';

  /// After a restore the older book needs its days asked for again.
  void forgetProgress() {
    state.removeWhere((k) => k.startsWith('bank.hncb.last') || k == 'einvoice.last');
  }

  /// The letters and digits of a picture code (base64 PNG), read on this phone.
  Future<String> readCode(String picture) async {
    if (!native.available) return '';
    try {
      return await native.call<String>('ocr.read', base64.decode(picture)) ?? '';
    } catch (e) {
      AppLog.write('驗證碼辨識失敗：$e');
      return '';
    }
  }
}
