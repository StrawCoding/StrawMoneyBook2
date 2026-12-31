/// The four backup destinations share one set of rules (SMB auto backup):
/// one file per run, a list to restore from, and optional automatic runs.
library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/ledger_book.dart';
import '../core/sync_timing.dart';
import 'app_log.dart';
import 'identity.dart';
import 'keychain.dart';
import 'l10n.dart';
import 'services.dart';
import 'store.dart';

enum BackupKind {
  icloud('iCloud'),
  google('Google Drive'),
  webdav('WebDAV'),
  sftp('SFTP');

  const BackupKind(this.title);
  final String title;
}

/// Where a WebDAV or SFTP backup goes. The password is kept in the keychain, not in settings.
typedef RemoteTarget = ({String address, int port, String user, String folder});

abstract interface class BackupStore {
  Future<void> upload(String name, Uint8List data);
  Future<List<String>> list();
  Future<Uint8List> download(String name);
  Future<void> delete(String name);
}

class BackupService extends ChangeNotifier {
  BackupService(this.settings, this.native, this.keychain) : google = GoogleDrive(native, keychain);
  final Settings settings;
  final NativeBridge native;
  final Keychain keychain;
  final GoogleDrive google;
  var _running = false;

  /// iCloud Drive and Google sign-in need the iPhone.
  List<BackupKind> get kinds => [
    if (native.available) ...[BackupKind.icloud, if (AppIdentity.current.googleDrive) BackupKind.google],
    BackupKind.webdav,
    BackupKind.sftp,
  ];

  bool autoEnabled(BackupKind k) => settings.flag('auto.${k.name}.enabled');
  bool onChange(BackupKind k) => settings.flag('auto.${k.name}.onChange');
  int intervalHours(BackupKind k) => max(1, settings.integer('auto.${k.name}.interval', 24));
  int keep(BackupKind k) => max(1, settings.integer('auto.${k.name}.keep', BackupFiles.defaultKeep));
  DateTime? lastBackup(BackupKind k) => DateTime.tryParse(settings.string('backup.${k.name}.last'));
  String lastError(BackupKind k) => settings.string('backup.${k.name}.error');
  void setOption(BackupKind k, String key, Object value) {
    settings.set('auto.${k.name}.$key', value);
    notifyListeners();
  }

  String remote(BackupKind k, String field) => settings.string('remote.${k.name}.$field');
  void setRemote(BackupKind k, String field, String value) => settings.set('remote.${k.name}.$field', value);
  String passwordAccount(BackupKind k) => 'password.${k == BackupKind.sftp ? 'SFTP' : 'WebDAV'}';

  static String fileName([DateTime? at]) => BackupFiles.name(BackupFiles.stamp(at ?? DateTime.now()));

  Future<BackupStore> _open(BackupKind kind) async {
    if (kind == BackupKind.icloud) return ICloudBackup(native);
    if (kind == BackupKind.google) return google;
    final RemoteTarget target = (
      address: remote(kind, 'address').trim(),
      port: int.tryParse(remote(kind, 'port')) ?? 22,
      user: remote(kind, 'user'),
      folder: remote(kind, 'folder').trim(),
    );
    final password = await keychain.load(passwordAccount(kind));
    return kind == BackupKind.webdav ? WebDavBackup(target, password) : SftpBackup(target, password, keychain);
  }

  Future<List<String>> list(BackupKind kind) async => BackupFiles.sorted(await (await _open(kind)).list());

  Future<Uint8List> download(BackupKind kind, String name) async => (await _open(kind)).download(name);

  Future<void> delete(BackupKind kind, String name) async {
    AppLog.write('刪除備份 ${kind.name} $name');
    await (await _open(kind)).delete(name);
  }

