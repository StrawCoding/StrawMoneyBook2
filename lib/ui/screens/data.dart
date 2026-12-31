/// 備份與匯入匯出, plus removing what deleted accounts and categories left behind.
library;

import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/backup.dart';
import '../../core/ledger_book.dart';
import '../scope.dart';
import '../widgets/kit.dart';
import '../widgets/report.dart';
import 'backup.dart';

/// The text of a chosen file; null when cancelled. Throws when it is not UTF-8.
Future<String?> pickTextFile(List<String> extensions) async {
  final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: extensions);
  if (file == null) return null;
  return utf8.decode(await file.readAsBytes());
}

class DataScreen extends StatefulWidget {
  const DataScreen({super.key});

  @override
  State<DataScreen> createState() => _DataScreenState();
}

class _DataScreenState extends State<DataScreen> {
  var _ranged = false;
  CivilDate? _start, _end;

  static CivilDate _monthBefore(CivilDate day) {
    final (year, month) = day.month == 1 ? (day.year - 1, 12) : (day.year, day.month - 1);
    return CivilDate(year, month, day.day.clamp(1, CivilDate.daysIn(year, month)));
  }

  Future<void> _withFile(List<String> extensions, Future<void> Function(String text) use) async {
    final String? text;
    try {
      text = await pickTextFile(extensions);
    } catch (e) {
      if (mounted) await alert(context, T('讀取失敗'), T('檔案需為 UTF-8 編碼的文字檔'));
      return;
    }
    if (text != null && mounted) await use(text);
  }

  Future<void> _repair(String text, bool csv) async {
    final store = context.store;
    final RepairReport report;
    try {
      report = store.previewRepair(text, csv: csv);
    } catch (e) {
      await alert(context, T('錯誤'), L(e is CoreError ? e.message : '$e'));
      return;
    }
    if (report.isEmpty) return alert(context, T('沒有缺少的資料'));
    final names = {
      'tx': T('交易'), 'account': T('帳戶'), 'category': T('分類'), 'loan': T('借貸'), 'holding': T('證券'), //
      'claim': T('請款單'), 'advance': T('預支款'), 'reimbursement': T('報銷'), 'budget': T('預算'), 'pool': T('共享額度池'),
      'saverule': T('結餘自動轉帳'), 'jar': T('存錢筒'), 'sub': T('訂閱'), 'addon': T('附加項目'), 'rule': T('自動分類規則'),
      'rate': T('匯率'),
    };
    final lines = [
      for (final e in names.entries)
        if (report.added[e.key] case final n?) '${e.value} +$n',
      if (report.filled > 0) T('補齊欄位的紀錄：{0}', [report.filled]),
      if (report.balances.isNotEmpty) ...[
        '',
        T('帳戶餘額變化'),
        for (final b in report.balances)
          '${b.name}：${b.before == null ? T('新帳戶') : MoneyFormat.text(b.before!)} → ${MoneyFormat.text(b.after)}',
      ],
      if (report.entries.isNotEmpty) ...[
        '',
        for (final t in report.entries.take(5)) '${t.dayKey} ${MoneyFormat.text(t.amountMinor)} ${t.note}',
        if (report.entries.length > 5) '…',
      ],
    ];
    if (!await ask(context, T('要補上這些資料嗎？'), message: lines.join('\n'), action: T('補上'))) return;
    if (!mounted) return;
    final ok = store.repairFrom(text, csv: csv);
    await alert(context, ok ? T('修復匯入完成') : store.takeError());
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final backups = context.services.backups;
    final from = _start ?? _monthBefore(store.today), to = _end ?? store.today;
    final name = '${store.activeLedgerName}-${store.today}'.replaceAll('/', '_');

    Widget row(String title, VoidCallback onTap, {bool destructive = false}) =>
        ButtonRow(title, destructive: destructive, onPressed: onTap);

    return SmbPage(
      title: T('備份與匯入'),
      large: true,
      children: [
        SmbSection(
          footer: T('匯出時也可以選「儲存到檔案」自己挑位置。'),
          children: [
            Builder(
              builder: (context) => row(
                T('匯出完整備份'),
                () => shareBytes(context, BackupService.fileName(), utf8.encode(store.backupText())),
              ),
            ),
            row(
              T('從完整備份還原'),
              () => _withFile(['json'], (text) async {
                if (await confirm(context, T('還原會取代目前所有資料'), action: T('取代並還原'))) {
                  if (!store.restore(text) && context.mounted) await alert(context, T('錯誤'), store.takeError());
                }
              }),
            ),
            for (final kind in backups.kinds)
              LinkRow(onTap: () => context.push(BackupScreen(kind)), child: Text(kind.title)),
          ],
        ),
        SmbSection(
          title: T('匯出'),
          children: [
            SwitchRow(T('指定日期範圍'), _ranged, onChanged: (v) => setState(() => _ranged = v)),
            if (_ranged) ...[
              DayRow(T('開始日期'), from, onChanged: (v) => setState(() => _start = v)),
              DayRow(T('結束日期'), to, onChanged: (v) => setState(() => _end = v)),
            ],
            Builder(
              builder: (context) => row(T('匯出目前帳本 CSV'), () {
                final csv = store.book.exportCSV(
                  store.activeLedgerId,
                  from: _ranged ? from : null,
                  to: _ranged ? to : null,
                );
                shareBytes(context, '$name.csv', utf8.encode('\uFEFF$csv'));
              }),
            ),
            Builder(
              builder: (context) => row(T('匯出 Excel'), () {
                shareBytes(
                  context,
                  '$name.xlsx',
                  store.book.exportXLSX(store.activeLedgerId, from: _ranged ? from : null, to: _ranged ? to : null),
                );
              }),
            ),
          ],
        ),
        SmbSection(
          title: T('匯入'),
          footer: T('SMB 備份會新增成另一個帳本，包含帳戶、分類、交易、借貸、證券、預算、存錢筒、訂閱和請款單。CSV 使用 SMB 匯出的欄位；重複匯入同一個檔案會產生重複交易。'),
          children: [
            row(
              T('匯入 SMB 的 JSON 備份'),
              () => _withFile(['json'], (text) async {
                final report = store.importSMB(text);
                await alert(context, report == null ? store.takeError() : T('已匯入：{0}', [L(report.summary)]));
              }),
            ),
            row(
              T('匯入 CSV 到目前帳本'),
              () => _withFile(['csv', 'txt'], (text) async {
                final report = store.importCSV(text);
                await alert(context, report == null ? store.takeError() : T('已匯入：{0}', [L(report.summary)]));
              }),
            ),
          ],
        ),
        SmbSection(
          title: T('修復匯入'),
          footer: T('只補回缺少的資料和空白欄位，不覆蓋、不重複。刪除過但備份裡還有的資料（包含訂閱和自動轉帳）也會補回。寫入前會先列出內容讓你確認。'),
          children: [
            row(T('修復匯入 SMB 的 JSON 備份'), () => _withFile(['json'], (text) => _repair(text, false))),
            row(T('修復匯入 CSV'), () => _withFile(['csv', 'txt'], (text) => _repair(text, true))),
            if (store.canUndoRepair)
              row(T('復原上次修復匯入'), destructive: true, () async {
                if (await confirm(context, T('回到修復匯入前？之後新增或修改的資料會一併消失。'), action: T('復原'))) {
                  if (!store.undoRepair() && context.mounted) await alert(context, T('錯誤'), store.takeError());
                }
              }),
          ],
        ),
        SmbSection(
          footer: T('補刪已刪除帳戶或分類留下的資料。'),
          children: [LinkRow(onTap: () => context.push(const DeletedDataScreen()), child: Text(T('進階管理')))],
        ),
        SmbSection(
          footer: T('iCloud、Google Drive、WebDAV、SFTP 上的備份和已同步到 iCloud 的帳本不會刪除。需要保留資料請先匯出備份。'),
          children: [
            row(T('刪除所有本機資料'), destructive: true, () async {
              if (!await confirm(context, T('這支手機上的帳本、設定和儲存的密碼會全部刪除。'), action: T('繼續刪除'))) return;
              if (!context.mounted) return;
              if (!await ask(context, T('確定刪除？無法復原。'), action: T('刪除'), destructive: true)) return;
              if (!context.mounted) return;
              final services = context.services;
              final navigator = Navigator.of(context);
              await services.eraseAll(store);
              navigator.popUntil((r) => r.isFirst);
            }),
          ],
        ),
      ],
    );
  }
}

