/// 首次啟動：建立帳本 → 建立帳戶（也可直接從備份恢復），之後是功能介紹 → 開啟備份 → 會員。
library;

import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../app/backup.dart';
import '../../app/rate_sync.dart' show currencyCodes;
import '../../core/sync_timing.dart';
import '../scope.dart';
import '../widgets/kit.dart';
import 'backup.dart';
import 'data.dart' show pickTextFile;
import 'membership.dart';

/// The square mark above the welcome and intro titles.
class _Badge extends StatelessWidget {
  const _Badge(this.icon);
  final String icon;

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 88,
      height: 88,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: context.smb.primary, borderRadius: BorderRadius.circular(24)),
      child: Fa(icon, size: 40, color: context.smb.onPrimary),
    ),
  );
}

class _Steps extends StatelessWidget {
  const _Steps(this.count, this.current);
  final int count, current;

  @override
  Widget build(BuildContext context) => Semantics(
    label: T('第 {0} / {1} 步', [current + 1, count]),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          Container(
            width: 32,
            height: 4,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2),
              color: i <= current ? context.smb.primary : context.smb.muted.withValues(alpha: 0.3),
            ),
          ),
      ],
    ),
  );
}

Widget _title(BuildContext context, String title, String detail) => Column(
  children: [
    Text(
      title,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
    ),
    const SizedBox(height: 8),
    Text(
      detail,
      textAlign: TextAlign.center,
      style: TextStyle(color: context.smb.muted),
    ),
  ],
);

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  final _ledger = TextEditingController(text: T('個人'));
  final _group = TextEditingController(text: T('現金'));
  final _account = TextEditingController(text: T('錢包'));
  var _currency = 'TWD', _step = 0;
  String? _message;

  @override
  void initState() {
    super.initState();
    // Set up front, so that the introduction also follows a restore.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.services.settings.set('intro.pending', true);
    });
  }

  @override
  void dispose() {
    for (final c in [_ledger, _group, _account]) {
      c.dispose();
    }
    super.dispose();
  }

  void _finish() {
    final store = context.store;
    // Set before the first ledger appears, so that the introduction follows.
    context.services.settings.set('intro.pending', true);
    final ok = store.completeSetup(
      ledger: _ledger.text,
      group: _group.text.trim(),
      account: _account.text,
      currency: _currency,
    );
    if (!ok) {
      setState(() => _message = store.takeError());
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.services.settings;
    return Scaffold(
      body: SafeArea(
        child: SmbList(
          children: [
            const SizedBox(height: 12),
            const _Badge('fa-wallet'),
            _title(context, T('歡迎使用 StrawMB'), T('兩個步驟完成初始化：建立帳本、建立帳戶。')),
            _Steps(2, _step),
            if (_step == 0) ...[
              Field(T('帳本名稱'), _ledger, onChanged: (_) => setState(() {})),
              SmbSection(
                children: [
                  PickerRow(
                    T('語言'),
                    settings.language.name,
                    [
                      PickGroup(T('語言'), [for (final l in AppLanguage.values) PickOption(l.name, l.title)]),
                    ],
                    onChanged: (v) => setState(() {
                      settings.language = AppLanguage.values.byName(v);
                      _ledger.text = T('個人');
                      _group.text = T('現金');
                      _account.text = T('錢包');
                    }),
                  ),
                ],
              ),
              WideButton(T('下一步'), onPressed: _ledger.text.trim().isEmpty ? null : () => setState(() => _step = 1)),
              WideButton(T('從備份恢復'), secondary: true, onPressed: () => context.push(const RestoreScreen())),
            ] else ...[
              Field(T('群組'), _group, hint: T('群組名稱（例如：現金 / 銀行）')),
              Field(T('第一個帳戶'), _account, onChanged: (_) => setState(() {})),
              SmbSection(
                children: [
                  PickerRow(T('帳戶幣別'), _currency, [
                    PickGroup(T('幣別'), [for (final c in currencyCodes) PickOption(c, c)]),
                  ], onChanged: (v) => setState(() => _currency = v)),
                ],
              ),
              WideButton(T('開始使用'), onPressed: _account.text.trim().isEmpty ? null : _finish),
              WideButton(T('上一步'), secondary: true, onPressed: () => setState(() => _step = 0)),
            ],
            if (_message != null) Text(_message!, style: TextStyle(color: context.smb.danger)),
          ],
        ),
      ),
    );
  }
}

/// 歡迎畫面的「從備份恢復」：雲端、伺服器或檔案。
class RestoreScreen extends StatelessWidget {
  const RestoreScreen({super.key});

