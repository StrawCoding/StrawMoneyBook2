/// The agreement, saved logins, the automation switches and the forms that confirm an import.
library;

import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../app/sync/bank.dart';
import '../../app/sync/transit.dart';
import '../../core/ledger_book.dart';
import '../scope.dart';
import '../widgets/kit.dart';
import 'pending.dart';

class ConsentView extends StatefulWidget {
  const ConsentView({super.key, required this.done});
  final VoidCallback done;

  @override
  State<ConsentView> createState() => _ConsentViewState();
}

class _ConsentViewState extends State<ConsentView> {
  var _adult = false, _agreed = false, _busy = false;
  String? _message;

  Future<void> _sign() async {
    final consent = context.services.sync.consent;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await consent.sign();
      if (mounted) widget.done();
    } catch (e) {
      if (mounted) _message = L(e is CoreError ? e.message : '$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final services = context.services;
    return SmbList(
      form: true,
      children: [
        SmbSection(
          title: T('使用前請閱讀'),
          children: [Text(services.sync.consent.terms, style: const TextStyle(fontSize: 13))],
        ),
        SmbSection(
          children: [
            SwitchRow(T('我已滿 18 歲，或已取得法定代理人同意'), _adult, onChanged: (v) => setState(() => _adult = v)),
            SwitchRow(T('我已閱讀並同意上述條款'), _agreed, onChanged: (v) => setState(() => _agreed = v)),
          ],
        ),
        SmbSection(
          children: [
            if (!services.native.available) Text(T('這個功能只在 iPhone 上提供')),
            ButtonRow(
              T('以 Face ID／密碼簽署'),
              onPressed: _adult && _agreed && !_busy && services.native.available ? _sign : null,
            ),
            if (_message != null) Text(_message!, style: TextStyle(color: context.smb.danger)),
          ],
        ),
      ],
    );
  }
}

/// Enter or remove the saved login of one website.
class LoginForm extends StatefulWidget {
  const LoginForm({super.key, required this.site, required this.fields, this.optional = const {}});
  final String site;

  /// Label and whether it is secret.
  final List<(String, bool)> fields;

  /// Positions that may be left empty.
  final Set<int> optional;

  @override
  State<LoginForm> createState() => _LoginFormState();
}

class _LoginFormState extends State<LoginForm> {
  late final _values = [for (final _ in widget.fields) TextEditingController()];

  @override
  void dispose() {
    for (final c in _values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vault = context.services.sync.vault;
    final missing = [
      for (var i = 0; i < _values.length; i++)
        if (_values[i].text.isEmpty && !widget.optional.contains(i)) i,
    ];
    return FormPage(
      title: T('自動登入'),
      canSave: missing.isEmpty,
      onSave: () async => await vault.save(widget.site, [for (final c in _values) c.text]) ? null : T('儲存失敗'),
      builder: (context) => [
        SmbSection(
          footer: T('只存在這支手機的鑰匙圈，不進備份與同步。'),
          children: [
            for (var i = 0; i < widget.fields.length; i++)
              Field(
                widget.fields[i].$1,
                _values[i],
                raw: true,
                obscure: widget.fields[i].$2,
                onChanged: (_) => setState(() {}),
              ),
          ],
        ),
        if (vault.has(widget.site))
          ButtonRow(
            T('刪除已儲存的帳密'),
            destructive: true,
            onPressed: () async {
              final navigator = Navigator.of(context);
              await vault.delete(widget.site);
              navigator.pop();
            },
          ),
      ],
    );
  }
}

List<(String, bool)> get huaNanFields => [(T('身分證字號'), true), (T('使用者代號'), false), (T('網路密碼'), true)];
List<(String, bool)> get invoiceFields => [(T('手機號碼'), false), (T('驗證碼（載具密碼）'), true)];

/// The picture code as the page shows it, with a box to type it.
class CodeEntry extends StatefulWidget {
  const CodeEntry({super.key, required this.picture, required this.submit, required this.label, this.form = false});
  final String picture, label;
  final ValueChanged<String> submit;

  /// As a section of a list instead of a centred column.
  final bool form;

  @override
  State<CodeEntry> createState() => _CodeEntryState();
}

class _CodeEntryState extends State<CodeEntry> {
  final _code = TextEditingController();

