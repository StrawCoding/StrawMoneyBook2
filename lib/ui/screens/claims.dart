/// 報銷 and 請款單.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/ledger_book.dart';
import '../scope.dart';
import '../widgets/kit.dart';
import '../widgets/report.dart';
import 'claim_report.dart';

/// Ticked list of advances that may offset what is received.
List<Widget> _advanceRows(List<Advance> usable, Set<String> picked, VoidCallback changed) => [
  for (final a in usable)
    EntryRow(
      selected: picked.contains(a.id),
      title: a.note.isEmpty ? T('代收') : a.note,
      amount: MoneyFormat.text(a.availableMinor),
      onTap: () {
        picked.contains(a.id) ? picked.remove(a.id) : picked.add(a.id);
        changed();
      },
    ),
];

class ReimbursementScreen extends StatefulWidget {
  const ReimbursementScreen({super.key});

  @override
  State<ReimbursementScreen> createState() => _ReimbursementScreenState();
}

class _ReimbursementScreenState extends State<ReimbursementScreen> {
  var _done = false;
  final _picked = <String>{};

  Future<void> _act(Transaction tx) async {
    final store = context.store;
    final settled = store.book.reimbursement(tx.id)?.settled == true;
    if (_done && !settled) return alert(context, store.titleOf(tx), T('這筆是由請款單收款，請到請款單取消。'));
    final choice = await actionSheet(context, store.titleOf(tx), [
      if (!_done) ...[
        (T('標記已報銷'), 1, destructive: false),
        (T('設定報銷金額'), 2, destructive: false),
      ] else
        (T('取消報銷'), 3, destructive: true),
    ]);
    if (!mounted) return;
    if (choice == 1) await context.push(SettleForm([tx.id]), dialog: true);
    if (choice == 2) await context.push(TargetForm(tx), dialog: true);
    if (choice == 3) store.run((b) => b.cancelSettlement(tx.id));
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final ledgerId = store.activeLedgerId;
    final items = _done ? store.book.reimbursedExpenses(ledgerId) : store.book.pendingReimbursements(ledgerId);
    _picked.retainAll({for (final t in items) t.id});
    final total = items.fold<int>(0, (s, t) => s + store.book.claimableMinor(t));
    final advances = store.book.advances.where((a) => a.ledgerId == ledgerId).toList();

    Widget row(Transaction tx) {
      final claimable = store.book.claimableMinor(tx);
      final original = tx.baseMinor.abs();
      final offset = store.book.reimbursement(tx.id)?.advances?.values.fold<int>(0, (a, b) => a + b) ?? 0;
      return Row(
        children: [
          if (!_done)
            IconButton(
              tooltip: T('選取'),
              onPressed: () => setState(() => _picked.contains(tx.id) ? _picked.remove(tx.id) : _picked.add(tx.id)),
              icon: Icon(
                _picked.contains(tx.id) ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                color: _picked.contains(tx.id) ? context.smb.primary : context.smb.muted,
              ),
            ),
          Expanded(
            child: EntryRow(
              icon: store.categoryIcon(tx.categoryId),
              title: store.titleOf(tx),
              detail: tx.note.isEmpty ? tx.dayKey : '${tx.dayKey} · ${tx.note}',
              notes: [
                if (claimable != original) T('原支出 {0}', [MoneyFormat.text(original)]),
                if (offset > 0) T('代收沖銷 {0}', [MoneyFormat.text(offset)]),
              ],
              amount: MoneyFormat.text(claimable),
              onTap: () => _act(tx),
            ),
          ),
        ],
      );
    }

    return SmbPage(
      title: T('報銷'),
      children: [
        SegmentRow(
          [(false, T('待報銷')), (true, T('已報銷'))],
          _done,
          onChanged: (v) => setState(() {
            _done = v;
            _picked.clear();
          }),
        ),
        SmbSection(
          title: T('合計 {0}', [MoneyFormat.text(total)]),
          children: [
            if (items.isEmpty)
              Text(
                _done ? T('沒有已報銷的支出') : T('記帳時在附加資訊開啟「報銷」，就會出現在這裡'),
                style: TextStyle(color: context.smb.muted, fontSize: 13),
              ),
            for (final tx in items) row(tx),
          ],
        ),
        if (!_done && items.isNotEmpty)
          SmbSection(
            children: [
              ButtonRow(
                _picked.length == items.length ? T('取消全選') : T('全選'),
                onPressed: () => setState(() {
                  if (_picked.length == items.length) {
                    _picked.clear();
                  } else {
                    _picked.addAll(items.map((t) => t.id));
                  }
                }),
              ),
              ButtonRow(
                T('批次報銷（{0}）', [_picked.length]),
                onPressed: _picked.isEmpty ? null : () => context.push(SettleForm(_picked.toList()), dialog: true),
              ),
              ButtonRow(
                T('加入請款單（{0}）', [_picked.length]),
                onPressed: _picked.isEmpty
                    ? null
                    : () => context.push(ClaimForm(preselected: _picked.toList()), dialog: true),
              ),
            ],
          ),
        SmbSection(
          title: T('代收款（收款時可沖銷）'),
          children: [
            for (final a in advances)
              SwipeDelete(
                key: ValueKey(a.id),
                onDelete: () => store.run((b) => b.deleteAdvance(a.id)),
                child: EntryRow(
                  title: a.note.isEmpty ? T('代收') : a.note,
                  detail: '${a.dayKey} · ${store.accountName(a.accountId)}',
                  amount: T('剩 {0}', [MoneyFormat.text(a.availableMinor)]),
                ),
              ),
            ButtonRow(T('新增代收款'), onPressed: () => context.push(const AdvanceForm(), dialog: true)),
          ],
        ),
      ],
    );
  }
}

