import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app_log.dart';
import 'app/services.dart';
import 'app/store.dart';
import 'ui/app.dart';

/// Older versions had one server setting for both WebDAV and SFTP.
const _legacyRemoteKeys = {'remote.address', 'remote.port', 'remote.user', 'remote.folder', 'remote.kind'};

void _moveOldRemoteSettings(SharedPreferences prefs) {
  if ((prefs.getString('remote.address') ?? '').isEmpty) return;
  final kind = prefs.getString('remote.kind') == 'SFTP' ? 'sftp' : 'webdav';
  for (final field in ['address', 'port', 'user', 'folder']) {
    final value = prefs.getString('remote.$field');
    if (value != null) prefs.setString('remote.$kind.$field', value);
  }
  prefs.remove('remote.address');
}

/// The preference keys the SwiftUI app used, so that settings survive the switch.
/// Its `auto.<destination>.last` dates are deliberately left out: the plugin cannot read them.
final preferenceKeys = {
  'theme',
  'theme.custom',
  'language',
  'intro.pending',
  'lock.enabled',
  'reminder.daily',
  'reminder.hour',
  'reminder.minute',
  'reminder.card',
  'membership.member',
  'membership.plan',
  'ai.day',
  'ai.used',
  'assets.collapsed',
  'home.budgetDaily',
  'rates.auto',
  'rates.interval',
  'rates.last',
  'cloud.pendingDiscover',
  'auto.login',
  'auto.sync',
  'auto.write',
  'auto.learn',
  'auto.learn.asked',
  'auto.notify',
  for (final k in ['icloud', 'google', 'webdav', 'sftp']) ...[
    'auto.$k.enabled',
    'auto.$k.onChange',
    'auto.$k.interval',
    'auto.$k.keep',
  ],
  for (final k in ['webdav', 'sftp']) ...['remote.$k.address', 'remote.$k.port', 'remote.$k.user', 'remote.$k.folder'],
};

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Same folder as the SwiftUI app: Application Support/StrawMoneyBook2/ledger.json.
  final support = await getApplicationSupportDirectory();
  final directory = '${support.path}/StrawMoneyBook2';
  Directory(directory).createSync(recursive: true);
  AppLog.start(directory);
  SharedPreferences.setPrefix('', allowList: {...preferenceKeys, ...extraPreferenceKeys, ..._legacyRemoteKeys});
  final prefs = await SharedPreferences.getInstance();
  final settings = Settings(prefs);
  _moveOldRemoteSettings(prefs);
  final native = NativeBridge();
  await Services.identify(native);
  final services = Services(settings, directory, native);
  final store = BookStore(directory, isMember: () => services.membership.isMember);
  services.attach(store);
  await services.sync.start();
  // A new install keeps nothing of an earlier one's logins.
  if (store.needsSetup && store.loadFailure == null) {
    try {
      await services.sync.vault.deleteAll();
    } catch (e) {
      AppLog.write('清除舊帳密：$e');
    }
  }
  runApp(SmbApp(services: services, store: store, links: AppLinks().uriLinkStream));
}

/// Keys added by this version.
final extraPreferenceKeys = {
  for (final k in ['icloud', 'google', 'webdav', 'sftp']) ...['backup.$k.last', 'backup.$k.error'],
};