  @override
  void didUpdateWidget(CodeEntry old) {
    super.didUpdateWidget(old);
    // A reloaded picture makes what was typed useless.
    if (old.picture != widget.picture) _code.clear();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final picture = Image.memory(
      base64.decode(widget.picture),
      height: 60,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      semanticLabel: T('驗證碼'),
    );
    final send = _code.text.isEmpty
        ? null
        : () {
            widget.submit(_code.text);
            setState(_code.clear);
          };
    if (widget.form) {
      return SmbSection(
        title: T('請輸入驗證碼'),
        children: [
          Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: picture),
          Field(T('驗證碼'), _code, raw: true, onChanged: (_) => setState(() {})),
          ButtonRow(widget.label, onPressed: send),
        ],
      );
    }
    return Column(
      spacing: 16,
      children: [
        Text(T('請輸入驗證碼'), style: const TextStyle(fontWeight: FontWeight.w600)),
        picture,
        SizedBox(
          width: 180,
          child: TextField(
            controller: _code,
            textAlign: TextAlign.center,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(hintText: T('驗證碼')),
          ),
        ),
        PrimaryButton(widget.label, onPressed: send),
      ],
    );
  }
}

/// Which book account each bank account goes into.
class BankMappingForm extends StatefulWidget {
  const BankMappingForm(this.portal, {super.key});
  final BankPortal portal;

  @override
  State<BankMappingForm> createState() => _BankMappingFormState();
}

class _BankMappingFormState extends State<BankMappingForm> {
  late final _picked = Map<String, String>.of(widget.portal.mapping);

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return FormPage(
      title: T('帳戶對應'),
      onSave: () {
        widget.portal.map(_picked);
        return null;
      },
      builder: (context) => [
        for (final account in widget.portal.bankAccounts)
          SmbSection(
            title: account.name,
            children: [
              PickerRow(
                T('匯入到'),
                _picked[account.id] ?? '',
                accountGroups(store.activeAccounts),
                emptyLabel: T('不同步'),
                onChanged: (v) => setState(() => _picked[account.id] = v),
              ),
            ],
          ),
        Text(T('不選擇的帳戶不會同步。')),
      ],
    );
  }
}

class BankImportForm extends StatefulWidget {
  const BankImportForm(this.preview, {super.key});
  final ImportPreview preview;

  @override
  State<BankImportForm> createState() => _BankImportFormState();
}

