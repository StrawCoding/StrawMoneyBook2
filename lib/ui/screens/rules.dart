/// 匯率、附加項目、自動分類規則.
library;

import 'package:material_ui/material_ui.dart';

import '../../app/rate_sync.dart';
import '../../core/ledger_book.dart';
import '../scope.dart';
import '../widgets/kit.dart';
import 'entry.dart' show AddonRow;

class RatesScreen extends StatefulWidget {
  const RatesScreen({super.key});

  @override
  State<RatesScreen> createState() => _RatesScreenState();
}

class _RatesScreenState extends State<RatesScreen> {
  final _drafts = {for (final c in currencyCodes.skip(1)) c: TextEditingController()};
  String? _message;
  var _busy = false;

  @override
  void dispose() {
    for (final c in _drafts.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _sync() async {
    setState(() => _busy = true);
    final error = await syncRates(context.store, context.services.settings, force: true);
    if (!mounted) return;
    setState(() {
      _message = error ?? T('匯率已更新');
      _busy = false;
    });
  }

  void _save() {
    final store = context.store;
    final values = <String, double>{};
    for (final e in _drafts.entries) {
      final text = e.value.text.trim();
      if (text.isEmpty) continue;
      final value = double.tryParse(text);
      if (value == null || !value.isFinite || value <= 0) {
        setState(() => _message = T('{0} 匯率格式錯誤', [e.key]));
        return;
      }
      values[e.key] = value;
    }
    if (values.isEmpty) return;
    final ok = store.run((b) {
      for (final e in values.entries) {
        b.setRate(e.key, e.value);
      }
    });
    setState(() {
      _message = ok ? T('已儲存') : store.takeError();
      if (ok) {
        for (final c in _drafts.values) {
          c.clear();
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final settings = context.services.settings;
    final theme = context.smb;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final auto = settings.flag('rates.auto', true);
        final last = settings.number('rates.last');
        final at = DateTime.fromMillisecondsSinceEpoch((last * 1000).round());
        return SmbPage(
          title: T('匯率'),
          large: true,
          children: [
            SmbSection(
              footer: last > 0
                  ? T('上次同步：{0}。來源 open.er-api.com。', [
                      '${DayKeys.date(CivilDate.fromDateTime(at))} ${DayKeys.time(at)}',
                    ])
                  : T('有外幣帳戶時，開啟 App 會自動同步。來源 open.er-api.com。'),
              children: [
                SwitchRow(T('自動同步匯率'), auto, onChanged: (v) => settings.set('rates.auto', v)),
                if (auto)
                  PickerRow(T('同步間隔'), '${settings.integer('rates.interval', 1)}', [
                    PickGroup(T('同步間隔'), [
                      for (final h in [1, 6, 12, 24]) PickOption('$h', T('{0} 小時', [h])),
                    ]),
                  ], onChanged: (v) => settings.set('rates.interval', int.parse(v))),
              ],
            ),
            WideButton(_busy ? T('同步中…') : T('立即同步匯率'), onPressed: _busy ? null : _sync),
            SmbCard(
              child: Column(
                children: [
                  for (final entry in _drafts.entries)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          SizedBox(width: 90, child: Text('1 ${entry.key} =')),
                          Expanded(
                            child: TextField(
                              controller: entry.value,
                              textAlign: TextAlign.end,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: InputDecoration(
                                isDense: true,
                                hintText: store.book.rates[entry.key]?.toStringAsFixed(4) ?? T('未設定'),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Text('TWD'),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            WideButton(T('儲存匯率'), secondary: true, onPressed: _save),
            if (_message != null) Text(_message!),
            Text(
              T('手動輸入的值在下次自動同步時會被覆蓋。已記的交易沿用記帳當時的匯率，資產總額用目前匯率換算。'),
              style: TextStyle(color: theme.muted, fontSize: 12.5),
            ),
          ],
        );
      },
    );
  }
}

class AddonsScreen extends StatefulWidget {
  const AddonsScreen({super.key});

  @override
  State<AddonsScreen> createState() => _AddonsScreenState();
}

class _AddonsScreenState extends State<AddonsScreen> {
  final _name = TextEditingController();
  var _minus = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return SmbPage(
      title: T('附加項目'),
      large: true,
      children: [
        Field(T('名稱'), _name, onChanged: (_) => setState(() {})),
        Segments([(false, T('加 +')), (true, T('減 −'))], _minus, onChanged: (v) => setState(() => _minus = v)),
        WideButton(
          T('新增附加項目'),
          onPressed: _name.text.trim().isEmpty
              ? null
              : () async {
                  if (store.run((b) => b.saveAddon(store.activeLedgerId, _name.text, isMinus: _minus))) {
                    setState(_name.clear);
                  } else {
                    await alert(context, T('錯誤'), store.takeError());
                  }
                },
        ),
        if (store.addons.isNotEmpty)
          SmbSection(
            title: T('附加項目'),
            children: [
              for (final addon in store.addons)
                Row(
                  children: [
                    Expanded(
                      child: EntryRow(title: addon.name, detail: addon.isMinus == true ? T('減') : T('加')),
                    ),
                    IconButton(
                      tooltip: T('刪除'),
                      onPressed: () async {
                        if (await confirm(context, T('刪除「{0}」？', [addon.name]), action: T('刪除'))) {
                          store.run((b) => b.deleteAddon(addon.id));
                        }
                      },
                      icon: Icon(Icons.delete_outline, color: context.smb.danger),
                    ),
                  ],
                ),
            ],
          ),
      ],
    );
  }
}

class RulesScreen extends StatelessWidget {
  const RulesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    void add() => context.push(const RuleForm(), dialog: true);
    String summary(AutoRule rule) => [
      if (rule.categoryId.isNotEmpty) store.categoryName(rule.categoryId),
      if (rule.accountId != null)
        store.accountName(rule.accountId) +
            (rule.peerAccountId == null ? '' : ' → ${store.accountName(rule.peerAccountId)}'),
      if (rule.amountMinor != null) MoneyFormat.text(rule.amountMinor!),
      ?rule.note,
      if (rule.reimbursable == true) T('報銷'),
      for (final a in rule.addons ?? const <RuleAddon>[]) a.name,
    ].join(' · ');

    return SmbPage(
      title: T('自動分類規則'),
      large: true,
      actions: [IconButton(tooltip: T('新增規則'), onPressed: add, icon: const Icon(Icons.add))],
      children: [
        Text(T('備註或 AI 記帳的文字符合關鍵字時，自動帶入規則設定的欄位。'), style: TextStyle(color: context.smb.muted, fontSize: 12.5)),
        if (store.rules.isEmpty)
          EmptyState(T('還沒有規則'), icon: 'fa-wand-magic-sparkles', action: T('新增規則'), onAction: add)
        else
          SmbSection(
            children: [
              for (final rule in store.rules)
                EntryRow(
                  title: rule.keyword,
                  detail: summary(rule),
                  chevron: true,
                  onTap: () => context.push(RuleForm(rule: rule), dialog: true),
                ),
            ],
          ),
      ],
    );
  }
}

class RuleForm extends StatefulWidget {
  const RuleForm({super.key, this.rule});
  final AutoRule? rule;

  @override
  State<RuleForm> createState() => _RuleFormState();
}

class _RuleFormState extends State<RuleForm> {
  final _keyword = TextEditingController(), _amount = TextEditingController(), _note = TextEditingController();
  var _type = TransactionKind.expense;
  var _account = '', _peer = '', _category = '', _reimbursable = false;
  final _rows = <AddonRow>[];
  var _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final rule = widget.rule;
    if (rule == null) return;
    _keyword.text = rule.keyword;
    final income = context.store.categories(CategoryKind.income).any((c) => c.id == rule.categoryId);
    _type = rule.type ?? (income ? TransactionKind.income : TransactionKind.expense);
    _account = rule.accountId ?? '';
    _peer = rule.peerAccountId ?? '';
    _category = rule.categoryId;
    if (rule.amountMinor case final m?) _amount.text = MoneyFormat.editable(m);
    _note.text = rule.note ?? '';
    _reimbursable = rule.reimbursable ?? false;
    _rows.addAll([
      for (final a in rule.addons ?? const <RuleAddon>[])
        AddonRow(a.name, a.isMinus, MoneyFormat.editable(a.amountMinor)),
    ]);
  }

  @override
  void dispose() {
    for (final c in [_keyword, _amount, _note, for (final r in _rows) r.amount]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _save() {
    final store = context.store;
    final transfer = _type == TransactionKind.transfer;
    if (_keyword.text.trim().isEmpty) return T('請輸入關鍵字');
    final amount = _amount.text.trim().isEmpty ? null : positiveMinor(_amount.text);
    if (_amount.text.trim().isNotEmpty && amount == null) return T('請輸入大於 0 的金額');
    final addons = <RuleAddon>[];
    for (final row in transfer ? const <AddonRow>[] : _rows) {
      final minor = positiveMinor(row.amount.text);
      if (minor == null) return T('請填寫附加項目金額');
      addons.add(RuleAddon(name: row.name, amountMinor: minor, isMinus: row.isMinus));
    }
    final ok = store.run(
      (b) => b.saveRule(
        AutoRule(
          id: widget.rule?.id ?? newId(),
          ledgerId: store.activeLedgerId,
          keyword: _keyword.text,
          categoryId: _category,
          accountId: _account.isEmpty ? null : _account,
          type: _type,
          peerAccountId: transfer && _peer.isNotEmpty ? _peer : null,
          amountMinor: amount,
          note: _note.text.isEmpty ? null : _note.text,
          reimbursable: _type == TransactionKind.expense && _reimbursable,
          addons: addons.isEmpty ? null : addons,
        ),
      ),
    );
    return ok ? null : store.takeError();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final transfer = _type == TransactionKind.transfer;
    return FormPage(
      title: widget.rule == null ? T('新增規則') : T('編輯規則'),
      onSave: _save,
      builder: (context) => [
        Field(T('關鍵字'), _keyword),
        Text(T('多個關鍵字可用「或」（任一個）或「和」（全部）連接。'), style: TextStyle(color: context.smb.muted, fontSize: 12.5)),
        Segments(
          [(TransactionKind.expense, T('支出')), (TransactionKind.income, T('收入')), (TransactionKind.transfer, T('轉帳'))],
          _type,
          onChanged: (v) => setState(() {
            if (v != _type) _category = '';
            _type = v;
          }),
        ),
        SmbSection(
          children: [
            PickerRow(
              transfer ? T('轉出帳戶') : T('帳戶'),
              _account,
              accountGroups(store.activeAccounts),
              emptyLabel: T('不指定'),
              onChanged: (v) => setState(() => _account = v),
            ),
            if (transfer)
              PickerRow(
                T('轉入帳戶'),
                _peer,
                accountGroups(store.activeAccounts),
                emptyLabel: T('不指定'),
                onChanged: (v) => setState(() => _peer = v),
              )
            else
              PickerRow(
                T('分類'),
                _category,
                categoryGroups(
                  store.categories(_type == TransactionKind.income ? CategoryKind.income : CategoryKind.expense),
                ),
                emptyLabel: T('不指定'),
                onChanged: (v) => setState(() => _category = v),
              ),
            if (_type == TransactionKind.expense)
              SwitchRow(T('報銷'), _reimbursable, onChanged: (v) => setState(() => _reimbursable = v)),
          ],
        ),
        Field(T('金額（選填）'), _amount, number: true),
        Field(T('備註（選填）'), _note),
        if (!transfer) ...[
          for (final row in _rows)
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(child: Field('${row.name} ${row.isMinus ? '−' : '+'}', row.amount, number: true)),
                IconButton(
                  tooltip: T('移除'),
                  onPressed: () => setState(() => _rows.remove(row)),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          if (store.addons.isEmpty)
            Text(T('先到「附加項目」建立項目'), style: TextStyle(color: context.smb.muted))
          else
            WideButton(
              T('加入附加項目'),
              secondary: true,
              onPressed: () async {
                final id = await pickOption(context, T('加入附加項目'), [
                  PickGroup(T('附加項目'), [for (final a in store.addons) PickOption(a.id, a.name)]),
                ]);
                final addon = store.addons.where((a) => a.id == id).firstOrNull;
                if (addon == null) return;
                setState(
                  () => _rows.add(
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
        if (widget.rule != null)
          WideButton(
            T('刪除規則'),
            destructive: true,
            onPressed: () async {
              if (!await confirm(context, T('刪除「{0}」？', [widget.rule!.keyword]), action: T('刪除'))) return;
              if (!context.mounted) return;
              final navigator = Navigator.of(context);
              if (store.run((b) => b.deleteRule(widget.rule!.id))) navigator.pop();
            },
          ),
      ],
    );
  }
}
