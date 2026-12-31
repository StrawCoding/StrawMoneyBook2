/// AI 查帳：匯出一個月的帳目與銀行紀錄給任何 AI，再把它給的連結帶回來確認。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ledger_book.dart';
import '../../core/ledger_file.dart';
import '../scope.dart';
import '../widgets/kit.dart';
import '../widgets/report.dart';

const _sessionsFile = 'audit-sessions.json';

/// The last few exports, so that an answer can be matched back to its file. A plain list, as the
/// SwiftUI app wrote it.
List<AuditSession> _sessions(BuildContext context) {
  try {
    final list = jsonDecode(File('${context.store.directory}/$_sessionsFile').readAsStringSync()) as List;
    return [for (final s in list) AuditSession.fromJson((s as Map).cast<String, dynamic>())];
  } catch (_) {
    return [];
  }
}

class AuditScreen extends StatefulWidget {
  const AuditScreen({super.key});

  @override
  State<AuditScreen> createState() => _AuditScreenState();
}

class _AuditScreenState extends State<AuditScreen> {
  String _month = '';

  /// Budget periods that hold entries or bank lines, newest first.
  List<({String key, DayRange range})> _months(BuildContext context) {
    final store = context.store;
    final own = {for (final a in store.book.accountsOf(store.activeLedgerId)) a.id};
    final days = {
      for (final t in store.book.transactions)
        if (t.ledgerId == store.activeLedgerId) t.dayKey,
      for (final b in context.services.pending.items.bank)
        if (own.contains(b.accountId)) b.row.dayKey,
    };
    final found = <String, DayRange>{};
    for (final day in days) {
      final date = CivilDate.tryParse(day);
      if (date == null) continue;
      final period = store.budgetPeriod(date);
      found[period.key] = period.range;
    }
    return [for (final e in found.entries) (key: e.key, range: e.value)]
      ..sort((a, b) => b.range.start.compareTo(a.range.start));
  }

  Future<void> _export(BuildContext context, DayRange range) async {
    final store = context.store;
    try {
      final export = store.book.auditExport(store.activeLedgerId, range, context.services.pending.items, store.today);
      final list = [..._sessions(context).where((s) => s.id != export.session.id), export.session];
      LedgerFile.writeAtomically(
        '${store.directory}/$_sessionsFile',
        jsonEncode([for (final s in list.skip(list.length > 10 ? list.length - 10 : 0)) s.toJson()]),
      );
      await shareBytes(context, 'StrawMB-audit-${range.start}.txt', utf8.encode(export.text));
    } catch (e) {
      if (context.mounted) await alert(context, T('匯出失敗：{0}', [L(e is CoreError ? e.message : '$e')]));
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final months = _months(context);
    final selected =
        months.where((m) => m.key == _month).firstOrNull ??
        months.where((m) => m.range.contains('${store.today}')).firstOrNull ??
        months.firstOrNull;

    return SmbPage(
      title: T('AI 查帳'),
      children: [
        SmbSection(
          title: T('1. 分享給 AI'),
          footer: T('檔案包含該月帳目、帳戶與分類名稱、銀行紀錄。長串號碼會遮掉，但備註與金額會原樣交給你選的 AI 服務。'),
          children: [
            if (selected == null)
              Text(T('還沒有可以查的帳目'), style: TextStyle(color: context.smb.muted))
            else ...[
              MenuPicker(T('月帳'), selected.key, [
                for (final m in months) (m.key, '${m.range.start} ～ ${m.range.end}'),
              ], onChanged: (v) => setState(() => _month = v)),
              Builder(
                builder: (context) => ButtonRow(T('產生查帳檔並分享'), onPressed: () => _export(context, selected.range)),
              ),
            ],
          ],
        ),
        SmbSection(
          title: T('2. 匯入修正'),
          footer: T('複製 AI 給的連結或整段回覆，回到這裡貼上；連結可以點的話直接點也行。套用前會先讓你確認。'),
          children: [
            ButtonRow(
              T('貼上 AI 回覆的連結'),
              onPressed: () async {
                final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
                if (!context.mounted) return;
                if (text.isEmpty) {
                  await alert(context, T('剪貼簿沒有文字'));
                } else {
                  await context.push(AuditReviewScreen(text), dialog: true);
                }
              },
            ),
          ],
        ),
        if (store.canUndoAudit)
          SmbSection(
            children: [
              ButtonRow(
                T('復原上次 AI 查帳'),
                destructive: true,
                onPressed: () async {
                  if (!await confirm(context, T('整本帳回到套用查帳前？之後所有帳本新增或修改的資料會消失，iCloud 帳本同步會關閉。'), action: T('復原'))) {
                    return;
                  }
                  if (!store.undoAudit() && context.mounted) await alert(context, store.takeError());
                },
              ),
            ],
          ),
      ],
    );
  }
}

/// Every change the AI asked for, to be ticked before anything is written.
class AuditReviewScreen extends StatefulWidget {
  const AuditReviewScreen(this.link, {super.key});
  final String link;

