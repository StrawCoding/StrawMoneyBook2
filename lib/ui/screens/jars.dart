/// 存錢筒: progress toward a target, deposits, withdrawals and automatic saving.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/ledger_book.dart';
import '../scope.dart';
import '../widgets/kit.dart';
import '../widgets/schedule.dart';
import 'accounts.dart';

class JarsScreen extends StatelessWidget {
  const JarsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    void add() => context.push(const JarForm(), dialog: true);
    return SmbPage(
      title: T('存錢筒'),
      actions: [IconButton(tooltip: T('新增存錢筒'), onPressed: add, icon: const Icon(Icons.add))],
      children: [
        if (store.jars.isEmpty) EmptyState(T('還沒有存錢筒'), icon: 'fa-piggy-bank', action: T('新增存錢筒'), onAction: add),
        for (final jar in store.jars)
          () {
            final balance = store.balanceOf(jar.id);
            final target = jar.targetMinor;
            final ratio = target != null && target > 0 ? (balance < 0 ? 0 : balance) / target : null;
            final rule = jar.autoRule;
            return SmbCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Fa('fa-piggy-bank', size: 20, color: theme.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(store.accountName(jar.id), style: const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      Text(accountMoney(context, balance, jar.id), style: amountStyle(theme.text, 17, FontWeight.w700)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (ratio != null) ...[
                    Meter(ratio > 1 ? 1 : ratio.toDouble(), label: store.accountName(jar.id)),
                    Text(
                      T('目標 {0} · {1}%', [accountMoney(context, target!, jar.id), (ratio * 100).floor()]),
                      style: TextStyle(color: theme.muted, fontSize: 12.5),
                    ),
                  ] else
                    Text(T('不限目標'), style: TextStyle(color: theme.muted, fontSize: 12.5)),
                  if (rule != null)
                    Text(
                      rule.paused ? T('自動存錢已暫停') : T('下次自動存 {0}', [rule.next(store.today) ?? '-']),
                      style: TextStyle(color: theme.muted, fontSize: 12.5),
                    ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: WideButton(
                          T('存入'),
                          onPressed: () => context.push(MoveMoneyForm(jar.id, deposit: true), dialog: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: WideButton(
                          T('提領'),
                          secondary: true,
                          onPressed: () => context.push(MoveMoneyForm(jar.id, deposit: false), dialog: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: WideButton(
                          T('編輯'),
                          secondary: true,
                          onPressed: () => context.push(JarForm(jar: jar), dialog: true),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }(),
      ],
    );
  }
}

/// A transfer with the jar on one side.
class MoveMoneyForm extends StatefulWidget {
  const MoveMoneyForm(this.jarId, {super.key, required this.deposit});
  final String jarId;
  final bool deposit;

  @override
  State<MoveMoneyForm> createState() => _MoveMoneyFormState();
}

class _MoveMoneyFormState extends State<MoveMoneyForm> {
  final _amount = TextEditingController();
  var _other = '';
  CivilDate? _day;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final day = _day ?? store.today;
    final title = widget.deposit ? T('存入') : T('提領');
    return FormPage(
      title: title,
      saveLabel: T('確認'),
      onSave: () {
        final minor = positiveMinor(_amount.text);
        if (minor == null) return T('請輸入大於 0 的金額');
        if (_other.isEmpty) return T('請選擇帳戶');
        final ok = store.saveTransaction(
          kind: TransactionKind.transfer,
          accountId: widget.deposit ? _other : widget.jarId,
          peerAccountId: widget.deposit ? widget.jarId : _other,
          amountMajor: minor / 100,
          dayKey: '$day',
          extras: TransactionExtras(time: DayKeys.time(DateTime.now()), note: title),
        );
        return ok ? null : store.takeError();
      },
      builder: (context) => [
        SmbSection(
          children: [
            PickerRow(
              widget.deposit ? T('轉出帳戶') : T('轉入帳戶'),
              _other,
              accountGroups(store.activeAccounts.where((a) => a.id != widget.jarId)),
              onChanged: (v) => setState(() => _other = v),
            ),
            DayRow(T('日期'), day, onChanged: (v) => setState(() => _day = v)),
          ],
        ),
        Field(T('金額'), _amount, number: true),
      ],
    );
  }
}

class JarForm extends StatefulWidget {
  const JarForm({super.key, this.jar});
  final SavingsJar? jar;

  @override
  State<JarForm> createState() => _JarFormState();
}

class _JarFormState extends State<JarForm> {
  late final _jar = widget.jar;
  final _name = TextEditingController(), _target = TextEditingController(), _autoAmount = TextEditingController();
  var _auto = false, _inAssets = false, _source = '';
  ScheduleDraft? _draft;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_draft != null) return;
    final store = context.store;
    final jar = _jar;
    _draft = ScheduleDraft(store.today, jar?.autoRule);
    if (jar == null) return;
    _name.text = store.accountName(jar.id);
    _inAssets = store.book.account(jar.id)?.countsInAssets ?? false;
    if (jar.targetMinor case final target?) _target.text = MoneyFormat.editable(target);
    if (jar.autoRule != null) {
      _auto = true;
      _source = jar.autoSourceAccountId ?? '';
      if (jar.autoAmountMinor case final amount?) _autoAmount.text = MoneyFormat.editable(amount);
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _target, _autoAmount]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _save() {
    final store = context.store;
    int? target;
    if (_target.text.trim().isNotEmpty) {
      target = positiveMinor(_target.text);
      if (target == null) return T('目標金額格式錯誤');
    }
    final result = SavingsJar(id: _jar?.id ?? newId(), ledgerId: store.activeLedgerId, targetMinor: target);
    if (_auto) {
      final value = positiveMinor(_autoAmount.text);
      if (value == null) return T('請輸入每次金額');
      result
        ..autoSourceAccountId = _source
        ..autoAmountMinor = value
        ..autoRule = _draft!.rule(previous: _jar?.autoRule, today: store.today);
    }
    final ok = store.run((b) => b.saveJar(result, _name.text, includeInAssets: _inAssets));
    return ok ? null : store.takeError();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final jar = _jar;
    return FormPage(
      title: jar == null ? T('新增存錢筒') : T('編輯存錢筒'),
      onSave: _save,
      builder: (context) => [
        Field(T('名稱'), _name),
        Field(T('目標金額（選填）'), _target, number: true),
        SmbSection(
          children: [
            SwitchRow(T('自動存錢'), _auto, onChanged: (v) => setState(() => _auto = v)),
            SwitchRow(T('列入總資產'), _inAssets, onChanged: (v) => setState(() => _inAssets = v)),
          ],
        ),
        if (_auto) ...[
          SmbSection(
            children: [
              PickerRow(
                T('轉出帳戶'),
                _source,
                accountGroups(store.activeAccounts.where((a) => a.id != jar?.id)),
                onChanged: (v) => setState(() => _source = v),
              ),
            ],
          ),
          Field(T('每次金額'), _autoAmount, number: true),
          ScheduleSection(_draft!, onChanged: () => setState(() {})),
        ],
        if (jar != null)
          WideButton(
            T('刪除存錢筒'),
            destructive: true,
            onPressed: () async {
              if (!await confirm(context, T('刪除存錢筒'), action: T('刪除')) || !context.mounted) return;
              if (store.run((b) => b.deleteJar(jar.id))) {
                Navigator.pop(context);
              } else {
                await alert(context, T('錯誤'), store.takeError());
              }
            },
          ),
      ],
    );
  }
}
