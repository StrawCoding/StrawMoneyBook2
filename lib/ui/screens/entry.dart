/// Adding and editing one transaction.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/ledger_book.dart';
import '../scope.dart';
import '../widgets/kit.dart';
import 'text_entry.dart';

class AddonRow {
  AddonRow(this.name, this.isMinus, String amount) : amount = TextEditingController(text: amount);
  final String name;
  bool isMinus;
  final TextEditingController amount;
}

const _operators = '÷×-+';
const _keys = [
  ['7', '8', '9', '÷'],
  ['4', '5', '6', '×'],
  ['1', '2', '3', '-'],
  ['C', '0', '.', '+'],
];

String _plain(double value) =>
    value == value.roundToDouble() && value.abs() < 1e15 ? value.toStringAsFixed(0) : '$value';

class EntryScreen extends StatefulWidget {
  const EntryScreen({super.key, this.editing, this.day});
  final Transaction? editing;

  /// Preselected day for a new entry.
  final CivilDate? day;

  @override
  State<EntryScreen> createState() => _EntryScreenState();
}

class _EntryScreenState extends State<EntryScreen> {
  var _kind = TransactionKind.expense;
  var _expression = '';
  var _account = '', _peer = '', _category = '';
  var _date = DateTime.now();
  final _note = TextEditingController();
  var _inBudget = true, _inAnalysis = true, _reimbursable = false;
  final _addons = <AddonRow>[];
  String? _error;
  var _loaded = false;

  Transaction? get editing => widget.editing;

