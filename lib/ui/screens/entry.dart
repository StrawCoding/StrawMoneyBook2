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
  const EntryScreen({super.key, this.editing});
  final Transaction? editing;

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
        // As EntryView.press.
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

  Future<void> _delete() async {
    final store = context.store;
    if (!await confirm(context, T('刪除這筆交易？'), action: T('刪除')) || !mounted) return;
    if (store.deleteTransaction(editing!.id)) {
      Navigator.of(context).pop();
    } else {
      _fail(store.takeError());
    }
  }

  Future<void> _pickDate(BuildContext chip) async {
    void set(CivilDate day) {
      if (mounted) setState(() => _date = DateTime(day.year, day.month, day.day, _date.hour, _date.minute));
    }

    final day = await pickDay(chip, CivilDate.fromDateTime(_date), onChanged: set);
    if (day != null) set(day);
  }

  Future<void> _pickTime(BuildContext chip) async {
    void set(TimeOfDay time) {
      if (mounted) setState(() => _date = DateTime(_date.year, _date.month, _date.day, time.hour, time.minute));
    }

    final time = await pickTime(chip, TimeOfDay.fromDateTime(_date), onChanged: set);
    if (time != null) set(time);
  }

  /// 附加資訊: note, add-on items and what the entry counts towards.
  void _extras() => context.push(
    StatefulBuilder(
      builder: (sheet, update) {
        void change(VoidCallback f) {
          setState(f);
          update(() {});
        }

        final store = context.store;
        return SmbPage(
          title: T('附加資訊'),
          closes: false,
          actions: [TextButton(onPressed: () => Navigator.pop(sheet), child: Text(T('完成')))],
          children: [
            SmbSection(
              title: T('備註'),
              children: [
                Field(
                  T('備註'),
                  _note,
                  onChanged: (v) {
                    _noteChanged(v);
                    // A matching rule may have filled in the rows of this sheet.
                    update(() {});
                  },
                ),
              ],
            ),
            if (_kind != TransactionKind.transfer)
              SmbSection(
                title: T('附加項目'),
                children: [
                  for (final row in _addons)
                    SwipeDelete(
                      key: ObjectKey(row),
                      onDelete: () => change(() => _addons.remove(row)),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 0, 4),
                        child: Row(
                          children: [
                            Semantics(
                              label: row.isMinus ? T('減') : T('加'),
                              excludeSemantics: true,
                              button: true,
                              onTap: () => change(() => row.isMinus = !row.isMinus),
                              child: FilledButton(
                                onPressed: () => change(() => row.isMinus = !row.isMinus),
                                style: FilledButton.styleFrom(
                                  backgroundColor: sheet.smb.primary.withValues(alpha: 0.16),
                                  foregroundColor: sheet.smb.primary,
                                  minimumSize: const Size(44, 34),
                                  padding: EdgeInsets.zero,
                                ),
                                child: Text(row.isMinus ? '−' : '+'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(sheet).width * 0.4),
                              child: Text(row.name),
                            ),
                            Expanded(
                              child: TextField(
                                controller: row.amount,
                                textAlign: TextAlign.end,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: InputDecoration(
                                  hintText: T('金額'),
                                  filled: false,
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  SmbMenu(
                    label: T('新增附加項目'),
                    atStart: true,
                    enabled: store.addons.isNotEmpty,
                    groups: [
                      MenuGroup([
                        for (final addon in store.addons)
                          MenuChoice(
                            addon.name,
                            () => change(
                              () => _addons.add(
                                AddonRow(
                                  addon.name,
                                  addon.isMinus ?? false,
                                  addon.amountMinor > 0 ? MoneyFormat.editable(addon.amountMinor) : '',
                                ),
                              ),
                            ),
                          ),
                      ]),
                    ],
                    child: IgnorePointer(child: ButtonRow(T('新增附加項目'), onPressed: () {})),
                  ),
                ],
              ),
            SmbSection(
              children: [
                if (_kind == TransactionKind.expense)
                  SwitchRow(
                    T('報銷'),
                    _reimbursable,
                    onChanged: (on) => change(() {
                      _reimbursable = on;
                      final category = store.book.category(_category);
                      final profile = category == null ? null : CategoryProfile.of(category);
                      _inBudget = !on && (profile?.defaultInBudget ?? true);
                      _inAnalysis = !on && (profile?.defaultInAnalysis ?? true);
                    }),
                  ),
                SwitchRow(T('紀錄預算'), _inBudget, onChanged: (v) => change(() => _inBudget = v)),
                SwitchRow(T('紀錄收支'), _inAnalysis, onChanged: (v) => change(() => _inAnalysis = v)),
              ],
            ),
          ],
        );
      },
    ),
    dialog: true,
  );

  /// A capsule filling its share of a row.
  Widget _capsule(
    String text, {
    required VoidCallback onTap,
    required double height,
    required Color fill,
    required Color color,
    FontWeight weight = FontWeight.w600,
    bool? selected,
  }) => Expanded(
    child: Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Ink(
          height: height,
          decoration: ShapeDecoration(color: fill, shape: const StadiumBorder()),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                text,
                style: TextStyle(color: color, fontWeight: weight),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _keyButton(String key) {
    final theme = context.smb;
    return Expanded(
      child: Semantics(
        button: true,
        label: key == '⌫' ? T('倒退') : null,
        excludeSemantics: key == '⌫',
        onTap: key == '⌫' ? () => _press(key) : null,
        child: InkWell(
          key: ValueKey('key-$key'),
          borderRadius: BorderRadius.circular(12),
          onTap: () => _press(key),
          child: Ink(
            height: 42,
            decoration: BoxDecoration(color: theme.button, borderRadius: BorderRadius.circular(12)),
            child: Center(
              child: Text(
                key,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: '÷×-+='.contains(key) ? theme.primary : theme.text,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final tx = editing;
    final isRefund = tx != null && tx.id.startsWith('refund-');
    final locked = tx != null && !isRefund && store.book.isManaged(tx.id);
    final transfer = _kind == TransactionKind.transfer;
    final value = _value;
    final accounts = accountGroups(store.activeAccounts);
    final refundable = tx != null && tx.kind.isFlow && store.book.refundOfEntry(tx.id) == null;

    Widget text(String title, {required VoidCallback onTap, bool destructive = false}) => TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(foregroundColor: destructive ? theme.danger : theme.primary),
      child: Text(title),
    );

    final typeButtons = Row(
      children: [
        if (tx == null) ...[
          _capsule(
            T('AI 記帳'),
            height: 38,
            fill: theme.button,
            color: theme.primary,
            onTap: () async {
              // AI bookkeeping finished: close this sheet too and land on the home page.
              final done = await context.push<bool>(const TextEntryScreen(), dialog: true);
              if (done == true && context.mounted) Navigator.pop(context);
            },
          ),
          const SizedBox(width: 8),
        ],
        for (final (i, (kind, name)) in [
          (TransactionKind.expense, T('支出')),
          (TransactionKind.income, T('收入')),
          (TransactionKind.transfer, T('轉帳')),
        ].indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          _capsule(
            name,
            height: 38,
            fill: _kind == kind ? theme.primary : theme.button,
            color: _kind == kind ? theme.onPrimary : theme.text,
            selected: _kind == kind,
            onTap: () {
              if (_kind == kind) return;
              setState(() {
                _kind = kind;
                _category = '';
              });
            },
          ),
        ],
      ],
    );

    final amountCard = SmbCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(T('金額（元）'), style: TextStyle(color: theme.muted, fontSize: 12)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              _expression.isEmpty ? '0' : _expression,
              key: const ValueKey('amount-display'),
              style: amountStyle(theme.text, 34, FontWeight.w700),
            ),
          ),
          if (value != null && _expression.contains(RegExp('[÷×+-]'))) ...[
            const SizedBox(height: 2),
            Text(
              '= ${MoneyFormat.text(value.isFinite && value.abs() < 1e15 ? jsRound(value * 100).toInt() : 0)}',
              textAlign: TextAlign.end,
              style: TextStyle(color: theme.muted, fontSize: 15),
            ),
          ],
        ],
      ),
    );

    final detailsCard = SmbCard(
      child: Column(
        children: [
          Row(
            children: [
              // Narrow phones and large text shrink the date instead of overflowing.
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    children: [
                      DateChip(DateChip.day(context, CivilDate.fromDateTime(_date)), onTap: _pickDate),
                      const SizedBox(width: 6),
                      DateChip(TimeOfDay.fromDateTime(_date).format(context), onTap: _pickTime),
                    ],
                  ),
                ),
              ),
              text(T('附加資訊'), onTap: _extras),
            ],
          ),
          const SizedBox(height: 10),
          PickerRow(
            transfer ? T('轉出帳戶') : T('帳戶'),
            _account,
            accounts,
            inset: false,
            onChanged: (v) => setState(() => _account = v),
          ),
          const SizedBox(height: 10),
          if (transfer)
            PickerRow(T('轉入帳戶'), _peer, accounts, inset: false, onChanged: (v) => setState(() => _peer = v))
          else
            PickerRow(
              T('分類'),
              _category,
              categoryGroups(_categories),
              inset: false,
              onChanged: (v) => setState(() {
                _category = v;
                _applyDefaults();
              }),
            ),
        ],
      ),
    );

    return Scaffold(
      appBar: SmbNavBar(
        title: tx == null ? T('快速新增') : T('編輯交易'),
        leading: Glass(
          child: TextButton(onPressed: () => Navigator.pop(context), child: Text(T('取消'))),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: contentWidth),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          typeButtons,
                          const SizedBox(height: 10),
                          amountCard,
                          const SizedBox(height: 10),
                          detailsCard,
                          if (_error != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Text(_error!, style: TextStyle(color: theme.danger, fontSize: 13)),
                            ),
                          if (isRefund)
                            text(T('刪除退款'), destructive: true, onTap: _delete)
                          else if (locked)
                            Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Text(
                                T('這筆由借貸、請款單或證券管理，請到該功能內修改'),
                                textAlign: TextAlign.center,
                                style: TextStyle(color: theme.muted, fontSize: 13),
                              ),
                            )
                          else if (tx != null) ...[
                            if (refundable) text(T('退款'), onTap: () => context.push(RefundScreen(tx), dialog: true)),
                            text(T('刪除'), destructive: true, onTap: _delete),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (!locked) ...[
                    const SizedBox(height: 10),
                    for (final (i, row) in [
                      ..._keys,
                      const ['⌫', '='],
                    ].indexed) ...[
                      if (i > 0) const SizedBox(height: 6),
                      Row(
                        children: [
                          for (final (i, key) in row.indexed) ...[if (i > 0) const SizedBox(width: 6), _keyButton(key)],
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        if (tx == null) ...[
                          _capsule(
                            T('再記'),
                            height: 46,
                            weight: FontWeight.w700,
                            fill: theme.button,
                            color: theme.text,
                            onTap: () => _save(close: false),
                          ),
                          const SizedBox(width: 8),
                        ],
                        _capsule(
                          tx == null ? T('建立交易') : T('儲存'),
                          height: 46,
                          weight: FontWeight.w700,
                          fill: theme.primary,
                          color: theme.onPrimary,
                          onTap: () => _save(close: true),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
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
        PickerRow(
          T('退款帳戶'),
          _account,
          accountGroups(store.activeAccounts),
          onChanged: (v) => setState(() => _account = v),
        ),
        DayRow(T('日期'), day, onChanged: (v) => setState(() => _day = v)),
      ],
    );
  }
}