  Future<void> _file(BuildContext context) async {
    final store = context.store;
    final navigator = Navigator.of(context);
    final String? text;
    try {
      text = await pickTextFile(['json']);
    } catch (_) {
      if (context.mounted) await alert(context, T('讀取失敗'));
      return;
    }
    if (text == null) return;
    // Either a StrawMB full backup or an SMB JSON export.
    if (_isFullBackup(text)) {
      if (!store.restore(text) && context.mounted) return alert(context, T('錯誤'), store.takeError());
    } else if (store.importSMB(text) == null) {
      if (context.mounted) return alert(context, T('錯誤'), store.takeError());
      return;
    }
    if (navigator.mounted) navigator.popUntil((r) => r.isFirst);
  }

  static bool _isFullBackup(String text) {
    try {
      final json = jsonDecode(text);
      return json is Map && json.containsKey('version') && json.containsKey('ledgers');
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final backups = context.services.backups;
    return SmbPage(
      title: T('從備份恢復'),
      children: [
        SmbSection(
          children: [
            for (final kind in backups.kinds)
              EntryRow(
                title: kind.title,
                chevron: true,
                onTap: () => context.push(BackupScreen(kind, restoreOnly: true)),
              ),
            EntryRow(title: T('從檔案選取（StrawMB 或 SMB）'), onTap: () => _file(context)),
          ],
        ),
      ],
    );
  }
}

class IntroScreen extends StatefulWidget {
  const IntroScreen({super.key});

  @override
  State<IntroScreen> createState() => _IntroScreenState();
}

class _IntroScreenState extends State<IntroScreen> {
  var _page = 0, _busy = false;
  String? _message;

  void _finish() => context.services.settings.set('intro.pending', false);

  /// Members have nothing to buy.
  void _afterBackup() => context.services.membership.isMember ? _finish() : setState(() => _page = 2);

  Future<void> _enable(BackupKind kind) async {
    final backups = context.services.backups;
    final store = context.store;
    await backups.upload(kind, store.backupText());
    backups
      ..setOption(kind, 'enabled', true)
      ..setOption(kind, 'onChange', true);
  }

  /// Turns automatic backup on for one destination, after a first backup has really worked.
  Future<void> _choose(BackupKind kind) async {
    final backups = context.services.backups;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (kind == BackupKind.google && !await backups.google.signedIn) await backups.google.signIn();
      if ((await backups.list(kind)).isEmpty) {
        await _enable(kind);
      } else if (mounted) {
        // Old-file cleanup would eat into what is already there, so ask first.
        final keep = await confirm(
          context,
          T('這裡已經有備份'),
          message: T('開啟後最多保留 {0} 份，超過時刪除最舊的。要保留舊備份並開啟嗎？選「取消」可改為從備份恢復。', [BackupFiles.defaultKeep]),
          action: T('保留舊備份並開啟'),
          destructive: false,
        );
        if (keep) {
          backups.setOption(kind, 'keep', BackupFiles.defaultKeep);
          await _enable(kind);
        } else if (mounted) {
          await context.push(BackupScreen(kind, restoreOnly: true));
        }
      }
    } catch (e) {
      _message = T('失敗：{0}', [BackupService.describe(e)]);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final backups = context.services.backups;
    final enabled = backups.kinds.where(backups.autoEnabled).toList();
    final children = switch (_page) {
      0 => [
        const _Badge('fa-grip'),
        _title(context, T('特色功能介紹'), T('底部「功能」頁可以打開信用卡、訂閱、存錢筒、借貸、請款與證券。')),
        WideButton(T('下一步'), onPressed: () => setState(() => _page = 1)),
      ],
      1 => [
        const _Badge('fa-database'),
        _title(context, T('開啟自動備份'), T('換手機或刪掉 App 時，可以用備份恢復帳本。')),
        for (final kind in backups.kinds)
          if (kind == BackupKind.icloud || kind == BackupKind.google)
            WideButton(
              enabled.contains(kind) ? T('{0} 已開啟', [kind.title]) : T('用 {0} 備份', [kind.title]),
              onPressed: _busy || enabled.contains(kind) ? null : () => _choose(kind),
            ),
        for (final kind in [BackupKind.webdav, BackupKind.sftp])
          WideButton(
            T('設定 {0}', [kind.title]),
            secondary: true,
            onPressed: () async {
              await context.push(BackupScreen(kind));
              if (mounted) setState(() {});
            },
          ),
        if (_busy) const Center(child: CircularProgressIndicator()),
        if (_message != null) Text(_message!, style: TextStyle(color: context.smb.danger)),
        WideButton(enabled.isEmpty ? T('暫不開啟') : T('下一步'), secondary: true, onPressed: _busy ? null : _afterBackup),
      ],
      _ => [
        const MembershipBody(),
        WideButton(context.services.membership.isMember ? T('開始使用') : T('略過'), onPressed: _finish),
      ],
    };
    return Scaffold(
      body: SafeArea(child: SmbList(children: [_Steps(3, _page), const SizedBox(height: 12), ...children])),
    );
  }
}