  double? get _value => AmountExpression.evaluate(AmountExpression.normalizeSource(_expression));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final tx = editing;
    if (tx == null) {
      _account = context.store.activeAccounts.firstOrNull?.id ?? '';
      final day = widget.day;
      if (day != null) _date = DateTime(day.year, day.month, day.day, _date.hour, _date.minute);
      return;
    }
    _kind = tx.kind;
    _expression = _plain(tx.amountMinor.abs() / 100);
    _account = tx.accountId;
    _peer = tx.peerAccountId ?? '';
    _category = tx.categoryId;
    final day = CivilDate.tryParse(tx.dayKey);
    final time = (tx.time ?? '').split(':').map(int.tryParse).toList();
    if (day != null) {
      _date = DateTime(
        day.year,
        day.month,
        day.day,
        time.length > 1 ? time[0] ?? 12 : 12,
        time.length > 1 ? time[1] ?? 0 : 0,
      );
    }
    _note.text = tx.note;
    _inBudget = tx.includeInBudget ?? true;
    _inAnalysis = tx.includeInAnalysis ?? true;
    _reimbursable = tx.isReimbursable ?? false;
  }

  @override
  void dispose() {
    _note.dispose();
    for (final row in _addons) {
      row.amount.dispose();
    }
    super.dispose();
  }

  List<LedgerCategory> get _categories =>
      context.store.categories(_kind == TransactionKind.income ? CategoryKind.income : CategoryKind.expense);

  /// New entries take the category's defaults; edits keep what was saved.
  void _applyDefaults() {
    if (editing != null) return;
    final store = context.store;
    final category = store.book.category(_category);
    if (category == null) return;
    final profile = CategoryProfile.of(category);
    final rule = store.book.matchingRule(_note.text, store.activeLedgerId);
    final on = profile.defaultReimbursable || (rule?.categoryId == _category && rule?.reimbursable == true);
    _reimbursable = on;
    // A reimbursable expense is money to get back, so it starts outside budget and statistics.
    _inBudget = profile.defaultInBudget && !on;
    _inAnalysis = profile.defaultInAnalysis && !on;
  }

  /// Fills the fields a rule sets, without overwriting anything already entered.
  void _noteChanged(String note) {
    if (editing != null || _category.isNotEmpty) return;
    final store = context.store;
    final rule = store.book.matchingRule(note, store.activeLedgerId);
    if (rule == null || (rule.type != null && rule.type != _kind)) return;
    final active = {for (final a in store.activeAccounts) a.id};
    setState(() {
      if (active.contains(rule.accountId)) _account = rule.accountId!;
      if (_kind == TransactionKind.transfer && active.contains(rule.peerAccountId)) _peer = rule.peerAccountId!;
      final amount = rule.amountMinor;
      if (_expression.isEmpty && amount != null) _expression = _plain(amount / 100);
      if (_kind != TransactionKind.transfer) {
        if (_addons.isEmpty) {
          for (final a in rule.addons ?? const <RuleAddon>[]) {
            _addons.add(AddonRow(a.name, a.isMinus, MoneyFormat.editable(a.amountMinor)));
          }
        }
        if (_categories.any((c) => c.id == rule.categoryId)) {
          _category = rule.categoryId;
          _applyDefaults();
        }
      }
    });
  }

  void _press(String key) {
    setState(() {
      _error = null;
      if (key == 'C') {
        _expression = '';
      } else if (key == '⌫') {
        if (_expression.isNotEmpty) _expression = _expression.substring(0, _expression.length - 1);
      } else if (key == '=') {
        final value = _value;
        if (value != null) _expression = _plain(value);
      } else {
        final endsWithOperator = _expression.isEmpty || _operators.contains(_expression[_expression.length - 1]);
        if (_operators.contains(key)) {
          if (_expression.isEmpty) return;
          if (endsWithOperator) _expression = _expression.substring(0, _expression.length - 1);
        }
        if (key == '.') {
          final current = _expression.split(RegExp('[÷×+-]')).last;
          if (!endsWithOperator && current.contains('.')) return;
          if (endsWithOperator) _expression += '0';
        }
        if (_expression.length < 40) _expression += key;
      }
    });
  }

  void _fail(String message) => setState(() => _error = message);

  void _save({required bool close}) {
    final store = context.store;
    final amount = _value;
    if (amount == null || amount <= 0) return _fail(T('請輸入大於 0 的金額'));
    if (_account.isEmpty) return _fail(T('請選擇帳戶'));
    final transfer = _kind == TransactionKind.transfer;
    if (transfer && _peer.isEmpty) return _fail(T('請選擇轉入帳戶'));
    if (!transfer && _category.isEmpty) return _fail(T('請選擇分類'));
    var total = amount;
    final parts = <String>[];
    if (!transfer) {
      for (final row in _addons) {
        final minor = positiveMinor(row.amount.text);
        if (minor == null) return _fail(T('請填寫附加項目金額'));
        total += (row.isMinus ? -1 : 1) * minor / 100;
        parts.add('${row.name}${row.isMinus ? '-' : '+'}${MoneyFormat.editable(minor)}');
      }
    }
    if (total <= 0) return _fail(T('加上附加項目後金額需大於 0'));
    var note = _note.text;
    if (parts.isNotEmpty) {
      final line = AddonNote.prefix + parts.join('、');
      note = note.isEmpty ? line : '$note\n$line';
    }
    final ok = store.saveTransaction(
      id: editing?.id,
      kind: _kind,
      accountId: _account,
      peerAccountId: transfer ? _peer : null,
      categoryId: transfer ? '' : _category,
      amountMajor: total,
      dayKey: '${CivilDate.fromDateTime(_date)}',
      extras: TransactionExtras(
        time: DayKeys.time(_date),
        note: note,
        includeInBudget: _inBudget,
        includeInAnalysis: _inAnalysis,
        isReimbursable: _reimbursable && _kind == TransactionKind.expense,
      ),
    );
    if (!ok) return _fail(store.takeError());
    if (close) {
      Navigator.of(context).pop();
      return;
    }
    toast(context, T('已記下'));
    setState(() {
      _expression = '';
      _addons.clear();
      _note.clear();
      _inBudget = true;
      _inAnalysis = true;
      _reimbursable = false;
      _error = null;
      // The category stays, so its defaults apply to the next entry too.
      _applyDefaults();
    });
  }

  Future<void> _delete(String title) async {
    final store = context.store;
    if (!await confirm(context, title, action: T('刪除')) || !mounted) return;
    if (store.deleteTransaction(editing!.id)) {
      Navigator.of(context).pop();
    } else {
      _fail(store.takeError());
    }
  }

  Future<void> _pickDate() async {
    final day = await pickDay(context, CivilDate.fromDateTime(_date));
    if (day == null) return;
    setState(() => _date = DateTime(day.year, day.month, day.day, _date.hour, _date.minute));
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_date));
    if (time == null) return;
    setState(() => _date = DateTime(_date.year, _date.month, _date.day, time.hour, time.minute));
  }

  Future<void> _extras() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, update) {
          void change(VoidCallback f) {
            update(f);
            setState(() {});
          }

          final store = context.store;
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
            child: SizedBox(
              height: MediaQuery.sizeOf(sheet).height * 0.75,
              child: SmbList(
                children: [
                  Text(T('附加資訊'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  Field(
                    T('備註'),
                    _note,
                    lines: 4,
                    onChanged: (v) {
                      _noteChanged(v);
                      // A matching rule may have filled in the rows of this sheet.
                      update(() {});
                    },
                  ),
                  if (_kind != TransactionKind.transfer)
                    SmbSection(
                      title: T('附加項目'),
                      children: [
                        for (final row in _addons)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
                            child: Row(
                              children: [
                                IconButton.filledTonal(
                                  tooltip: row.isMinus ? T('減') : T('加'),
                                  onPressed: () => change(() => row.isMinus = !row.isMinus),
                                  icon: Icon(row.isMinus ? Icons.remove : Icons.add),
                                ),
                                const SizedBox(width: 8),
                                Expanded(child: Text(row.name)),
                                SizedBox(
                                  width: 120,
                                  child: TextField(
                                    controller: row.amount,
                                    textAlign: TextAlign.end,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    decoration: InputDecoration(hintText: T('金額')),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                                IconButton(
                                  tooltip: T('移除'),
                                  onPressed: () => change(() => _addons.remove(row)),
                                  icon: const Icon(Icons.close),
                                ),
                              ],
                            ),
                          ),
                        EntryRow(
                          title: T('新增附加項目'),
                          chevron: true,
                          onTap: () async {
                            if (store.addons.isEmpty) {
                              return alert(sheet, T('先到「附加項目」建立項目'));
                            }
                            final id = await pickOption(sheet, T('新增附加項目'), [
                              PickGroup(T('附加項目'), [for (final a in store.addons) PickOption(a.id, a.name)]),
                            ]);
                            final addon = store.addons.where((a) => a.id == id).firstOrNull;
                            if (addon == null) return;
                            change(
                              () => _addons.add(
                                AddonRow(
                                  addon.name,
                                  addon.isMinus ?? false,
                                  addon.amountMinor > 0 ? MoneyFormat.editable(addon.amountMinor) : '',
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  SmbSection(
                    children: [
                      if (_kind == TransactionKind.expense)
                        SwitchRow(
                          T('報銷'),
                          _reimbursable,
                          onChanged: (on) {
                            change(() {
                              _reimbursable = on;
                              final category = store.book.category(_category);
                              final profile = category == null ? null : CategoryProfile.of(category);
                              _inBudget = !on && (profile?.defaultInBudget ?? true);
                              _inAnalysis = !on && (profile?.defaultInAnalysis ?? true);
                            });
                          },
                        ),
                      SwitchRow(T('紀錄預算'), _inBudget, onChanged: (v) => change(() => _inBudget = v)),
                      SwitchRow(T('紀錄收支'), _inAnalysis, onChanged: (v) => change(() => _inAnalysis = v)),
                    ],
                  ),
                  WideButton(T('完成'), onPressed: () => Navigator.pop(sheet)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _chip(String text, VoidCallback onTap) => FilledButton(
    onPressed: onTap,
    style: FilledButton.styleFrom(
      backgroundColor: context.smb.button,
      foregroundColor: context.smb.text,
      minimumSize: const Size(0, 36),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      textStyle: const TextStyle(fontSize: 17),
    ),
    child: Text(text),
  );

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final tx = editing;
    final isRefund = tx != null && tx.id.startsWith('refund-');
    final locked = tx != null && !isRefund && store.book.isManaged(tx.id);
    final transfer = _kind == TransactionKind.transfer;
    final value = _value;
    final accounts = accountGroups([
      ...store.activeAccounts,
      // An old entry may belong to an archived account.
      ...store.archivedAccounts.where((a) => a.id == tx?.accountId || a.id == tx?.peerAccountId),
    ]);
    final extrasCount = (_note.text.isEmpty ? 0 : 1) + _addons.length + (_reimbursable ? 1 : 0);

    return Scaffold(
      appBar: SmbNavBar(
        title: tx == null ? T('快速新增') : T('編輯交易'),
        leading: Glass(
          child: TextButton(onPressed: () => Navigator.pop(context), child: Text(T('取消'))),
        ),
        actions: [
          if (tx != null && !locked && !isRefund && tx.kind.isFlow && store.book.refundOfEntry(tx.id) == null)
            TextButton(onPressed: () => context.push(RefundScreen(tx), dialog: true), child: Text(T('退款'))),
          if (tx != null && !locked)
            IconButton(
              tooltip: isRefund ? T('刪除退款') : T('刪除'),
              onPressed: () => _delete(isRefund ? T('刪除退款') : T('刪除這筆交易？')),
              icon: Fa('fa-trash-can', size: 18, color: theme.danger),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: contentWidth),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    children: [
                      if (locked)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(T('這筆由借貸、請款單或證券管理，請到該功能內修改'), style: TextStyle(color: theme.danger)),
                        ),
                      // AI 記帳 sits in the same row as the kinds.
                      Row(
                        children: [
                          if (tx == null) ...[
                            Expanded(
                              child: FilledButton(
                                onPressed: () async {
                                  final done = await context.push<bool>(const TextEntryScreen(), dialog: true);
                                  if (done == true && context.mounted) Navigator.pop(context);
                                },
                                style: FilledButton.styleFrom(
                                  backgroundColor: theme.button,
                                  foregroundColor: theme.primary,
                                  minimumSize: const Size.fromHeight(40),
                                  padding: EdgeInsets.zero,
                                ),
                                child: FittedBox(child: Text(T('AI 記帳'))),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            flex: 3,
                            child: Segments(
                              pills: true,
                              [
                                (TransactionKind.expense, T('支出')),
                                (TransactionKind.income, T('收入')),
                                (TransactionKind.transfer, T('轉帳')),
                              ],
                              _kind,
                              onChanged: (v) {
                                if (locked || v == _kind) return;
                                setState(() {
                                  _kind = v;
                                  _category = '';
                                });
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SmbCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(T('金額（元）'), style: TextStyle(color: theme.muted, fontSize: 12.5)),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Text(
                                _expression.isEmpty ? '0' : _expression,
                                style: amountStyle(theme.text, 34, FontWeight.w700),
                              ),
                            ),
                            if (value != null && _expression.contains(RegExp('[÷×+-]')))
                              Text(
                                '= ${_plain(value)}',
                                textAlign: TextAlign.end,
                                style: TextStyle(color: theme.muted),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      SmbCard(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          children: [
                            // Date and time as the system's compact picker shows them.
                            Padding(
                              padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
                              child: Row(
                                children: [
                                  // Narrow phones and large text shrink the chips instead of overflowing.
                                  Expanded(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerLeft,
                                      child: Row(
                                        children: [
                                          _chip('${_date.year}年${_date.month}月${_date.day}日', _pickDate),
                                          const SizedBox(width: 6),
                                          _chip(DayKeys.time(_date), _pickTime),
                                        ],
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: _extras,
                                    child: Text(extrasCount == 0 ? T('附加資訊') : '${T('附加資訊')} $extrasCount'),
                                  ),
                                ],
                              ),
                            ),
                            PickerRow(
                              transfer ? T('轉出帳戶') : T('帳戶'),
                              _account,
                              accounts,
                              onChanged: (v) => setState(() => _account = v),
                            ),
                            if (transfer)
                              PickerRow(T('轉入帳戶'), _peer, accounts, onChanged: (v) => setState(() => _peer = v))
                            else
                              PickerRow(
                                T('分類'),
                                _category,
                                categoryGroups(_categories),
                                onChanged: (v) {
                                  setState(() {
                                    _category = v;
                                    _applyDefaults();
                                  });
                                },
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Column(
                    children: [
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: theme.danger),
                          ),
                        ),
                      if (!locked) ...[
                        for (final row in [
                          ..._keys,
                          const ['⌫', '='],
                        ])
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: [
                                for (var i = 0; i < row.length; i++) ...[
                                  if (i > 0) const SizedBox(width: 6),
                                  Expanded(
                                    child: Semantics(
                                      label: row[i] == '⌫' ? T('倒退') : null,
                                      child: FilledButton(
                                        key: ValueKey('key-${row[i]}'),
                                        onPressed: () => _press(row[i]),
                                        style: FilledButton.styleFrom(
                                          minimumSize: const Size.fromHeight(44),
                                          padding: EdgeInsets.zero,
                                          backgroundColor: theme.button,
                                          foregroundColor: '÷×-+='.contains(row[i]) ? theme.primary : theme.text,
                                          textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                        ),
                                        child: Text(row[i]),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        Row(
                          children: [
                            if (tx == null) ...[
                              Expanded(
                                child: WideButton(T('再記'), secondary: true, onPressed: () => _save(close: false)),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                              flex: 2,
                              child: WideButton(tx == null ? T('建立交易') : T('儲存'), onPressed: () => _save(close: true)),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Money returned for an entry: part or all of it, once.
class RefundScreen extends StatefulWidget {
  const RefundScreen(this.source, {super.key});
  final Transaction source;

  @override
  State<RefundScreen> createState() => _RefundScreenState();
}

class _RefundScreenState extends State<RefundScreen> {
  final _amount = TextEditingController();
  late var _account = widget.source.accountId;
  CivilDate? _day;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final full = widget.source.amountMinor.abs();
    final day = _day ?? store.today;
    return FormPage(
      title: T('退款'),
      onSave: () {
        final value = _amount.text.trim().isEmpty ? full : positiveMinor(_amount.text);
        if (value == null) return T('金額格式錯誤');
        final ok = store.run(
          (b) => b.addRefund(widget.source.id, amountMinor: value, accountId: _account, dayKey: '$day'),
        );
        if (!ok) return store.takeError();
        // The entry behind this form shows stale actions.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.of(context).pop();
        });
        return null;
      },
      builder: (context) => [
        Field(T('退款金額（空白＝{0}）', [MoneyFormat.text(full)]), _amount, number: true),
        SmbSection(
          children: [
            PickerRow(
              T('退款帳戶'),
              _account,
              accountGroups(store.activeAccounts),
              onChanged: (v) => setState(() => _account = v),
            ),
            DayRow(T('日期'), day, onChanged: (v) => setState(() => _day = v)),
          ],
        ),
      ],
    );
  }
}