class _BankImportFormState extends State<BankImportForm> {
  late var _account = widget.preview.accountId;
  var _topUpFrom = '';
  final _edited = <String, ImportChoice>{};
  final _skipped = <String>{};
  var _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    if (widget.preview.card case final card?) _topUpFrom = context.services.sync.state.string(card.topUpKey) ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final sync = context.services.sync;
    final preview = widget.preview;
    final rows = bookableRows(preview.rows, accountId: _account, topUpFrom: _topUpFrom);
    final suggested = _account.isEmpty
        ? <String, ImportChoice>{}
        : store.book.bankChoices(preview.rows, store.activeLedgerId, _account, learn: sync.automation.learn);
    final fresh = _account.isEmpty
        ? {for (final r in rows) r.id}
        : {for (final r in store.book.newBankRows(rows, _account)) r.id};
    return FormPage(
      title: T('確認匯入明細'),
      onSave: () {
        if (_account.isEmpty) return T('請選擇帳戶');
        final ok = store.run(
          (b) => b.importBankRows(
            rows,
            store.activeLedgerId,
            _account,
            learn: sync.automation.learn,
            choices: {...suggested, ..._edited},
            skip: _skipped,
          ),
        );
        if (!ok) return store.takeError();
        if (preview.bankAccount case final bank?) BankPortal.markSynced(sync, bank);
        if (preview.remember case final key?) sync.state.set(key, _account);
        if (preview.card case final card?) {
          sync.state.set(card.accountKey, _account);
          sync.state.set(card.topUpKey, _topUpFrom);
        }
        return null;
      },
      builder: (context) => [
        PickerRow(
          T('帳戶'),
          _account,
          accountGroups(store.activeAccounts),
          onChanged: (v) => setState(() => _account = v),
        ),
        if (preview.rows.any((r) => r.isTopUp))
          SmbSection(
            children: [
              PickerRow(
                T('加值扣款帳戶'),
                _topUpFrom,
                accountGroups(store.activeAccounts),
                emptyLabel: T('不匯入加值'),
                onChanged: (v) => setState(() => _topUpFrom = v),
              ),
            ],
          ),
        SmbSection(
          children: [
            Text(T('將新增 {0} 筆', [fresh.difference(_skipped).length])),
          ],
        ),
        for (final row in rows)
          Opacity(
            opacity: fresh.contains(row.id) ? 1 : 0.4,
            child: SmbSection(
              children: [
                EntryRow(
                  leading: SelectMark(!_skipped.contains(row.id), done: !fresh.contains(row.id)),
                  title: row.summary,
                  detail: fresh.contains(row.id) ? row.dayKey : T('{0} · 已有紀錄', [row.dayKey]),
                  amount: MoneyFormat.text(row.amountMinor, signed: true),
                  amountColor: row.amountMinor < 0 ? context.smb.danger : context.smb.ok,
                  onTap: fresh.contains(row.id)
                      ? () => setState(() => _skipped.contains(row.id) ? _skipped.remove(row.id) : _skipped.add(row.id))
                      : null,
                ),
                if (fresh.contains(row.id) && !_skipped.contains(row.id) && !row.isTopUp)
                  ...choiceRows(
                    categories: store.categories(row.amountMinor >= 0 ? CategoryKind.income : CategoryKind.expense),
                    income: row.amountMinor >= 0,
                    choice: _edited[row.id] ?? suggested[row.id] ?? const ImportChoice('', false),
                    onChanged: (v) => setState(() => _edited[row.id] = v),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class InvoiceImportForm extends StatefulWidget {
  const InvoiceImportForm(this.invoices, {super.key});
  final List<EInvoice> invoices;

  @override
  State<InvoiceImportForm> createState() => _InvoiceImportFormState();
}

class _InvoiceImportFormState extends State<InvoiceImportForm> {
  final _picked = <String>{};
  final _edited = <String, ImportChoice>{};
  var _account = '', _category = '';
  var _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final book = context.store.book;
    final state = context.services.sync.state;
    // What a bank or card seems to have booked starts unpicked.
    final doubtful = book.doubtfulInvoices(widget.invoices);
    _picked.addAll([
      for (final i in widget.invoices)
        if (!book.hasInvoice(i.number) && !doubtful.contains(i.number)) i.number,
    ]);
    _account = state.string('einvoice.account') ?? '';
    _category = state.string('einvoice.category') ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final sync = context.services.sync;
    final suggested = store.book.invoiceChoices(
      widget.invoices,
      store.activeLedgerId,
      _account,
      _category,
      learn: sync.automation.learn,
    );
    return FormPage(
      title: T('確認匯入發票'),
      onSave: () {
        if (_picked.isEmpty) return T('請選擇發票');
        if (_account.isEmpty) return T('請選擇帳戶');
        final chosen = [
          for (final i in widget.invoices)
            if (_picked.contains(i.number)) i,
        ];
        final ok = store.run(
          (b) => b.importInvoices(
            chosen,
            store.activeLedgerId,
            _account,
            _category,
            learn: sync.automation.learn,
            choices: {...suggested, ..._edited},
          ),
        );
        if (!ok) return store.takeError();
        sync.state.set('einvoice.account', _account);
        sync.state.set('einvoice.category', _category);
        return null;
      },
      builder: (context) => [
        PickerRow(
          T('帳戶'),
          _account,
          accountGroups(store.activeAccounts),
          onChanged: (v) => setState(() => _account = v),
        ),
        PickerRow(
          T('判斷不出時的分類'),
          _category,
          categoryGroups(store.categories(CategoryKind.expense)),
          emptyLabel: T('未分類'),
          onChanged: (v) => setState(() => _category = v),
        ),
        for (final invoice in widget.invoices)
          Builder(
            builder: (context) {
              final number = invoice.number, done = store.book.hasInvoice(number), on = _picked.contains(number);
              return SmbSection(
                children: [
                  EntryRow(
                    leading: SelectMark(on, done: done),
                    title: invoice.merchant.isEmpty ? number : invoice.merchant,
                    detail: done ? T('{0} · 已匯入', [invoice.dayKey]) : invoice.dayKey,
                    amount: '${invoice.amount}',
                    onTap: done ? null : () => setState(() => on ? _picked.remove(number) : _picked.add(number)),
                  ),
                  if (!done && on)
                    ...choiceRows(
                      categories: store.categories(CategoryKind.expense),
                      income: false,
                      choice: _edited[number] ?? suggested[number] ?? ImportChoice(_category, false),
                      onChanged: (v) => setState(() => _edited[number] = v),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }
}

/// The values of the statement page's own 期別 options, 0 to 3.
const cardRangeNames = ['未入帳', '本期', '上一期', '前二期'];

/// Which periods of the debit card statement a sync asks for.
class CardRangeScreen extends StatefulWidget {
  const CardRangeScreen({super.key, this.sheet = false});

  /// Left by 完成 when it came up as a sheet.
  final bool sheet;

  @override
  State<CardRangeScreen> createState() => _CardRangeScreenState();
}

class _CardRangeScreenState extends State<CardRangeScreen> {
  @override
  Widget build(BuildContext context) {
    final state = context.services.sync.state;
    final picked = state.cardRanges;
    return SmbPage(
      title: T('刷卡查詢期別'),
      closes: !widget.sheet,
      actions: [if (widget.sheet) TextButton(onPressed: () => Navigator.pop(context), child: Text(T('完成')))],
      children: [
        SmbSection(
          footer: T('查詢簽帳金融卡帳單，不含信用卡。至少選一個。'),
          children: [
            for (final (range, name) in cardRangeNames.indexed)
              EntryRow(
                title: T(name),
                leading: SelectMark(picked.contains(range)),
                onTap: () {
                  if (!picked.contains(range)) {
                    setState(() => state.cardRanges = [...picked, range]);
                  } else if (picked.length > 1) {
                    setState(() => state.cardRanges = [...picked]..remove(range));
                  }
                },
              ),
          ],
        ),
      ],
    );
  }
}

/// 自動登入與同步設定, with the rules that pick a category for imported lines.
class AutomationScreen extends StatefulWidget {
  const AutomationScreen({super.key});

  @override
  State<AutomationScreen> createState() => _AutomationScreenState();
}

class _AutomationScreenState extends State<AutomationScreen> {
  static String dayName(int day) =>
      [T('週一'), T('週二'), T('週三'), T('週四'), T('週五'), T('週六'), T('週日')][(day - 1).clamp(0, 6)];

  Future<void> _open(Widget page) async {
    await context.push(page, dialog: true);
    if (mounted) setState(() {});
  }

  String _summary(ImportRule rule) {
    final parts = [
      if (rule.keyword.isNotEmpty) rule.keyword,
      if (rule.minMinor != null || rule.maxMinor != null)
        '${rule.minMinor == null ? '0' : MoneyFormat.text(rule.minMinor!)}–${rule.maxMinor == null ? '∞' : MoneyFormat.text(rule.maxMinor!)}',
      if (rule.fromTime != null || rule.toTime != null) '${rule.fromTime ?? '00:00'}–${rule.toTime ?? '23:59'}',
      if (rule.weekdays?.isNotEmpty ?? false) rule.weekdays!.map(dayName).join(' '),
    ];
    return parts.isEmpty ? T('所有明細') : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final services = context.services;
    final settings = services.settings;
    final vault = services.sync.vault;
    final rules = [
      for (final r in store.book.importRules)
        if (r.ledgerId == store.activeLedgerId) r,
    ];
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final auto = services.sync.automation;
        Widget login(String title, String site, List<(String, bool)> fields) => LinkRow(
          chevron: false,
          value: vault.has(site) ? T('已儲存') : T('未設定'),
          onTap: () => _open(LoginForm(site: site, fields: fields)),
          child: Text(title),
        );
        return SmbPage(
          title: T('自動登入與同步設定'),
          children: [
            // Only members can use them; others see nothing unless something is already saved, to remove it.
            if (services.membership.isMember || vault.has('hncb') || vault.has('einvoice'))
              SmbSection(
                title: T('帳號密碼'),
                children: [login(T('華南銀行'), 'hncb', huaNanFields), login(T('電子發票'), 'einvoice', invoiceFields)],
              ),
            if (services.membership.isMember)
              SmbSection(
                title: T('華南銀行'),
                children: [LinkRow(onTap: () => context.push(const CardRangeScreen()), child: Text(T('刷卡查詢期別')))],
              ),
            SmbSection(
              footer: T('儲存的帳密會自動填入；圖形驗證碼由手機辨識，真人驗證由您操作。'),
              children: [
                SwitchRow(T('自動登入'), auto.login, onChanged: (v) => settings.set('auto.login', v)),
                SwitchRow(T('自動同步'), auto.sync, onChanged: (v) => settings.set('auto.sync', v)),
                SwitchRow(T('自動寫入'), auto.write, onChanged: (v) => settings.set('auto.write', v)),
                SwitchRow(T('機器學習分類'), auto.learn, onChanged: (v) => settings.set('auto.learn', v)),
                SwitchRow(T('同步完成通知'), auto.notify, onChanged: (v) => settings.set('auto.notify', v)),
              ],
            ),
            SmbSection(
              title: T('分析規則'),
              footer: T('由上往下比對，第一條符合的生效；向左滑可上移或刪除。沒有符合時沿用智慧記帳的關鍵字規則。'),
              children: [
                for (final rule in rules)
                  SwipeActions(
                    key: ValueKey(rule.id),
                    actions: [
                      (T('刪除'), () => store.run((b) => b.deleteImportRule(rule.id)), destructive: true),
                      (T('上移'), () => store.run((b) => b.raiseImportRule(rule.id)), destructive: false),
                    ],
                    child: EntryRow(
                      title: store.book.category(rule.categoryId)?.name ?? T('分類已刪除'),
                      detail: _summary(rule),
                      onTap: () => _open(ImportRuleForm(rule: rule)),
                    ),
                  ),
                ButtonRow(T('新增規則'), onPressed: () => _open(const ImportRuleForm())),
              ],
            ),
          ],
        );
      },
    );
  }
}

class ImportRuleForm extends StatefulWidget {
  const ImportRuleForm({super.key, this.rule});
  final ImportRule? rule;

  @override
  State<ImportRuleForm> createState() => _ImportRuleFormState();
}

class _ImportRuleFormState extends State<ImportRuleForm> {
  late final _rule = widget.rule;
  late final _keyword = TextEditingController(text: _rule?.keyword ?? '');
  late final _low = TextEditingController(text: _rule?.minMinor == null ? '' : MoneyFormat.editable(_rule!.minMinor!));
  late final _high = TextEditingController(text: _rule?.maxMinor == null ? '' : MoneyFormat.editable(_rule!.maxMinor!));
  late final _from = TextEditingController(text: _rule?.fromTime ?? '');
  late final _to = TextEditingController(text: _rule?.toTime ?? '');
  late final _days = {...?_rule?.weekdays};
  late var _category = _rule?.categoryId ?? '';

  @override
  void dispose() {
    for (final c in [_keyword, _low, _high, _from, _to]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _save() {
    final store = context.store;
    if (_category.isEmpty) return T('請選擇分類');
    final amounts = <int?>[];
    for (final c in [_low, _high]) {
      final text = c.text.trim();
      final value = double.tryParse(text);
      if (text.isNotEmpty && (value == null || value < 0 || value >= 1e11)) return T('金額格式不正確');
      amounts.add(value == null ? null : (value * 100).round());
    }
    final times = <String?>[];
    for (final c in [_from, _to]) {
      final text = c.text.trim();
      if (text.isEmpty) {
        times.add(null);
        continue;
      }
      final parts = text.replaceAll('：', ':').split(':').map(int.tryParse).toList();
      final h = parts.length == 2 ? parts[0] : null, m = parts.length == 2 ? parts[1] : null;
      if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return T('時間格式不正確');
      times.add('${'$h'.padLeft(2, '0')}:${'$m'.padLeft(2, '0')}');
    }
    final ok = store.run(
      (b) => b.saveImportRule(
        ImportRule(
          id: _rule?.id ?? newId(),
          ledgerId: store.activeLedgerId,
          keyword: _keyword.text,
          minMinor: amounts[0],
          maxMinor: amounts[1],
          fromTime: times[0],
          toTime: times[1],
          weekdays: _days.isEmpty ? null : (_days.toList()..sort()),
          categoryId: _category,
        ),
      ),
    );
    return ok ? null : store.takeError();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return FormPage(
      title: _rule == null ? T('新增規則') : T('編輯規則'),
      onSave: _save,
      builder: (context) => [
        SmbSection(
          children: [
            PickerRow(
              T('記到分類'),
              _category,
              categoryGroups([...store.categories(CategoryKind.expense), ...store.categories(CategoryKind.income)]),
              onChanged: (v) => setState(() => _category = v),
            ),
          ],
        ),
        SmbSection(
          title: T('條件（留空表示不限）'),
          footer: T('銀行與發票沒有提供位置，地點請用商家名稱比對。沒有時間的明細不符合時間條件。'),
          children: [
            Field(T('商家或摘要包含（可用「或」「和」）'), _keyword),
            Field(T('最低金額'), _low, number: true),
            Field(T('最高金額'), _high, number: true),
            Field(T('開始時間（例 11:00）'), _from),
            Field(T('結束時間（例 14:00）'), _to),
          ],
        ),
        SmbSection(
          title: T('星期（不選表示每天）'),
          children: [
            for (var day = 1; day <= 7; day++)
              SwitchRow(
                _AutomationScreenState.dayName(day),
                _days.contains(day),
                onChanged: (v) => setState(() => v ? _days.add(day) : _days.remove(day)),
              ),
          ],
        ),
      ],
    );
  }
}
