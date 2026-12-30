/// Saved logins, the signed agreement, and the automation switches.
library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../../core/ledger_book.dart';
import '../app_log.dart';
import '../keychain.dart';
import '../l10n.dart';
import '../services.dart';
import 'consent_terms.dart';
import 'sync_state.dart';

/// The steps of bank and invoice sync the user may hand to the app. Human checks stay manual.
class Automation {
  Automation(this.settings);
  final Settings settings;
  bool get login => settings.flag('auto.login', true);
  bool get sync => settings.flag('auto.sync', true);
  bool get write => settings.flag('auto.write', false);
  bool get learn => settings.flag('auto.learn', true);
  bool get notify => settings.flag('auto.notify', true);
}

/// Website logins for automatic filling, kept in the keychain. Never part of the ledger, its backups
/// or sync.
class LoginVault {
  LoginVault(this.keychain, this.state);
  final Keychain keychain;
  final SyncState state;

  /// Counts changes, so that an open sync screen can start over.
  int revision = 0;

  /// Which sites have a login, so that screens can tell without reading it.
  bool has(String site) => state.flag('bank.saved.$site');

  Future<List<String>?> load(String site) async {
    try {
      final text = await keychain.load('login.$site');
      if (text.isEmpty) return null;
      return (jsonDecode(text) as List).cast<String>();
    } catch (e) {
      AppLog.write('讀取帳密失敗：$e');
      return null;
    }
  }

  /// Learns what is already saved, including by the SwiftUI app.
  Future<void> discover(Iterable<String> sites) async {
    for (final site in sites) {
      final bool found;
      try {
        found = (await keychain.load('login.$site')).isNotEmpty;
      } catch (e) {
        AppLog.write('讀取帳密失敗：$e');
        continue;
      }
      if (found != has(site)) state.set('bank.saved.$site', found ? true : null);
    }
  }

  Future<bool> save(String site, List<String> fields) async {
    final text = jsonEncode(fields);
    try {
      await keychain.save('login.$site', text);
      if (await keychain.load('login.$site') != text) return false;
    } catch (e) {
      AppLog.write('儲存帳密失敗：$e');
      return false;
    }
    state.set('bank.saved.$site', true);
    clearGate(site);
    revision++;
    return true;
  }

  Future<void> delete(String site) async {
    try {
      await keychain.save('login.$site', '');
    } catch (e) {
      AppLog.write('刪除帳密失敗：$e');
    }
    state.set('bank.saved.$site', null);
    clearGate(site);
    revision++;
  }

  Future<void> deleteAll() async {
    // Also the added banks this install no longer knows about.
    try {
      await keychain.deletePrefix('login.');
    } catch (e) {
      AppLog.write('刪除帳密失敗：$e');
    }
    for (final site in ['hncb', 'einvoice', for (final c in TransitCard.values) c.name]) {
      await delete(site);
    }
    for (final bank in state.customBanks) {
      await delete('bank-${bank.id}');
    }
  }

  // Set when a saved login is sent and cleared when the site lets it in. While set, nothing is
  // signed in unattended: repeating a wrong password can lock an account.
  void attempt(String site) => state.set('auth.pending.$site', true);
  void clearGate(String site) => state.set('auth.pending.$site', null);
  bool blocked(String site) => state.flag('auth.pending.$site');
}

/// The signed agreement needed before websites are read. Kept on this phone (the user can export it)
/// and copied to the app's CloudKit public database as the developer's proof.
class Consent {
  Consent(this.keychain, this.native, this.state);
  final Keychain keychain;
  final NativeBridge native;
  final SyncState state;

  static const version = 4;
  static const _account = 'consent.bank';

  /// The record's JSON, or null when nothing valid is signed. Refreshed by [load].
  Map<String, dynamic>? record;
  bool get signed => record != null;

  String get terms => switch (AppLanguage.current) {
    AppLanguage.en => consentTermsEn,
    AppLanguage.ja => consentTermsJa,
    _ => consentTermsZh,
  };

  /// Signed once: kept in the keychain so it survives reinstalling, and later wording changes do not
  /// ask again. Version 4 is the first that covers unattended sign-in and the stored-value cards.
  Future<void> load() async {
    record = null;
    try {
      var text = await keychain.load(_account);
      // Signed by an earlier build, which kept it with the app's settings.
      final old = state.string(_account);
      if (text.isEmpty && old != null) {
        text = utf8.decode(base64.decode(old));
        await keychain.save(_account, text);
      }
      state.set(_account, null);
      if (text.isEmpty) return;
      final json = jsonDecode(text) as Map<String, dynamic>;
      if ((json['version'] as num) >= version) record = json;
    } catch (e) {
      AppLog.write('讀取簽署紀錄失敗：$e');
    }
  }

  /// Exactly what the signature covers. The stored date counts from 2001, as Swift encodes it.
  static String message(Map<String, dynamic> r) =>
      '${r['version']}|${r['termsSHA256']}|${r['account']}|${(r['date'] as num).toDouble() + 978307200}';

  List<Map<String, dynamic>> get _pending {
    try {
      var raw = jsonDecode(state.string('consent.pending') ?? '[]');
      return [for (final e in raw as List) (e as Map).cast<String, dynamic>()];
    } catch (_) {
      return [];
    }
  }

  void _queue(String action, Map<String, dynamic> r) {
    final random = Random.secure();
    final name = 'consent-${List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
    state.set(
      'consent.pending',
      jsonEncode([
        ..._pending,
        {'name': name, 'action': action, 'record': r},
      ]),
    );
  }

  /// Sends what is still waiting; a failure stays queued for the next try.
  Future<void> upload() async {
    if (!native.available) return;
    for (final item in _pending) {
      final r = (item['record'] as Map).cast<String, dynamic>();
      try {
        await native.call<void>('cloud.consentSave', {
          'name': item['name'],
          'action': item['action'],
          'message': message(r),
          'publicKey': base64.decode(r['publicKey'] as String),
          'signature': base64.decode(r['signature'] as String),
        });
      } catch (e) {
        AppLog.write('簽署紀錄上傳失敗：$e');
        continue;
      }
      state.set(
        'consent.pending',
        jsonEncode([
          for (final p in _pending)
            if (p['name'] != item['name']) p,
        ]),
      );
    }
  }

  /// Confirms it is the phone's owner, then signs the terms with a key made for this signature.
  Future<void> sign() async {
    final account = await native.call<String>('cloud.userId');
    if (account == null || account.isEmpty) throw CoreError(T('請先在系統設定登入 iCloud 帳號'));
    final r = <String, dynamic>{
      'version': version,
      'termsSHA256': sha256.convert(utf8.encode(terms)).toString(),
      'account': account,
      'date': DateTime.now().millisecondsSinceEpoch / 1000 - 978307200,
    };
    final signed = await native.call<Map<Object?, Object?>>('consent.sign', {
      'message': message(r),
      'reason': T('簽署同步條款'),
    });
    final publicKey = signed?['publicKey'], signature = signed?['signature'];
    if (publicKey is! List<int> || signature is! List<int>) throw CoreError(T('簽署失敗'));
    r['publicKey'] = base64.encode(publicKey);
    r['signature'] = base64.encode(signature);
    _queue('signed', r);
    await keychain.save(_account, jsonEncode(r));
    record = r;
    await upload();
  }

  Future<void> revoke() async {
    if (record case final r?) _queue('revoked', r);
    await keychain.save(_account, '');
    state.set(_account, null);
    record = null;
    await upload();
  }

  /// A file with the terms and the signature, for the user to keep.
  String? export() => record == null ? null : '$terms\n\n${jsonEncode(record)}\n';
}
