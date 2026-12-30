/// Secrets (passwords, tokens). On iPhone they stay in the same keychain service as before, so that
/// what the SwiftUI app saved is still there.
library;

import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'services.dart';

class Keychain {
  Keychain(this.native);
  final NativeBridge native;
  final _fallback = const FlutterSecureStorage();

  static const service = 'com.strawcoding.strawmoneybook2.backup';

  bool get _ios => native.available && Platform.isIOS;

  /// Empty when nothing is saved.
  Future<String> load(String account) async {
    if (_ios) return await native.call<String>('keychain.get', {'account': account}) ?? '';
    return await _fallback.read(key: account) ?? '';
  }

  /// An empty value removes the item.
  Future<void> save(String account, String value) async {
    if (_ios) return native.call<void>('keychain.set', {'account': account, 'value': value});
    if (value.isEmpty) return _fallback.delete(key: account);
    await _fallback.write(key: account, value: value);
  }

  Future<void> deletePrefix(String prefix) async {
    if (_ios) return native.call<void>('keychain.deletePrefix', prefix);
    for (final account in (await _fallback.readAll()).keys.where((k) => k.startsWith(prefix)).toList()) {
      await _fallback.delete(key: account);
    }
  }

  Future<void> deleteAll() async {
    if (_ios) return native.call<void>('keychain.deleteAll');
    await _fallback.deleteAll();
  }
}