  Future<void> upload(BackupKind kind, String text) async {
    AppLog.write('備份開始 ${kind.name}');
    final target = await _open(kind);
    await target.upload(fileName(), utf8.encode(text));
    settings.set('backup.${kind.name}.last', DateTime.now().toIso8601String());
    settings.set('backup.${kind.name}.error', null);
    // The backup is already safe; a failed cleanup is only reported.
    try {
      for (final name in BackupFiles.expired(BackupFiles.sorted(await target.list()), keep(kind))) {
        await target.delete(name);
      }
    } catch (e) {
      settings.set('backup.${kind.name}.error', describe(e));
    }
    AppLog.write('備份結束 ${kind.name}');
    notifyListeners();
  }

  static String describe(Object e) => L(e is CoreError ? e.message : '$e');

  /// Runs whichever destinations are due. Only works while the app is open.
  Future<void> runDue(BookStore store, {bool changed = false}) async {
    if (store.loadFailure != null || store.needsSetup || _running) return;
    _running = true;
    try {
      for (final kind in kinds.where(autoEnabled)) {
        final last = lastBackup(kind);
        final due = last == null || DateTime.now().difference(last).inHours >= intervalHours(kind);
        if (!due && !(changed && onChange(kind))) continue;
        try {
          await upload(kind, store.backupText());
        } catch (e) {
          settings.set('backup.${kind.name}.error', describe(e));
          AppLog.write('備份失敗 ${kind.name}：$e');
          notifyListeners();
        }
      }
    } finally {
      _running = false;
    }
  }
}

/// Backup files in the app's iCloud Drive folder (the Swift side does the coordinated file access).
class ICloudBackup implements BackupStore {
  ICloudBackup(this.native);
  final NativeBridge native;

  @override
  Future<void> upload(String name, Uint8List data) => native.call<void>('icloud.upload', {'name': name, 'data': data});

  @override
  Future<List<String>> list() async => (await native.call<List<Object?>>('icloud.list') ?? const []).cast<String>();

  @override
  Future<Uint8List> download(String name) async =>
      await native.call<Uint8List>('icloud.read', {'name': name}) ?? (throw CoreError(T('讀取失敗')));

  @override
  Future<void> delete(String name) => native.call<void>('icloud.delete', {'name': name});
}

/// Google Drive backup into the app's private folder (`drive.appdata`, as SMB does).
/// iOS OAuth clients use PKCE and have no secret, so the client id is safe to ship.
class GoogleDrive implements BackupStore {
  GoogleDrive(this.native, this.keychain);
  final NativeBridge native;
  final Keychain keychain;

  static const _clientId = '110585924943-sckliimljjpmsdnsthl3gvrdrejm0tfc.apps.googleusercontent.com';
  static const _scheme = 'com.googleusercontent.apps.110585924943-sckliimljjpmsdnsthl3gvrdrejm0tfc';
  static const _redirect = '$_scheme:/oauth2redirect';
  static const _account = 'google.refresh';

  Future<bool> get signedIn async => (await keychain.load(_account)).isNotEmpty;

  Future<void> signOut() async {
    final token = await keychain.load(_account);
    await keychain.save(_account, '');
    if (token.isEmpty) return;
    try {
      await http.post(Uri.parse('https://oauth2.googleapis.com/revoke'), body: {'token': token});
    } catch (e) {
      AppLog.write('Google 撤銷授權失敗：$e');
    }
  }

  static String _random() {
    final random = Random.secure();
    return base64Url.encode([for (var i = 0; i < 48; i++) random.nextInt(256)]).replaceAll('=', '');
  }