/// Marks expenses reimbursed. One expense may take a partial amount; several use each pending amount.
class SettleForm extends StatefulWidget {
  const SettleForm(this.ids, {super.key});
  final List<String> ids;

  @override
  State<SettleForm> createState() => _SettleFormState();
}

class _SettleFormState extends State<SettleForm> {
  final _amount = TextEditingController();
  var _account = '';
  CivilDate? _day;
  final _advances = <String>{}, _copyTo = <String>{};

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final chosen = store.book.transactions.where((t) => widget.ids.contains(t.id)).toList();
    final total = chosen.fold<int>(0, (s, t) => s + store.book.claimableMinor(t));
    final available = store.book.advances
        .where((a) => a.ledgerId == store.activeLedgerId && a.availableMinor > 0)
        .toList();
    final others = store.book.ledgers.where((l) => l.id != store.activeLedgerId).toList();
    final day = _day ?? store.today;
    return FormPage(
      title: T('標記已報銷'),
      onSave: () {
        int? partial;
        if (widget.ids.length == 1 && _amount.text.trim().isNotEmpty) {
          partial = positiveMinor(_amount.text);
          if (partial == null) return T('金額格式錯誤');
        }
        // All or nothing: `run` only keeps the copy when every settlement succeeds.
        final ok = store.run((b) {
          for (final tx in chosen) {
            final value = partial ?? b.claimableMinor(tx);
            b.settleExpense(tx.id, value, _account, '$day', advanceIds: _advances.toList());
            for (final target in _copyTo) {
              b.copyExpense(tx.id, target, amountMinor: value, day: '$day');
            }
          }
        });
        return ok ? null : store.takeError();
      },
      builder: (context) => [
        Text(T('{0} 筆，待報銷 {1}', [chosen.length, MoneyFormat.text(total)])),
        if (widget.ids.length == 1) Field(T('金額（空白＝全部）'), _amount, number: true),
        PickerRow(
          T('收款帳戶'),
          _account,
          accountGroups(store.activeAccounts),
          onChanged: (v) => setState(() => _account = v),
        ),
        DayRow(T('日期'), day, onChanged: (v) => setState(() => _day = v)),
        if (others.isNotEmpty)
          SmbSection(
            title: T('同步記一筆支出到其他帳本'),
            children: [
              for (final l in others)
                SwitchRow(
                  l.name,
                  _copyTo.contains(l.id),
                  onChanged: (on) => setState(() => on ? _copyTo.add(l.id) : _copyTo.remove(l.id)),
                ),
            ],
          ),
        if (available.isNotEmpty)
          SmbSection(title: T('用代收款沖銷'), children: _advanceRows(available, _advances, () => setState(() {}))),
      ],
    );
  }
}

class TargetForm extends StatefulWidget {
  const TargetForm(this.tx, {super.key});
  final Transaction tx;

  @override
  State<TargetForm> createState() => _TargetFormState();
}

class _TargetFormState extends State<TargetForm> {
  TextEditingController? _text;

  @override
  void dispose() {
    _text?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final text = _text ??= TextEditingController(text: MoneyFormat.editable(store.book.claimableMinor(widget.tx)));
    return FormPage(
      title: T('設定報銷金額'),
      onSave: () {
        int? target;
        if (text.text.trim().isNotEmpty) {
          target = signedMinor(text.text);
          if (target == null || target < 0) return T('金額格式錯誤');
        }
        final ok = store.run((b) => b.setReimbursementTarget(widget.tx.id, target));
        return ok ? null : store.takeError();
      },
      builder: (context) => [
        Text(T('原支出 {0}', [MoneyFormat.text(widget.tx.baseMinor.abs())])),
        Field(T('報銷金額（空白＝原支出）'), text, number: true),
      ],
    );
  }
}

class AdvanceForm extends StatefulWidget {
  const AdvanceForm({super.key});

  @override
  State<AdvanceForm> createState() => _AdvanceFormState();
}

class _AdvanceFormState extends State<AdvanceForm> {
  final _amount = TextEditingController(), _back = TextEditingController(), _note = TextEditingController();
  var _account = '';
  CivilDate? _day;