/// 進階管理：補刪已刪除帳戶、分類留下的紀錄。
class DeletedDataScreen extends StatelessWidget {
  const DeletedDataScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final all = store.book.deletedLeftovers(store.activeLedgerId, store.today);

    List<Widget> section(String title, List<DeletedLeftover> items) => [
      if (items.isNotEmpty)
        SmbSection(
          title: title,
          footer: items.first.isAccount
              ? T('和其他帳戶之間的轉帳、跨帳戶退款，以及借貸、請款、證券產生的紀錄會保留。')
              : T('已結帳的信用卡交易，以及借貸、請款、證券產生的紀錄會保留。'),
          children: [
            for (final item in items)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Text(item.name),
                    if (item.kept > 0) Text(T('另有 {0} 筆會保留', [item.kept]), style: const TextStyle(fontSize: 12)),
                    if (item.removable > 0)
                      TextLink(
                        T('刪除 {0} 筆紀錄', [item.removable]),
                        color: context.smb.danger,
                        onTap: () async {
                          if (!await confirm(
                            context,
                            T('刪除「{0}」的 {1} 筆紀錄？無法復原。', [item.name, item.removable]),
                            action: T('刪除資料'),
                          )) {
                            return;
                          }
                          final ok = store.run(
                            (b) => item.isAccount
                                ? b.removeAccountData(item.id)
                                : b.removeCategoryData(item.id, store.today),
                          );
                          if (!ok && context.mounted) await alert(context, store.takeError());
                        },
                      ),
                  ],
                ),
              ),
          ],
        ),
    ];

    return SmbPage(
      title: T('進階管理'),
      large: true,
      form: true,
      children: [
        if (all.isEmpty) Text(T('沒有已刪除帳戶或分類留下的資料')),
        ...section(T('已刪除的帳戶'), [
          for (final i in all)
            if (i.isAccount) i,
        ]),
        ...section(T('已刪除的分類'), [
          for (final i in all)
            if (!i.isAccount) i,
        ]),
      ],
    );
  }
}