  Future<void> signIn() async {
    final verifier = _random(), state = _random();
    final challenge = base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');
    final url = Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
      'client_id': _clientId,
      'redirect_uri': _redirect,
      'response_type': 'code',
      'scope': 'https://www.googleapis.com/auth/drive.appdata',
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
      'state': state,
    });
    final callback = await native.call<String>('auth.web', {'url': '$url', 'scheme': _scheme});
    final query = Uri.tryParse(callback ?? '')?.queryParameters ?? const {};
    final code = query['code'];
    if (query['state'] != state || code == null) throw CoreError(T('Google 授權失敗'));
    final reply = await _token({
      'grant_type': 'authorization_code',
      'code': code,
      'code_verifier': verifier,
      'redirect_uri': _redirect,
    });
    final refresh = reply['refresh_token'];
    if (refresh is! String) throw CoreError(T('Google 沒有提供長期授權'));
    await keychain.save(_account, refresh);
  }

  Future<Map<String, dynamic>> _token(Map<String, String> fields) async {
    final response = await http
        .post(Uri.parse('https://oauth2.googleapis.com/token'), body: {...fields, 'client_id': _clientId})
        .timeout(const Duration(seconds: 60));
    Map<String, dynamic> json = const {};
    try {
      json = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {}
    if (response.statusCode != 200) {
      if (json['error'] == 'invalid_grant') {
        await keychain.save(_account, '');
        throw CoreError(T('Google 授權已失效，請重新登入'));
      }
      throw CoreError(T('Google 授權失敗：{0}', [json['error_description'] ?? T('未知錯誤')]));
    }
    return json;
  }

  Future<Uint8List> _call(String url, {String method = 'GET', String? type, List<int>? body}) async {
    final refresh = await keychain.load(_account);
    if (refresh.isEmpty) throw CoreError(T('請先登入 Google'));
    final access = (await _token({'grant_type': 'refresh_token', 'refresh_token': refresh}))['access_token'];
    if (access is! String) throw CoreError(T('Google 授權失敗'));
    final request = http.Request(method, Uri.parse(url))..headers['Authorization'] = 'Bearer $access';
    if (type != null) request.headers['Content-Type'] = type;
    if (body != null) request.bodyBytes = body;
    final response = await http.Response.fromStream(await request.send().timeout(const Duration(seconds: 60)));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw CoreError(T('Google Drive 回應 {0}', [response.statusCode]));
    }
    return response.bodyBytes;
  }

  Future<List<({String id, String name})>> _files() async {
    final data = await _call(
      'https://www.googleapis.com/drive/v3/files?spaces=appDataFolder'
      '&orderBy=modifiedTime%20desc&pageSize=100&fields=files(id,name)',
    );
    final files = (jsonDecode(utf8.decode(data)) as Map)['files'] as List? ?? const [];
    return [for (final f in files) (id: (f as Map)['id'] as String, name: f['name'] as String)];
  }

  @override
  Future<List<String>> list() async => [for (final f in await _files()) f.name];

  @override
  Future<void> delete(String name) async {
    for (final file in await _files()) {
      if (file.name == name) await _call('https://www.googleapis.com/drive/v3/files/${file.id}', method: 'DELETE');
    }
  }

  @override
  Future<void> upload(String name, Uint8List data) async {
    final boundary = 'strawmb-${_random()}';
    final head =
        '--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n'
        '${jsonEncode({
          'name': name,
          'parents': ['appDataFolder'],
        })}\r\n'
        '--$boundary\r\nContent-Type: application/json\r\n\r\n';
    await _call(
      'https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart',
      method: 'POST',
      type: 'multipart/related; boundary=$boundary',
      body: [...utf8.encode(head), ...data, ...utf8.encode('\r\n--$boundary--')],
    );
  }

  @override
  Future<Uint8List> download(String name) async {
    final file = (await _files()).where((f) => f.name == name).firstOrNull;
    if (file == null) throw CoreError(T('找不到備份檔'));
    return _call('https://www.googleapis.com/drive/v3/files/${file.id}?alt=media');
  }
}

class WebDavBackup implements BackupStore {
  WebDavBackup(this.target, this.password);
  final RemoteTarget target;
  final String password;