  @override
  void dispose() {
    for (final c in [_amount, _back, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final day = _day ?? store.today;
    return FormPage(
      title: T('新增代收款'),
      onSave: () {
        if (_account.isEmpty) return T('請選擇帳戶');
        final value = positiveMinor(_amount.text);
        if (value == null) return T('金額格式錯誤');
        final back = _back.text.trim().isEmpty ? null : positiveMinor(_back.text);
        if (_back.text.trim().isNotEmpty && (back == null || back > value)) return T('金額格式錯誤');
        final ok = store.run(
          (b) => b.addAdvance(
            ledgerId: store.activeLedgerId,
            accountId: _account,
            amountMinor: value,
            day: '$day',
            note: _note.text,
            returnMinor: back,
          ),
        );
        return ok ? null : store.takeError();
      },
      builder: (context) => [
        Field(T('金額'), _amount, number: true),
        Field(T('退回金額（選填，不可沖銷）'), _back, number: true),
        PickerRow(
          T('入帳帳戶'),
          _account,
          accountGroups(store.activeAccounts),
          onChanged: (v) => setState(() => _account = v),
        ),
        DayRow(T('日期'), day, onChanged: (v) => setState(() => _day = v)),
        Field(T('備註'), _note),
      ],
    );
  }
}

String claimStatusLabel(ClaimSheet sheet, LedgerBook book) {
  if (sheet.paidDay != null) return T('已完成');
  if (book.claimPaid(sheet) > 0) return T('收款中');
  return switch (sheet.status ?? 'draft') {
    'submitted' => T('已送出'),
    'in_review' => T('審核中'),
    'approved' => T('待入帳'),
    'rejected' => T('已作廢'),
    _ => T('草稿'),
  };
}

String claimTypeLabel(ClaimItem i) => i.source == ClaimItemSource.advance ? T('代收') : (i.isIncome ? T('收入') : T('支出'));
String claimSourceLabel(ClaimItem i) => switch (i.source) {
  ClaimItemSource.manual => T('手動項目'),
  ClaimItemSource.reimbursement => T('導入報銷'),
  ClaimItemSource.loan => T('導入借出'),
  ClaimItemSource.advance => T('代收項目'),
};
String claimItemTitle(ClaimItem i) => i.title.isEmpty ? T('未命名項目') : i.title;

class _Badge extends StatelessWidget {
  const _Badge(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: ShapeDecoration(color: Colors.grey.withValues(alpha: 0.18), shape: const StadiumBorder()),
    child: Text(text, style: TextStyle(color: context.smb.muted, fontSize: 11)),
  );
}

class ClaimsScreen extends StatefulWidget {
  const ClaimsScreen({super.key});

  @override
  State<ClaimsScreen> createState() => _ClaimsScreenState();
}

class _ClaimsScreenState extends State<ClaimsScreen> {
  var _completed = false;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final sheets = store.claims.where((c) => (c.paidDay != null) == _completed).toList();
    final open = store.claims
        .where((c) => c.paidDay == null && c.status != 'rejected')
        .fold<int>(0, (s, c) => s + store.book.claimRemaining(c));
    final theme = context.smb;
    final small = TextStyle(color: theme.muted, fontSize: 12);

    Widget row(ClaimSheet sheet) {
      final paid = store.book.claimPaid(sheet), remaining = store.book.claimRemaining(sheet);
      return InkWell(
        onTap: () => context.push(ClaimScreen(sheet.id)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      spacing: 4,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                sheet.title.isEmpty ? T('未命名請款單') : sheet.title,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ),
                            Text(
                              MoneyFormat.text(store.book.claimTotal(sheet)),
                              style: amountStyle(theme.text, 17, FontWeight.w400),
                            ),
                          ],
                        ),
                        Row(
                          spacing: 6,
                          children: [
                            _Badge(claimStatusLabel(sheet, store.book)),
                            Text(T('{0} 項', [store.book.claimItems(sheet).length]), style: small),
                            Expanded(
                              child: Text(
                                sheet.counterparty ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: small,
                              ),
                            ),
                            Text(sheet.updatedDay ?? sheet.createdDay, style: small),
                          ],
                        ),
                        if (paid > 0 && remaining > 0) InfoRow(T('剩餘未收'), MoneyFormat.text(remaining), size: 12),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(CupertinoIcons.chevron_right, size: 16, color: theme.muted),
                ],
              ),
              if (sheet.paidDay == null && sheet.status != 'rejected' && remaining > 0)
                TextButton(
                  style: TextButton.styleFrom(backgroundColor: theme.primary.withValues(alpha: 0.16)),
                  onPressed: () => context.push(PayClaimForm(sheet), dialog: true),
                  child: Text(T('入帳')),
                ),
            ],
          ),
        ),
      );
    }

    return SmbPage(
      title: T('請款單'),
      children: [
        SmbSection(
          children: [
            InfoRow(T('待完成請款'), MoneyFormat.text(open)),
            ButtonRow(
              T('新增請款單'),
              icon: CupertinoIcons.plus,
              onPressed: () => context.push(const ClaimForm(), dialog: true),
            ),
          ],
        ),
        SmbSection(
          children: [
            SegmentRow(
              [(false, T('進行中')), (true, T('已完成'))],
              _completed,
              onChanged: (v) => setState(() => _completed = v),
            ),
            if (sheets.isEmpty) Text(_completed ? T('目前沒有已完成請款單') : T('目前沒有請款單'), style: TextStyle(color: theme.muted)),
            for (final sheet in sheets) row(sheet),
          ],
        ),
      ],
    );
  }
}

