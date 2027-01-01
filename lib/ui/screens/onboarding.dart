/// 首次啟動：建立帳本 → 建立帳戶（也可直接從備份恢復），之後是功能介紹 → 開啟備份 → 會員。
library;

import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../app/backup.dart';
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
  Widget build(BuildContext context) => ExcludeSemantics(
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
  const _Steps(this.count, this.current, this.label);
  final int count, current;
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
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

/// The column of these screens: centred, and no wider than 480.
class _Page extends StatelessWidget {
  const _Page({required this.children, this.spacing = 20, this.padding = const EdgeInsets.all(24)});
  final List<Widget> children;
  final double spacing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: padding,
          child: Column(spacing: spacing, children: children),
        ),
      ),
    ),
  );
}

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

  Widget _card(List<Widget> children) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: context.smb.card, borderRadius: BorderRadius.circular(context.smb.radius)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: children),
  );

  Widget _field(String title, String placeholder, TextEditingController controller) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 6,
    children: [
      Text(title, style: TextStyle(color: context.smb.muted, fontSize: 12)),
      Semantics(
        label: title,
        child: TextField(
          controller: controller,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: placeholder,
            filled: false,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: 4),
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final settings = context.services.settings;
    return Scaffold(
      body: SafeArea(
        child: _Page(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
          children: [
            const _Badge('fa-wallet'),
            Column(
              spacing: 8,
              children: [
                Text(
                  T('歡迎使用 StrawMB'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
                ),
                Text(
                  T('兩個步驟完成初始化：建立帳本、建立帳戶。'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.smb.muted, fontSize: 15),
                ),
              ],
            ),
            _Steps(2, _step, T('步驟 {0} / 2', [_step + 1])),
            if (_step == 0)
              Column(
                spacing: 16,
                children: [
                  _card([
                    _field(T('帳本名稱'), T('請輸入帳本名稱'), _ledger),
                    const Divider(),
                    MenuPicker(
                      T('語言'),
                      settings.language,
                      [for (final l in AppLanguage.values) (l, l.title)],
                      inset: false,
                      onChanged: (v) => setState(() {
                        settings.language = v;
                        _ledger.text = T('個人');
                        _group.text = T('現金');
                        _account.text = T('錢包');
                      }),
                    ),
                  ]),
                  PrimaryButton(
                    T('下一步'),
                    onPressed: _ledger.text.trim().isEmpty
                        ? null
                        : () => setState(() {
                            _step = 1;
                            _message = null;
                          }),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TextLink(T('從備份恢復'), onTap: () => context.push(const RestoreScreen())),
                  ),
                ],
              )
            else
              Column(
                spacing: 16,
                children: [
                  _card([
                    _field(T('群組'), T('群組名稱（例如：現金 / 銀行）'), _group),
                    const Divider(),
                    _field(T('第一個帳戶'), T('帳戶名稱（例如：錢包）'), _account),
                    const Divider(),
                    MenuPicker(
                      T('帳戶幣別'),
                      _currency,
                      [
                        for (final c in ['TWD', 'USD', 'JPY', 'CNY', 'HKD', 'EUR']) (c, c),
                      ],
                      inset: false,
                      onChanged: (v) => setState(() => _currency = v),
                    ),
                  ]),
                  PrimaryButton(T('開始使用'), onPressed: _account.text.trim().isEmpty ? null : _finish),
                  TextLink(T('上一步'), onTap: () => setState(() => _step = 0)),
                ],
              ),
            if (_message != null)
              Text(
                _message!,
                textAlign: TextAlign.center,
                style: TextStyle(color: context.smb.danger, fontSize: 13),
              ),
          ],
        ),
      ),
    );
  }
}

/// 歡迎畫面的「從備份恢復」：雲端、伺服器或檔案。
class RestoreScreen extends StatefulWidget {
  const RestoreScreen({super.key});

  @override
  State<RestoreScreen> createState() => _RestoreScreenState();
}

class _RestoreScreenState extends State<RestoreScreen> {
  String? _message;

  void _fail(String message) {
    if (mounted) setState(() => _message = message);
  }

  Future<void> _file() async {
    final store = context.store;
    final navigator = Navigator.of(context);
    final String? text;
    try {
      text = await pickTextFile(['json']);
    } catch (e) {
      return _fail(T('讀取失敗：{0}', [L('$e')]));
    }
    if (text == null) return;
    // Either a StrawMB full backup or an SMB JSON export.
    if (_isFullBackup(text)) {
      if (!store.restore(text)) return _fail(store.takeError());
    } else if (store.importSMB(text) == null) {
      return _fail(store.takeError());
    } else {
      store.announce(T('備份還原成功'));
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
      large: true,
      form: true,
      children: [
        SmbSection(
          children: [
            for (final kind in backups.kinds)
              LinkRow(onTap: () => context.push(BackupScreen(kind, restoreOnly: true)), child: Text(kind.title)),
            ButtonRow(T('從檔案選取（StrawMB 或 SMB）'), onPressed: _file),
          ],
        ),
        if (_message != null) Text(_message!, style: TextStyle(color: context.smb.danger)),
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
        final choice = await actionSheet(
          context,
          '${T('這裡已經有備份')}\n${T('開啟後最多保留 {0} 份，超過時刪除最舊的。', [BackupFiles.defaultKeep])}',
          [(T('改為從備份恢復'), 0, destructive: false), (T('保留舊備份並開啟'), 1, destructive: false)],
        );
        if (choice == 1) {
          backups.setOption(kind, 'keep', BackupFiles.defaultKeep);
          await _enable(kind);
        } else if (choice == 0 && mounted) {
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
    final theme = context.smb;
    const title = TextStyle(fontSize: 22, fontWeight: FontWeight.w700);
    final page = switch (_page) {
      0 => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      child: Column(
                        spacing: 20,
                        children: [
                          const _Badge('fa-grip'),
                          Text(T('特色功能介紹'), style: title, textAlign: TextAlign.center),
                          Text(
                            T('底部「功能」頁可以打開信用卡、訂閱、存錢筒、借貸、請款與證券。'),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: theme.muted),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                PrimaryButton(T('下一步'), onPressed: () => setState(() => _page = 1)),
              ],
            ),
          ),
        ),
      ),
      1 => _Page(
        spacing: 12,
        children: [
          const Padding(padding: EdgeInsets.only(top: 20), child: _Badge('fa-database')),
          Text(T('開啟自動備份'), style: title, textAlign: TextAlign.center),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              T('換手機或刪掉 App 時，可以用備份恢復帳本。'),
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.muted),
            ),
          ),
          for (final kind in backups.kinds)
            if (kind == BackupKind.icloud || kind == BackupKind.google)
              PrimaryButton(
                enabled.contains(kind) ? T('{0} 已開啟', [kind.title]) : T('用 {0} 備份', [kind.title]),
                onPressed: _busy || enabled.contains(kind) ? null : () => _choose(kind),
              ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: TextLink(
              T('WebDAV／SFTP 伺服器'),
              onTap: () async {
                await context.push(const _ServersScreen());
                if (mounted) setState(() {});
              },
            ),
          ),
          if (_busy) const CircularProgressIndicator.adaptive(),
          if (_message != null)
            Text(
              _message!,
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.danger, fontSize: 13),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: TextLink(enabled.isEmpty ? T('暫不開啟') : T('下一步'), onTap: _busy ? null : _afterBackup),
          ),
        ],
      ),
      _ => Column(
        children: [
          Expanded(
            child: SmbList(
              children: [
                Text(T('會員權益'), style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w700)),
                const MembershipBody(),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            child: ListenableBuilder(
              listenable: context.services.membership,
              builder: (context, _) =>
                  PrimaryButton(context.services.membership.isMember ? T('開始使用') : T('略過'), onPressed: _finish),
            ),
          ),
        ],
      ),
    };
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 16),
            _Steps(3, _page, T('第 {0} / {1} 步', [_page + 1, 3])),
            Expanded(child: page),
          ],
        ),
      ),
    );
  }
}

class _ServersScreen extends StatelessWidget {
  const _ServersScreen();

  @override
  Widget build(BuildContext context) => SmbPage(
    title: '',
    children: [
      for (final kind in [BackupKind.webdav, BackupKind.sftp])
        LinkRow(onTap: () => context.push(BackupScreen(kind)), child: Text(kind.title)),
    ],
  );
}