  Future<http.Response> _send(String method, String name, {Uint8List? body, String? depth}) async {
    final base = Uri.tryParse(target.address);
    // The password travels with every request, so only HTTPS is accepted.
    if (base == null || base.scheme.toLowerCase() != 'https' || base.host.isEmpty) {
      throw CoreError(T('WebDAV 網址需以 https:// 開頭'));
    }
    final url = name.isEmpty
        ? base
        : base.replace(pathSegments: [...base.pathSegments.where((s) => s.isNotEmpty), name]);
    final request = http.Request(method, url)
      ..headers['Authorization'] = 'Basic ${base64.encode(utf8.encode('${target.user}:$password'))}';
    if (depth != null) request.headers['Depth'] = depth;
    if (body != null) request.bodyBytes = body;
    final response = await http.Response.fromStream(await request.send().timeout(const Duration(seconds: 60)));
    final code = response.statusCode;
    if (code < 200 || code >= 300) {
      throw CoreError(code == 401 ? T('帳號或密碼錯誤') : (code == 404 ? T('找不到資料夾或備份檔') : T('伺服器回應 {0}', [code])));
    }
    return response;
  }

  @override
  Future<void> upload(String name, Uint8List data) async => _send('PUT', name, body: data);

  @override
  Future<void> delete(String name) async => _send('DELETE', name);

  @override
  Future<Uint8List> download(String name) async => (await _send('GET', name)).bodyBytes;

  @override
  Future<List<String>> list() async {
    final response = await _send('PROPFIND', '', depth: '1');
    return hrefNames(utf8.decode(response.bodyBytes, allowMalformed: true));
  }

  /// The last path part of every href in a PROPFIND reply.
  static List<String> hrefNames(String xml) {
    final names = <String>[];
    for (final m in RegExp(r'<(?:[A-Za-z0-9]+:)?href[^>]*>([^<]+)<', caseSensitive: false).allMatches(xml)) {
      final part = m.group(1)!.split('/').where((s) => s.isNotEmpty).lastOrNull;
      if (part == null) continue;
      try {
        names.add(Uri.decodeComponent(part));
      } catch (_) {
        names.add(part);
      }
    }
    return names;
  }
}

/// SFTP. The server key is remembered from the first connection and a different one is refused later.
class SftpBackup implements BackupStore {
  SftpBackup(this.target, this.password, this.keychain);
  final RemoteTarget target;
  final String password;
  final Keychain keychain;

  Future<R> _session<R>(Future<R> Function(SftpClient sftp, String prefix) body) async {
    final account = 'sftp.hostkey.${target.address}:${target.port}';
    var changed = false;
    final client = SSHClient(
      await SSHSocket.connect(target.address, target.port, timeout: const Duration(seconds: 30)),
      username: target.user,
      onPasswordRequest: () => password,
      onVerifyHostKeyBlob: (type, fingerprint, hostKey) async {
        final print = base64.encode(sha256.convert(hostKey).bytes);
        final known = await keychain.load(account);
        if (known.isEmpty) await keychain.save(account, print);
        changed = known.isNotEmpty && known != print;
        return !changed;
      },
    );
    try {
      final sftp = await client.sftp();
      final folder = target.folder;
      return await body(sftp, folder.isEmpty || folder.endsWith('/') ? folder : '$folder/');
    } catch (e) {
      if (changed) throw CoreError(T('伺服器金鑰與上次不同，已中止連線'));
      rethrow;
    } finally {
      client.close();
    }
  }

  @override
  Future<void> upload(String name, Uint8List data) => _session((sftp, prefix) async {
    final file = await sftp.open(
      '$prefix$name',
      mode: SftpFileOpenMode.write | SftpFileOpenMode.create | SftpFileOpenMode.truncate,
    );
    try {
      await file.writeBytes(data);
    } finally {
      await file.close();
    }
  });

  @override
  Future<Uint8List> download(String name) => _session((sftp, prefix) async {
    final file = await sftp.open('$prefix$name');
    try {
      return await file.readBytes();
    } finally {
      await file.close();
    }
  });

  @override
  Future<void> delete(String name) => _session((sftp, prefix) => sftp.remove('$prefix$name'));

  @override
  Future<List<String>> list() => _session(
    (sftp, prefix) async => [for (final item in await sftp.listdir(prefix.isEmpty ? '.' : prefix)) item.filename],
  );
}