class ClaimScreen extends StatelessWidget {
  const ClaimScreen(this.claimId, {super.key});
  final String claimId;

  Future<void> _export(BuildContext context, ClaimSheet sheet) async {
    final store = context.store;
    final bytes = await claimReport(store, sheet);
    if (!context.mounted) return;
    final name = sheet.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    final short = sheet.id.length > 8 ? sheet.id.substring(0, 8) : sheet.id;
    await context.push(
      PdfScreen(name: '${name.isEmpty ? 'claim-sheet' : name}_$short.pdf', bytes: bytes),
      dialog: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final sheet = store.claims.where((c) => c.id == claimId).firstOrNull;
    if (sheet == null) return SmbPage(title: T('請款單明細'), children: const []);
    final items = store.book.claimItems(sheet);
    final paid = store.book.claimPaid(sheet);
    final rejected = sheet.status == 'rejected';
    final payments = sheet.payments ?? const <ClaimPayment>[];
    const title3 = TextStyle(fontSize: 20, fontWeight: FontWeight.w700);
    final small = TextStyle(color: context.smb.muted, fontSize: 12);

    Widget itemRow(ClaimItem item) {
      final category = switch (item.source) {
        ClaimItemSource.advance => T('代收'),
        ClaimItemSource.loan => T('導入借出'),
        _ => item.categoryId == null ? T('未分類') : store.categoryName(item.categoryId!),
      };
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            IconBadge(switch (item.source) {
              ClaimItemSource.advance => 'fa-hand-holding-dollar',
              ClaimItemSource.loan => 'fa-handshake',
              _ => item.categoryId == null ? 'fa-tag' : store.categoryIcon(item.categoryId!),
            }),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(claimItemTitle(item)),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      _Badge(category),
                      if (claimTypeLabel(item) != category) _Badge(claimTypeLabel(item)),
                      _Badge(claimSourceLabel(item)),
                    ],
                  ),
                  if (item.dayKey case final day?) Text(day, style: small),
                  if (item.settledMinor > 0) Text(T('已回寫 {0}', [MoneyFormat.text(item.settledMinor)]), style: small),
                  if (item.note.isNotEmpty) Text(item.note, style: small),
                ],
              ),
            ),
            Text(MoneyFormat.text(item.amountMinor)),
          ],
        ),
      );
    }

    return SmbPage(
      title: T('請款單明細'),
      children: [
        SmbSection(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Text(sheet.title, style: title3),
                        _Badge(claimStatusLabel(sheet, store.book)),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    spacing: 2,
                    children: [
                      Text(MoneyFormat.text(store.book.claimTotal(sheet)), style: title3),
                      Text(T('淨額'), style: small),
                    ],
                  ),
                ],
              ),
            ),
            InfoRow(T('已入帳'), MoneyFormat.text(paid)),
            InfoRow(T('剩餘未收'), MoneyFormat.text(store.book.claimRemaining(sheet))),
            InfoRow(T('項目數'), '${items.length}'),
            if (sheet.counterparty case final name?) InfoRow(T('請款對象'), name),
            InfoRow(T('更新時間'), sheet.updatedDay ?? sheet.createdDay),
            if (sheet.note case final note?) Text(note, style: const TextStyle(fontSize: 16)),
          ],
        ),
        SmbSection(
          children: [
            if (sheet.paidDay == null && !rejected) ...[
              ButtonRow(T('入帳'), onPressed: () => context.push(PayClaimForm(sheet), dialog: true)),
              ButtonRow(T('編輯'), onPressed: () => context.push(ClaimForm(sheet: sheet), dialog: true)),
            ],
            if (rejected) ButtonRow(T('改回草稿'), onPressed: () => store.run((b) => b.setClaimStatus(claimId, 'draft'))),
            if (paid > 0)
              ButtonRow(
                T('還原請款'),
                onPressed: () async {
                  if (await confirm(context, T('確定要將請款單「{0}」還原成未完成？', [sheet.title]), action: T('還原請款'))) {
                    store.run((b) => b.setClaimStatus(claimId, 'draft'));
                  }
                },
              ),
            ButtonRow(T('匯出'), onPressed: () => _export(context, sheet)),
            ButtonRow(
              T('刪除'),
              destructive: true,
              onPressed: () async {
                if (!await confirm(context, T('確定要刪除請款單「{0}」？', [sheet.title]), action: T('刪除'))) return;
                if (!context.mounted) return;
                final navigator = Navigator.of(context);
                if (store.run((b) => b.deleteClaim(claimId))) navigator.pop();
              },
            ),
          ],
        ),
        SmbSection(
          title: T('{0} 項', [items.length]),
          children: [
            if (items.isEmpty) Text(T('尚未加入項目'), style: TextStyle(color: context.smb.muted)),
            for (final item in items) itemRow(item),
          ],
        ),
        SmbSection(
          title: T('入帳紀錄'),
          children: [
            if (payments.isEmpty) Text(T('尚未入帳'), style: TextStyle(color: context.smb.muted)),
            for (final p in payments)
              InkWell(
                onTap: () => context.push(ClaimPaymentForm(claimId: claimId, payment: p), dialog: true),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            Text(p.dayKey),
                            if (store.accountName(p.accountId) case final name when name.isNotEmpty) _Badge(name),
                          ],
                        ),
                      ),
                      Text(MoneyFormat.text(p.amountMinor)),
                    ],
                  ),
                ),
              ),
            if (payments.isNotEmpty) Text(T('點一筆紀錄可修改或刪除'), style: TextStyle(color: context.smb.muted, fontSize: 13)),
          ],
        ),
      ],
    );
  }
}

