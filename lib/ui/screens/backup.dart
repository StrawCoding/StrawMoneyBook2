/// One backup destination: its settings, "back up now" and the files to restore from.
library;

import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../app/app_log.dart';
import '../../app/backup.dart';
import '../../core/dates.dart';
import '../scope.dart';
import '../widgets/kit.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen(this.kind, {super.key, this.restoreOnly = false});
  final BackupKind kind;

  /// Only signing in and the list to restore from.
  final bool restoreOnly;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  final _fields = {
    for (final f in ['address', 'port', 'user', 'folder', 'password']) f: TextEditingController(),
  };
  var _files = <String>[];
  var _busy = false, _signedIn = false, _loaded = false;
  String? _message;

  BackupKind get _kind => widget.kind;
  bool get _server => _kind == BackupKind.webdav || _kind == BackupKind.sftp;
  bool get _ready => switch (_kind) {
    BackupKind.google => _signedIn,
    BackupKind.icloud => true,
    _ => _fields['address']!.text.isNotEmpty && _fields['user']!.text.isNotEmpty,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _load();
  }

  Future<void> _load() async {
    final backups = context.services.backups;
    if (_server) {
      for (final f in ['address', 'port', 'user', 'folder']) {
        _fields[f]!.text = backups.remote(_kind, f);
      }
      if (_fields['port']!.text.isEmpty) _fields['port']!.text = '22';
    }
    try {
      if (_server) _fields['password']!.text = await backups.keychain.load(backups.passwordAccount(_kind));
      if (_kind == BackupKind.google) _signedIn = await backups.google.signedIn;
    } catch (e) {
      _message = BackupService.describe(e);
    }
    if (!mounted) return;
    setState(() {});
    if (_ready) await _run(_refresh);
  }

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _refresh() async {
    final files = await context.services.backups.list(_kind);
    if (mounted) setState(() => _files = files);
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    AppLog.write('連線開始 ${_kind.name}');
    try {
      await work();
    } catch (e) {
      AppLog.write('連線失敗 ${_kind.name}：$e');
      if (mounted) _message = T('失敗：{0}', [BackupService.describe(e)]);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _restore(String name) => _run(() async {
    final store = context.store;
    final data = await context.services.backups.download(_kind, name);
    if (!mounted) return;
    if (await confirm(context, T('還原會取代目前所有資料'), action: T('取代並還原'))) {
      if (!store.restore(utf8.decode(data))) {
        _message = store.takeError();
      } else if (widget.restoreOnly && mounted) {
        // The welcome screens have given way to the app underneath.
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    }
  });

  Widget _option(String title, int value, List<int> choices, String Function(int) label, String key) => MenuPicker(
    title,
    value,
    [for (final c in choices) (c, label(c))],
    onChanged: (v) => setState(() => context.services.backups.setOption(_kind, key, v)),
  );

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final backups = context.services.backups;
    final theme = context.smb;

    Widget field(String key, String label, {bool obscure = false, bool number = false}) => Field(
      label,
      _fields[key]!,
      raw: true,
      url: key == 'address',
      obscure: obscure,
      number: number,
      onChanged: (v) {
        if (key == 'password') {
          backups.keychain.save(backups.passwordAccount(_kind), v);
        } else {
          backups.setRemote(_kind, key, v);
        }
        setState(() {});
      },
    );

    final last = backups.lastBackup(_kind);
    final off = _busy || !_ready;
    return SmbPage(
      title: _kind.title,
      // Large where it follows 從備份恢復, as the pages of the welcome screens are.
      large: widget.restoreOnly,
      form: true,
      children: [
        if (_server)
          SmbSection(
            title: T('伺服器'),
            children: [
              field('address', _kind == BackupKind.webdav ? 'https://example.com/dav/backup/' : T('主機名稱')),
              if (_kind == BackupKind.sftp) ...[field('port', T('連接埠'), number: true), field('folder', T('資料夾（可空白）'))],
              field('user', T('帳號')),
              field('password', T('密碼'), obscure: true),
            ],
          ),
        if (_kind == BackupKind.google)
          SmbSection(
            footer: T('備份存放在 Google Drive 的 App 專屬資料夾；StrawMB 看不到你的其他檔案。'),
            children: [
              if (_signedIn)
                ButtonRow(
                  T('登出 Google'),
                  destructive: true,
                  onPressed: () => _run(() async {
                    await backups.google.signOut();
                    _signedIn = false;
                    _files = [];
                  }),
                )
              else
                ButtonRow(
                  T('登入 Google'),
                  onPressed: () => _run(() async {
                    await backups.google.signIn();
                    _signedIn = true;
                    await _refresh();
                  }),
                ),
              if (!_signedIn && _message != null) Text(_message!),
            ],
          ),
        if (_kind != BackupKind.google || _signedIn) ...[
          if (!widget.restoreOnly)
            SmbSection(
              title: T('自動備份'),
              footer: [
                T('App 開啟時執行。每次備份存成一個檔案，超過保留份數時刪除最舊的；舊版的每日備份不會刪除。'),
                if (last != null)
                  T('上次備份：{0}', ['${DayKeys.date(CivilDate.fromDateTime(last))} ${DayKeys.time(last)}']),
              ].join('\n'),
              footerError: backups.lastError(_kind).isEmpty ? null : T('上次失敗：{0}', [backups.lastError(_kind)]),
              children: [
                SwitchRow(
                  T('啟用自動備份'),
                  backups.autoEnabled(_kind),
                  onChanged: (v) => setState(() => backups.setOption(_kind, 'enabled', v)),
                ),
                if (backups.autoEnabled(_kind)) ...[
                  _option(
                    T('自動備份間隔'),
                    backups.intervalHours(_kind),
                    [6, 12, 24, 72, 168],
                    (h) => h < 24 ? T('{0} 小時', [h]) : T('{0} 天', [h ~/ 24]),
                    'interval',
                  ),
                  SwitchRow(
                    T('資料更動後自動備份'),
                    backups.onChange(_kind),
                    onChanged: (v) => setState(() => backups.setOption(_kind, 'onChange', v)),
                  ),
                ],
                _option(T('保留份數'), backups.keep(_kind), [1, 3, 5, 10, 30], (n) => T('{0} 份', [n]), 'keep'),
              ],
            ),
          SmbSection(
            children: [
              if (!widget.restoreOnly)
                ButtonRow(
                  T('立即備份'),
                  onPressed: off
                      ? null
                      : () => _run(() async {
                          await backups.upload(_kind, store.backupText());
                          await _refresh();
                          _message = T('備份完成');
                        }),
                ),
              ButtonRow(T('重新讀取備份清單'), onPressed: off ? null : () => _run(_refresh)),
            ],
          ),
          SmbSection(
            title: T('從備份還原（點一下還原，左滑刪除）'),
            children: [
              if (_files.isEmpty) Text(T('還沒有備份'), style: TextStyle(color: theme.muted)),
              for (final name in _files)
                SwipeActions(
                  key: ValueKey(name),
                  fullSwipe: false,
                  actions: [if (!off) (T('刪除'), () => _delete(name), destructive: true)],
                  child: ButtonRow(name, onPressed: off ? null : () => _restore(name)),
                ),
            ],
          ),
          if (_busy) const ProgressRow(),
          if (_message != null) Text(_message!),
        ],
      ],
    );
  }

  Future<void> _delete(String name) async {
    final backups = context.services.backups;
    if (!await ask(context, T('刪除這個備份？無法復原。'), message: name, action: T('刪除'), destructive: true)) return;
    await _run(() async {
      await backups.delete(_kind, name);
      await _refresh();
    });
  }
}