  @override
  State<AuditReviewScreen> createState() => _AuditReviewScreenState();
}

class _AuditReviewScreenState extends State<AuditReviewScreen> {
  AuditPlan? _plan;
  final _picked = <int>{};
  String? _failure;
  var _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final store = context.store;
    final reply = auditReply(widget.link);
    if (reply == null) {
      _failure = T('找不到查帳結果，請複製 AI 給的整個連結或整段回覆。');
      return;
    }
    final session = _sessions(context)
        .where((s) => s.id == reply['audit'] && store.book.ledger(s.ledgerId) != null)
        .firstOrNull;
    if (session == null) {
      _failure = T('找不到這次查帳的紀錄。請在產生查帳檔的這支手機上匯入，或重新產生查帳檔。');
      return;
    }
    try {
      final plan = store.book.auditPlan(reply, session, store.today);
      _picked.addAll(plan.changes.where((c) => c.preselected).map((c) => c.id));
      _plan = plan;
    } catch (e) {
      _failure = L(e is CoreError ? e.message : '$e');
    }
  }

  List<String> _balanceChanges(AuditPlan plan) {
    final store = context.store;
    final after = store.book.clone();
    try {
      after.applyAudit(plan, _picked, store.today);
    } catch (_) {
      return const [];
    }
    return [
      for (final a in store.book.accountsOf(plan.session.ledgerId))
        if (store.book.balance(a.id) case final old?)
          if (after.balance(a.id) case final now?)
            if (old != now) '${a.name}：${MoneyFormat.text(old)} → ${MoneyFormat.text(now)}',
    ];
  }

  String _describe(Transaction tx) {
    final store = context.store;
    final what = tx.kind == TransactionKind.transfer
        ? T('轉帳')
        : (tx.categoryId.isEmpty ? T('未分類') : store.categoryName(tx.categoryId));
    return '${tx.dayKey}　$what　${MoneyFormat.text(tx.amountMinor)}\n${store.accountLabel(tx)}'
        '${tx.note.isEmpty ? '' : '　${tx.note}'}';
  }

  Widget _row(AuditPlan plan, AuditChange change) {
    final theme = context.smb;
    void toggle() => setState(() {
      // Related changes are ticked and unticked together.
      final ids = change.group == null
          ? [change.id]
          : [
              for (final c in plan.changes)
                if (c.group == change.group) c.id,
            ];
      _picked.contains(change.id) ? _picked.removeAll(ids) : _picked.addAll(ids);
    });
    final muted = TextStyle(color: theme.muted);
    final danger = TextStyle(color: theme.danger);
    return InkWell(
      onTap: change.problem == null ? toggle : null,
      child: Semantics(
        checked: _picked.contains(change.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Opacity(opacity: change.problem == null ? 1 : 0.3, child: SelectMark(_picked.contains(change.id))),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(
                      switch (change.kind) {
                        AuditKind.add => T('新增'),
                        AuditKind.edit => T('修改'),
                        AuditKind.delete => T('刪除'),
                      },
                      style: TextStyle(
                        color: change.kind == AuditKind.delete ? theme.danger : theme.ok,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (change.before case final before?)
                      Text(
                        _describe(before),
                        style: muted.copyWith(
                          decoration: change.kind == AuditKind.delete || change.after != null
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                    if (change.after case final after?) Text(_describe(after)),
                    if (change.reason.isNotEmpty) Text(change.reason, style: muted),
                    if (change.group != null) Text(T('與其他項目相關，會一起勾選'), style: muted),
                    if (change.possibleDuplicate) Text(T('帳本裡有同日同金額的帳目'), style: danger),
                    if (change.problem case final problem?) Text(T('無法套用：{0}', [L(problem)]), style: danger),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final plan = _plan;
    final balances = plan == null ? const <String>[] : _balanceChanges(plan);
    return FormPage(
      title: T('確認查帳修正'),
      saveLabel: T('套用（{0}）', [_picked.length]),
      canSave: plan != null && _picked.isNotEmpty,
      onSave: () {
        if (plan == null) return _failure;
        if (!store.applyAudit(plan, _picked)) return store.takeError();
        // Said once this sheet is gone.
        Future.microtask(() => store.announce(T('已套用 AI 查帳修正')));
        return null;
      },
      builder: (context) => [
        if (_failure != null) Text(_failure!, style: TextStyle(color: context.smb.danger)),
        if (plan != null)
          SmbSection(
            title:
                '${store.book.ledger(plan.session.ledgerId)?.name ?? ''}　${plan.session.start} ～ ${plan.session.end}',
            footer: T('刪除和疑似重複的項目預設不勾，確認後再自己勾選。'),
            children: [for (final change in plan.changes) _row(plan, change)],
          ),
        if (balances.isNotEmpty) SmbSection(title: T('帳戶餘額變化'), children: [for (final line in balances) Text(line)]),
      ],
    );
  }
}