/// Creating is SMB's three steps (基本資料 → 項目 → 確認); editing shows everything on one page.
class ClaimForm extends StatefulWidget {
  const ClaimForm({super.key, this.sheet, this.preselected = const []});
  final ClaimSheet? sheet;
  final List<String> preselected;

  @override
  State<ClaimForm> createState() => _ClaimFormState();
}

class _ClaimFormState extends State<ClaimForm> {
  late final _sheet = widget.sheet;
  late final _title = TextEditingController(text: _sheet?.title ?? '');
  late final _counterparty = TextEditingController(text: _sheet?.counterparty ?? '');
  late final _note = TextEditingController(text: _sheet?.note ?? '');
  late var _step = _sheet == null ? 1 : 0;
  late var _source = widget.preselected.isEmpty ? 0 : 1;
  late final _picked = <String>{...?_sheet?.transactionIds, ...widget.preselected};

  /// 本次請款金額 as typed; blank means the whole claimable amount.
  late final _amounts = <String, TextEditingController>{
    for (final e in (_sheet?.amounts ?? const <String, int>{}).entries)
      e.key: TextEditingController(text: MoneyFormat.editable(e.value)),
  };
  late final _lines = <ClaimLine>[...?_sheet?.lines];

  @override
  void dispose() {
    for (final c in [_title, _counterparty, _note, ..._amounts.values]) {
      c.dispose();
    }
    super.dispose();
  }

  List<Transaction> _choices(LedgerBook book, String ledgerId) {
    final mine = {...?_sheet?.transactionIds};
    // Newest first; receipts fill expenses in this order.
    return [...book.transactions.where((t) => mine.contains(t.id)), ...book.unclaimedExpenses(ledgerId)]
      ..sort((a, b) => b.dayKey.compareTo(a.dayKey));
  }

  /// This claim's amount for one expense, or null when the typed text is not usable.
  int? _amountOf(LedgerBook book, Transaction tx) {
    final full = book.claimableMinor(tx);
    final text = _amounts[tx.id]?.text.trim() ?? '';
    if (text.isEmpty) return full;
    final value = positiveMinor(text);
    return value != null && value <= full ? value : null;
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final ledgerId = _sheet?.ledgerId ?? store.activeLedgerId;
    final choices = _choices(store.book, ledgerId);
    final chosen = choices.where((t) => _picked.contains(t.id)).toList();
    final total =
        chosen.fold<int>(0, (s, t) => s + (_amountOf(store.book, t) ?? 0)) +
        _lines.fold<int>(0, (s, l) => s + l.amountMinor);
    final count = chosen.length + _lines.length;
    final loans = store.book.loans
        .where(
          (l) => l.ledgerId == ledgerId && l.isLend && (l.remainingMinor > 0 || _lines.any((x) => x.loanId == l.id)),
        )
        .toList();

    void editLine(ClaimLine? line) => context.push(
      ClaimLineForm(
        line: line,
        save: (changed) => setState(() {
          final at = _lines.indexWhere((l) => l.id == changed.id);
          at >= 0 ? _lines[at] = changed : _lines.add(changed);
        }),
        remove: (id) => setState(() => _lines.removeWhere((l) => l.id == id)),
      ),
      dialog: true,
    );

    final titleHint = _title.text.trim().isEmpty ? T('請填寫請款標題') : null;
    final itemHint = count == 0
        ? T('請至少加入一項（手動或匯入）')
        : _lines.any((l) => l.loanId == null && l.isAdvance != true && l.categoryId == null)
        ? T('手動項目請選擇分類')
        : chosen.any((t) => _amountOf(store.book, t) == null)
        ? T('請確認各項目金額')
        : null;
    final hint = _step == 1 ? titleHint : (_step == 0 ? titleHint ?? itemHint : itemHint);

    return FormPage(
      title: _sheet == null ? T('新增請款單') : T('編輯請款單'),
      canSave: titleHint == null && itemHint == null,
      onSave: _step == 1 || _step == 2
          ? null
          : () {
              final ids = [
                for (final t in store.book.transactions)
                  if (_picked.contains(t.id)) t.id,
              ];
              final overrides = {for (final t in chosen) t.id: _amountOf(store.book, t)!};
              final sheet = _sheet;
              final ok = store.run((b) {
                if (sheet != null) {
                  b.updateClaim(
                    id: sheet.id,
                    title: _title.text,
                    transactionIds: ids,
                    lines: _lines,
                    counterparty: _counterparty.text,
                    note: _note.text,
                    amounts: overrides,
                    day: '${store.today}',
                  );
                } else {
                  b.createClaim(
                    ledgerId: ledgerId,
                    title: _title.text,
                    transactionIds: ids,
                    lines: _lines,
                    day: '${store.today}',
                    counterparty: _counterparty.text,
                    note: _note.text,
                    amounts: overrides,
                  );
                }
              });
              return ok ? null : store.takeError();
            },
      builder: (context) => [
        if (_step > 0)
          SmbSection(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: LinearProgressIndicator(value: _step / 3, borderRadius: BorderRadius.circular(2)),
              ),
            ],
          ),
        if (_step < 2) ...[
          SmbSection(
            title: T('標題'),
            children: [Field(T('例如：三月請款單'), _title, onChanged: (_) => setState(() {}))],
          ),
          SmbSection(title: T('請款對象'), children: [Field(T('例如：公司'), _counterparty)]),
          SmbSection(title: T('備註'), children: [Field(T('可選填'), _note)]),
        ],
        if (_step == 0 || _step == 2) ...[
          SmbSection(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(T('已選 {0} 項', [count]), style: TextStyle(color: theme.muted)),
                    ),
                    Text(T('請款淨額'), style: TextStyle(color: theme.muted)),
                    const SizedBox(width: 8),
                    Text(MoneyFormat.text(total)),
                  ],
                ),
              ),
              SegmentRow(
                [(0, T('手動')), (1, T('匯入報銷')), (2, T('匯借'))],
                _source,
                onChanged: (v) => setState(() => _source = v),
              ),
            ],
          ),
          if (_source == 0)
            SmbSection(
              title: T('手動項目'),
              children: [
                for (final line in _lines.where((l) => l.loanId == null))
                  EntryRow(
                    icon: line.isAdvance == true
                        ? 'fa-hand-holding-dollar'
                        : (line.categoryId == null ? 'fa-tag' : store.categoryIcon(line.categoryId!)),
                    title: line.title,
                    detail: line.isAdvance == true ? T('代收') : (line.isIncome == true ? T('收入') : T('支出')),
                    amount: MoneyFormat.text(line.amountMinor),
                    onTap: () => editLine(line),
                  ),
                ButtonRow(T('新增項目'), icon: CupertinoIcons.plus, onPressed: () => editLine(null)),
              ],
            ),
          if (_source == 1)
            SmbSection(
              title: T('導入報銷'),
              children: [
                if (choices.isEmpty)
                  Text(T('目前沒有可導入的報銷項目'), style: TextStyle(color: theme.muted))
                else
                  ButtonRow(
                    choices.every((t) => _picked.contains(t.id)) ? T('取消全選') : T('全選'),
                    onPressed: () => setState(() {
                      if (choices.every((t) => _picked.contains(t.id))) {
                        _picked.clear();
                      } else {
                        _picked.addAll(choices.map((t) => t.id));
                      }
                    }),
                  ),
                for (final tx in choices)
                  Column(
                    children: [
                      EntryRow(
                        selected: _picked.contains(tx.id),
                        title: store.titleOf(tx),
                        detail: [tx.dayKey, tx.note].where((s) => s.isNotEmpty).join(' · '),
                        amount: MoneyFormat.text(store.book.claimableMinor(tx)),
                        onTap: () => setState(() {
                          if (!_picked.remove(tx.id)) {
                            _picked.add(tx.id);
                          } else {
                            _amounts[tx.id]?.clear();
                          }
                        }),
                      ),
                      if (_picked.contains(tx.id))
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                          child: Row(
                            children: [
                              Text(T('本次請款金額'), style: TextStyle(color: theme.muted, fontSize: 12)),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  controller: _amounts.putIfAbsent(tx.id, TextEditingController.new),
                                  textAlign: TextAlign.end,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  onChanged: (_) => setState(() {}),
                                  decoration: InputDecoration(
                                    hintText: MoneyFormat.editable(store.book.claimableMinor(tx)),
                                    filled: false,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          if (_source == 2)
            SmbSection(
              title: T('導入借出'),
              children: [
                if (loans.isEmpty) Text(T('目前沒有可導入的未完成借出'), style: TextStyle(color: theme.muted)),
                for (final loan in loans)
                  () {
                    final included = _lines.any((l) => l.loanId == loan.id);
                    return EntryRow(
                      selected: included,
                      title: loan.counterparty,
                      detail: loan.dayKey,
                      amount: MoneyFormat.text(loan.remainingMinor),
                      onTap: () => setState(() {
                        if (included) {
                          _lines.removeWhere((l) => l.loanId == loan.id);
                        } else {
                          _lines.add(
                            ClaimLine(
                              id: newId(),
                              title: loan.counterparty,
                              amountMinor: loan.remainingMinor,
                              loanId: loan.id,
                              isIncome: true,
                              dayKey: loan.dayKey,
                            ),
                          );
                        }
                      }),
                    );
                  }(),
              ],
            ),
        ],
        if (_step == 3) ...[
          SmbSection(
            children: [
              Text(_title.text, style: const TextStyle(fontWeight: FontWeight.w600)),
              if (_counterparty.text.isNotEmpty) Text(_counterparty.text),
              if (_note.text.isNotEmpty) Text(_note.text, style: TextStyle(color: theme.muted)),
              InfoRow(T('請款淨額'), MoneyFormat.text(total)),
            ],
          ),
          SmbSection(
            title: T('{0} 項', [count]),
            children: [
              for (final tx in chosen) InfoRow(store.titleOf(tx), MoneyFormat.text(_amountOf(store.book, tx) ?? 0)),
              for (final line in _lines) InfoRow(line.title, MoneyFormat.text(line.amountMinor)),
            ],
          ),
        ],
        if (hint != null) Text(hint, style: TextStyle(color: theme.muted, fontSize: 13)),
        if (_step > 0) ...[
          if (_step < 3)
            ButtonRow(
              T('下一步'),
              onPressed: (_step == 1 ? titleHint : itemHint) != null ? null : () => setState(() => _step++),
            ),
          if (_step > 1) ButtonRow(T('上一步'), onPressed: () => setState(() => _step--)),
        ],
      ],
    );
  }
}

/// One manual line.
class ClaimLineForm extends StatefulWidget {
  const ClaimLineForm({super.key, this.line, required this.save, required this.remove});
  final ClaimLine? line;
  final ValueChanged<ClaimLine> save;
  final ValueChanged<String> remove;

  @override
  State<ClaimLineForm> createState() => _ClaimLineFormState();
}

class _ClaimLineFormState extends State<ClaimLineForm> {
  late final _line = widget.line;
  late var _type = _line?.isAdvance == true ? 'advance' : (_line?.isIncome == true ? 'income' : 'expense');
  late var _category = _line?.categoryId ?? '';
  late final _title = TextEditingController(text: _line?.title ?? '');
  late final _amount = TextEditingController(text: _line == null ? '' : MoneyFormat.editable(_line.amountMinor));

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    super.dispose();
  }

  String? _done() {
    final fallback = _type == 'advance' ? T('代收項目') : (_type == 'income' ? T('收入項目') : T('支出項目'));
    final name = _title.text.trim();
    widget.save(
      ClaimLine(
        id: _line?.id ?? newId(),
        title: name.isEmpty ? fallback : name,
        amountMinor: positiveMinor(_amount.text)!,
        loanId: _line?.loanId,
        isAdvance: _type == 'advance' ? true : null,
        isIncome: _type == 'income' ? true : null,
        categoryId: _type == 'advance' ? null : _category,
        dayKey: _line?.dayKey ?? '${context.store.today}',
      ),
    );
    return null;
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: T('編輯項目'),
    saveLabel: T('完成'),
    canSave: positiveMinor(_amount.text) != null && (_type == 'advance' || _category.isNotEmpty),
    onSave: _done,
    builder: (context) => [
      SegmentRow(
        [('expense', T('支出')), ('income', T('收入')), ('advance', T('代收'))],
        _type,
        onChanged: (v) => setState(() {
          _type = v;
          _category = '';
        }),
      ),
      if (_type == 'advance')
        Text(T('代收項目會在完成請款後建立代收紀錄'), style: TextStyle(color: context.smb.muted, fontSize: 13))
      else
        PickerRow(
          T('分類'),
          _category,
          categoryGroups(context.store.categories(_type == 'income' ? CategoryKind.income : CategoryKind.expense)),
          onChanged: (v) => setState(() => _category = v),
        ),
      Field(T('項目描述'), _title),
      Field(T('金額'), _amount, number: true, onChanged: (_) => setState(() {})),
      if (_line case final line?)
        ButtonRow(
          T('刪除'),
          destructive: true,
          onPressed: () {
            widget.remove(line.id);
            Navigator.pop(context);
          },
        ),
    ],
  );
}

class PayClaimForm extends StatefulWidget {
  const PayClaimForm(this.sheet, {super.key});
  final ClaimSheet sheet;

  @override
  State<PayClaimForm> createState() => _PayClaimFormState();
}

class _PayClaimFormState extends State<PayClaimForm> {
  final _amount = TextEditingController(), _note = TextEditingController();
  var _account = '';
  CivilDate? _day;
  final _advances = <String>{};

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final sheet = widget.sheet;
    final remaining = store.book.claimRemaining(sheet);
    final value = _amount.text.trim().isEmpty ? remaining : positiveMinor(_amount.text);
    final offsettable = store.book.claimOffsettable(sheet, value ?? 0);
    final usable = store.book.advances.where((a) => a.ledgerId == sheet.ledgerId && a.availableMinor > 0).toList();
    final capacity = usable.where((a) => _advances.contains(a.id)).fold<int>(0, (s, a) => s + a.availableMinor);
    final offset = capacity < offsettable ? capacity : offsettable;
    final cash = (value ?? 0) > offset ? (value ?? 0) - offset : 0;
    final day = _day ?? store.today;
    return FormPage(
      title: T('入帳'),
      saveInBody: true,
      saveLabel: value == remaining ? T('確認完成') : T('確認入帳'),
      onSave: () {
        if (value == null) return T('金額格式錯誤');
        if (cash != 0 && _account.isEmpty) return T('請選擇帳戶');
        final ok = store.run(
          (b) => b.payClaim(
            id: sheet.id,
            accountId: _account,
            day: '$day',
            amountMinor: value,
            advanceIds: _advances.toList(),
            note: _note.text,
          ),
        );
        return ok ? null : store.takeError();
      },
      builder: (context) => [
        SmbSection(
          children: [
            InfoRow(T('請款單'), sheet.title),
            if (sheet.counterparty case final name?) InfoRow(T('請款對象'), name),
            InfoRow(T('淨額'), MoneyFormat.text(store.book.claimTotal(sheet))),
            InfoRow(T('已入帳'), MoneyFormat.text(store.book.claimPaid(sheet))),
            InfoRow(T('剩餘未收'), MoneyFormat.text(remaining)),
          ],
        ),
        SmbSection(
          title: T('本次入帳金額'),
          children: [Field(MoneyFormat.editable(remaining), _amount, number: true, onChanged: (_) => setState(() {}))],
        ),
        if (usable.isNotEmpty)
          SmbSection(
            title: T('用代收款沖銷'),
            children: [
              ..._advanceRows(usable, _advances, () => setState(() {})),
              if (_advances.isNotEmpty && offsettable <= 0)
                Text(T('這張請款單沒有可供代收抵扣的匯入報銷項目。'), style: TextStyle(color: context.smb.muted, fontSize: 13)),
              if (cash == 0 && value != null)
                Text(T('本次將全額以代收抵扣，不再建立新的入帳交易。'), style: TextStyle(color: context.smb.muted, fontSize: 13)),
            ],
          ),
        SmbSection(
          children: [
            PickerRow(
              T('入帳帳戶'),
              _account,
              accountGroups(store.activeAccounts),
              onChanged: (v) => setState(() => _account = v),
            ),
            DayRow(T('日期'), day, onChanged: (v) => setState(() => _day = v)),
            Field(T('例如：三月請款入帳'), _note),
          ],
        ),
      ],
    );
  }
}

/// Corrects or removes one receipt.
class ClaimPaymentForm extends StatefulWidget {
  const ClaimPaymentForm({super.key, required this.claimId, required this.payment});
  final String claimId;
  final ClaimPayment payment;

  @override
  State<ClaimPaymentForm> createState() => _ClaimPaymentFormState();
}

class _ClaimPaymentFormState extends State<ClaimPaymentForm> {
  String? _failure;
  late var _account = widget.payment.accountId;
  late var _day = CivilDate.tryParse(widget.payment.dayKey);
  late final _amount = TextEditingController(text: MoneyFormat.editable(widget.payment.amountMinor));
  TextEditingController? _note;

  @override
  void dispose() {
    _amount.dispose();
    _note?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final id = widget.payment.id;
    final note = _note ??= TextEditingController(text: store.book.claimPaymentNote(widget.claimId, id));
    final day = _day ?? store.today;
    return FormPage(
      title: T('修改入帳'),
      error: _failure,
      onSave: () {
        final value = positiveMinor(_amount.text);
        if (value == null) return T('金額格式錯誤');
        final ok = store.run((b) => b.updateClaimPayment(widget.claimId, id, _account, '$day', value, note: note.text));
        return ok ? null : store.takeError();
      },
      builder: (context) => [
        SmbSection(title: T('入帳金額'), children: [Field(T('金額'), _amount, number: true)]),
        SmbSection(
          children: [
            PickerRow(
              T('入帳帳戶'),
              _account,
              accountGroups(store.activeAccounts),
              onChanged: (v) => setState(() => _account = v),
            ),
            DayRow(T('日期'), day, onChanged: (v) => setState(() => _day = v)),
            Field(T('入帳備註'), note),
          ],
        ),
        ButtonRow(
          T('刪除這筆入帳'),
          destructive: true,
          onPressed: () async {
            if (!await confirm(context, T('刪除這筆入帳？現金、代收沖銷與借款還款會一併回沖。'), action: T('刪除'))) return;
            if (!context.mounted) return;
            final navigator = Navigator.of(context);
            if (store.run((b) => b.deleteClaimPayment(widget.claimId, id))) {
              navigator.pop();
            } else {
              setState(() => _failure = store.takeError());
            }
          },
        ),
      ],
    );
  }
}
