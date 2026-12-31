/// 資產: totals, account groups, account pages and their forms.
library;

import 'package:material_ui/material_ui.dart';

import '../../app/rate_sync.dart' show currencyCodes;
import '../../core/ledger_book.dart';
import '../scope.dart';
import '../widgets/kit.dart';
import '../widgets/ledger_switcher.dart';
import '../widgets/transaction_row.dart';
import 'cards.dart';
import 'loans.dart';
import 'securities.dart';

/// "USD 12" for a foreign account, "12" for TWD.
String accountMoney(BuildContext context, int minor, String accountId) {
  final code = context.store.book.account(accountId)?.currencyCode;
  return code == null || code == 'TWD' ? MoneyFormat.text(minor) : '$code ${MoneyFormat.text(minor)}';
}

class AccountsScreen extends StatelessWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final settings = context.services.settings;
    final ledgerId = store.activeLedgerId;
    final summary = store.book.assetSummary(ledgerId);
    final loans = store.book.loanTotals(ledgerId);
    final accounts = store.activeAccounts;
    final debt = accounts
        .where((a) => a.accountKind == AccountKind.credit)
        .fold<int>(0, (sum, a) => sum + (store.baseBalance(a) < 0 ? -store.baseBalance(a) : 0));
    // Credit cards are managed from the summary row, not listed here.
    final groups = <String, List<Account>>{};
    for (final a in accounts.where((a) => a.accountKind != AccountKind.credit)) {
      (groups[a.group ?? T('未分組')] ??= []).add(a);
    }

    Widget split(String title, int minor, Color color) => Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14)),
        child: Figure(title, MoneyFormat.text(minor), color: color, size: 18),
      ),
    );

    Widget drill(String title, int minor, Widget page, {Color? color}) => InkWell(
      onTap: () => context.push(page, dialog: true),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(title, style: TextStyle(color: theme.text, fontSize: 17)),
            ),
            Text(MoneyFormat.text(minor), style: amountStyle(color ?? theme.text, 17, FontWeight.w400)),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, size: 18, color: theme.muted),
          ],
        ),
      ),
    );

    return Scaffold(
      appBar: SmbNavBar(
        title: T('資產'),
        leading: const Glass(child: LedgerSwitcher(iconOnly: true)),
        actions: [
          IconButton(
            tooltip: T('管理帳戶'),
            onPressed: () => context.push(const AccountManagementScreen(), dialog: true),
            icon: Fa('fa-gear', size: 20, color: theme.text),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: SmbList(
          children: [
            SmbCard(
              onTap: () => alert(context, T('總資產'), T('總資產 = 可支配 + 借出 - 借入 + 未報銷 + 有價證券市值（計入者）。信用卡等負債另外顯示。')),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(T('總資產'), style: TextStyle(color: theme.muted, fontSize: 12.5)),
                      const SizedBox(width: 6),
                      Icon(Icons.info_outline, size: 15, color: theme.muted),
                    ],
                  ),
                  FittedBox(
                    alignment: Alignment.centerLeft,
                    fit: BoxFit.scaleDown,
                    child: Text(
                      MoneyFormat.text(summary.totalMinor),
                      style: amountStyle(theme.text, 30, FontWeight.w700),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      split(T('可支配'), summary.disposableMinor, theme.ok),
                      const SizedBox(width: 10),
                      split(T('負債'), summary.liabilityMinor, theme.danger),
                    ],
                  ),
                ],
              ),
            ),
            SmbCard(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                    child: Text(
                      T('資產簡表'),
                      style: TextStyle(color: theme.text, fontSize: 17, fontWeight: FontWeight.w600),
                    ),
                  ),
                  drill(T('借出'), loans.receivable, const LoansScreen(lend: true)),
                  drill(T('借入'), loans.payable, const LoansScreen(lend: false)),
                  drill(T('有價證券'), store.book.includedSecuritiesMinor(ledgerId), const SecuritiesScreen()),
                  drill(T('信用卡欠款'), debt, const CardsScreen(), color: debt > 0 ? theme.danger : null),
                ],
              ),
            ),
            Text(T('資產帳戶'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            if (groups.isEmpty)
              EmptyState(
                T('還沒有帳戶'),
                icon: 'fa-wallet',
                action: T('新增帳戶'),
                onAction: () => context.push(const AccountForm(), dialog: true),
              ),
            for (final MapEntry(key: name, value: members) in groups.entries)
              () {
                // Collapsed groups as "ledgerId/group", kept between launches.
                final key = '$ledgerId/$name';
                final collapsed = settings.string('assets.collapsed').split('\n').toSet();
                final closed = collapsed.contains(key);
                final total = members
                    .where((a) => a.countsInGroup)
                    .fold<int>(0, (sum, a) => sum + store.baseBalance(a));
                return ListenableBuilder(
                  listenable: settings,
                  builder: (context, _) {
                    final closed = settings.string('assets.collapsed').split('\n').contains(key);
                    return SmbCard(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        children: [
                          InkWell(
                            onTap: () {
                              final all = settings.string('assets.collapsed').split('\n').toSet();
                              all.contains(key) ? all.remove(key) : all.add(key);
                              settings.set('assets.collapsed', all.where((e) => e.isNotEmpty).join('\n'));
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      name,
                                      style: TextStyle(color: theme.text, fontSize: 17, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                  Text(MoneyFormat.text(total), style: amountStyle(theme.muted, 17, FontWeight.w400)),
                                  const SizedBox(width: 4),
                                  Icon(closed ? Icons.chevron_right : Icons.expand_more, size: 18, color: theme.muted),
                                ],
                              ),
                            ),
                          ),
                          if (!closed)
                            for (final a in members) AccountRow(a, chevron: false),
                        ],
                      ),
                    );
                  },
                  key: ValueKey('$key$closed'),
                );
              }(),
          ],
        ),
      ),
    );
  }
}

class AccountRow extends StatelessWidget {
  const AccountRow(this.account, {super.key, this.trailing, this.chevron = true});
  final bool chevron;
  final Account account;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final note = [
      if (!account.countsInAssets) T('不計入資產'),
      if (!account.countsInGroup) T('不計入群組統計'),
      if (account.archived == true) T('已封存'),
    ].join(' · ');
    return Opacity(
      opacity: account.countsInAssets && account.archived != true ? 1 : 0.6,
      child: EntryRow(
        icon: accountIcon(account),
        title: account.name,
        detail: note,
        amount: accountMoney(context, context.store.money(account), account.id),
        chevron: chevron,
        onTap: () => context.push(AccountScreen(account.id)),
      ),
    );
  }
}

/// All accounts, including cards and archived ones, with ordering and group names.
class AccountManagementScreen extends StatelessWidget {
  const AccountManagementScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final accounts = store.activeAccounts;
    final names = {for (final a in accounts) ?a.group}.toList();
    return SmbPage(
      title: T('帳戶管理'),
      actions: [
        IconButton(
          tooltip: T('新增帳戶'),
          onPressed: () => context.push(const AccountForm(), dialog: true),
          icon: const Icon(Icons.add),
        ),
      ],
      children: [
        for (final group in accountGroups(accounts))
          SmbSection(
            title: group.title,
            children: [
              for (final option in group.options)
                if (store.book.account(option.id) case final account?) AccountRow(account),
            ],
          ),
        SmbSection(
          children: [
            EntryRow(
              title: T('帳戶排序'),
              chevron: true,
              onTap: () => context.push(
                ReorderScreen(
                  title: T('帳戶排序'),
                  items: [for (final a in accounts) (a.id, a.name)],
                  onDone: (ids) => store.run((b) => b.reorderAccounts(ids)),
                ),
              ),
            ),
            if (names.length > 1)
              EntryRow(
                title: T('群組排序'),
                chevron: true,
                onTap: () => context.push(
                  ReorderScreen(
                    title: T('群組排序'),
                    items: [for (final n in names) (n, n)],
                    onDone: (order) => store.run((b) => b.setAccountGroupOrder(store.activeLedgerId, order)),
                  ),
                ),
              ),
          ],
        ),
        if (names.isNotEmpty)
          SmbSection(
            title: T('群組名稱（點一下改名）'),
            children: [
              for (final name in names)
                EntryRow(
                  title: name,
                  chevron: true,
                  onTap: () async {
                    final to = await askText(context, T('群組改名'), initial: name);
                    if (to != null && to != name)
                      store.run((b) => b.renameAccountGroup(store.activeLedgerId, name, to));
                  },
                ),
            ],
          ),
        if (store.archivedAccounts.isNotEmpty)
          SmbSection(title: T('已封存'), children: [for (final a in store.archivedAccounts) AccountRow(a)]),
      ],
    );
  }
}

/// Drag to reorder; saved when leaving with 完成.
class ReorderScreen extends StatefulWidget {
  const ReorderScreen({super.key, required this.title, required this.items, required this.onDone});
  final String title;
  final List<(String, String)> items;
  final ValueChanged<List<String>> onDone;

  @override
  State<ReorderScreen> createState() => _ReorderScreenState();
}

class _ReorderScreenState extends State<ReorderScreen> {
  late final _items = [...widget.items];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: SmbNavBar(
      title: widget.title,
      actions: [
        TextButton(
          onPressed: () {
            widget.onDone([for (final i in _items) i.$1]);
            Navigator.pop(context);
          },
          child: Text(T('完成')),
        ),
      ],
    ),
    body: SafeArea(
      child: ReorderableListView(
        padding: const EdgeInsets.all(12),
        onReorderItem: (from, to) => setState(() => _items.insert(to, _items.removeAt(from))),
        children: [for (final (id, name) in _items) ListTile(key: ValueKey(id), title: Text(name))],
      ),
    ),
  );
}

/// Asks what to do with an account's records, then deletes it.
Future<bool> deleteAccount(BuildContext context, Account account) async {
  final store = context.store;
  final history = store.book.accountHasHistory(account.id);
  final count = store.book.removableAccountEntries(account.id).length;
  bool? removing = false;
  if (!history) {
    if (!await confirm(context, T('刪除「{0}」？', [account.name]), action: T('刪除帳戶'))) return false;
  } else {
    removing = await showDialog<bool>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: Text(T('刪除「{0}」？', [account.name])),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: Text(
              T('目前餘額 {0}。可刪除的紀錄 {1} 筆；和其他帳戶的轉帳會保留。保留的資料之後可在「備份與匯入 → 進階管理」刪除。刪除後無法復原。', [
                accountMoney(context, store.money(account), account.id),
                count,
              ]),
            ),
          ),
          SimpleDialogOption(onPressed: () => Navigator.pop(dialog, false), child: Text(T('刪除帳戶，保留資料'))),
          if (count > 0)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(T('刪除帳戶和資料'), style: TextStyle(color: context.smb.danger)),
            ),
          SimpleDialogOption(onPressed: () => Navigator.pop(dialog), child: Text(T('取消'))),
        ],
      ),
    );
  }
  if (removing == null) return false;
  return store.run((b) => removing! ? b.deleteAccountWithData(account.id) : b.deleteAccount(account.id));
}

class AccountScreen extends StatelessWidget {
  const AccountScreen(this.accountId, {super.key});
  final String accountId;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final account = store.book.account(accountId);
    if (account == null) return SmbPage(title: T('帳戶詳情'), children: const []);
    final rows = store.book.history(accountId);
    final balance = store.money(account);
    final credit = account.accountKind == AccountKind.credit;
    final debt = balance < 0 ? -balance : 0;
    final limit = account.creditLimitMinor;
    String money(int v) => accountMoney(context, v, accountId);
    String dayOfMonth(int? day) => day == null ? T('未設定') : T('每月 {0} 日', [day]);
    final archived = account.archived == true;

    final header = <Widget>[
      SmbCard(
        child: Column(
          children: [
            Row(
              children: [
                IconBadge(accountIcon(account)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(account.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ),
                Text(money(balance), style: amountStyle(theme.text, 18, FontWeight.w700)),
              ],
            ),
            if (archived) Text(T('此帳戶已封存'), style: TextStyle(color: theme.danger)),
            const SizedBox(height: 8),
            InfoRow(T('帳戶類型'), credit ? T('信用帳戶') : T('現金帳戶')),
            if (credit) ...[
              InfoRow(T('目前欠款'), money(debt), color: debt > 0 ? theme.danger : null),
              if (limit != null) ...[
                InfoRow(T('信用額度'), money(limit)),
                InfoRow(T('可用額度'), money(limit > debt ? limit - debt : 0)),
              ],
              InfoRow(T('結帳日'), dayOfMonth(account.closeDay)),
              InfoRow(T('繳款日'), dayOfMonth(account.dueDay)),
            ] else ...[
              InfoRow(T('所屬群組'), account.group ?? T('未分組')),
              InfoRow(T('列入群組統計'), account.countsInGroup ? T('是') : T('否')),
            ],
            InfoRow(T('列入資產'), account.countsInAssets ? T('是') : T('否')),
          ],
        ),
      ),
      Text(T('交易紀錄（{0} 筆）', [rows.length]), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      if (rows.isEmpty) EmptyState(T('還沒有交易紀錄'), icon: 'fa-receipt'),
    ];
    final footer = <Widget>[
      if (archived)
        WideButton(T('恢復帳戶'), secondary: true, onPressed: () => store.setArchivedAccount(false, accountId))
      else
        WideButton(
          T('封存帳戶'),
          secondary: true,
          onPressed: () async {
            if (await confirm(context, T('封存這個帳戶？交易紀錄會保留。'), action: T('封存帳戶'))) {
              store.setArchivedAccount(true, accountId);
            }
          },
        ),
      WideButton(
        T('刪除帳戶'),
        destructive: true,
        onPressed: () async {
          final navigator = Navigator.of(context);
          if (await deleteAccount(context, account)) navigator.pop();
        },
      ),
    ];

    return Scaffold(
      appBar: SmbNavBar(
        title: T('帳戶詳情'),
        actions: [
          if (!archived)
            TextButton(
              onPressed: () => context.push(AccountForm(account: account), dialog: true),
              child: Text(T('編輯')),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: contentWidth),
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: header.length + rows.length + footer.length,
              itemBuilder: (context, i) {
                if (i < header.length) return Padding(padding: const EdgeInsets.only(bottom: 12), child: header[i]);
                final row = i - header.length;
                if (row < rows.length) {
                  final item = rows[row];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: TransactionRow(item.transaction, history: item, historyAccountId: accountId),
                  );
                }
                return Padding(padding: const EdgeInsets.only(top: 8), child: footer[row - rows.length]);
              },
            ),
          ),
        ),
      ),
    );
  }
}

class AccountForm extends StatefulWidget {
  const AccountForm({super.key, this.account, this.initialKind = AccountKind.cash});
  final Account? account;
  final AccountKind initialKind;

  @override
  State<AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends State<AccountForm> {
  late final AccountProfile _profile = widget.account == null
      ? (AccountProfile()..kind = widget.initialKind)
      : AccountProfile.of(widget.account!);
  late final _name = TextEditingController(text: _profile.name);
  late final _group = TextEditingController(text: _profile.group);
  late final _opening = TextEditingController(text: widget.account == null ? '' : _plain(_profile.openingMinor));
  late final _limit = TextEditingController(
    text: _profile.creditLimitMinor == null ? '' : MoneyFormat.editable(_profile.creditLimitMinor!),
  );

  static String _plain(int minor) => '${minor < 0 ? '-' : ''}${MoneyFormat.editable(minor)}';

  @override
  void dispose() {
    for (final c in [_name, _group, _opening, _limit]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Empty means zero; anything unparsable is rejected.
  int? _minor(String text) => text.trim().isEmpty ? 0 : signedMinor(text);

  String? _save() {
    final opening = _minor(_opening.text);
    if (opening == null) return T('金額格式錯誤');
    int? limit;
    if (_limit.text.trim().isNotEmpty) {
      limit = _minor(_limit.text);
      if (limit == null) return T('信用額度格式錯誤');
    }
    _profile
      ..name = _name.text
      ..group = _group.text
      ..openingMinor = opening
      ..creditLimitMinor = limit;
    final store = context.store;
    final ok = store.run((b) => b.saveAccount(store.activeLedgerId, _profile, id: widget.account?.id));
    return ok ? null : store.takeError();
  }

  Widget _dayRow(String title, int? value, ValueChanged<int?> onChanged) => PickerRow(
    title,
    value?.toString() ?? '',
    [
      PickGroup(title, [
        for (var d = 1; d <= 31; d++) PickOption('$d', T('{0} 日', [d])),
      ]),
    ],
    emptyLabel: T('未設定'),
    onChanged: (v) => setState(() => onChanged(int.tryParse(v))),
  );

  @override
  Widget build(BuildContext context) {
    final cash = _profile.kind == AccountKind.cash;
    final theme = context.smb;
    return FormPage(
      title: widget.account == null ? T('新增帳戶') : T('編輯帳戶'),
      onSave: _save,
      builder: (context) => [
        Field(T('帳戶名稱'), _name),
        Segments(
          [(AccountKind.cash, T('現金帳戶')), (AccountKind.credit, T('信用帳戶'))],
          _profile.kind,
          onChanged: (v) => setState(() => _profile.kind = v),
        ),
        if (cash) Field(T('所屬群組（選填）'), _group),
        SmbSection(
          children: [
            PickerRow(T('幣別'), _profile.currency, [
              PickGroup(T('幣別'), [for (final c in currencyCodes) PickOption(c, c)]),
            ], onChanged: (v) => setState(() => _profile.currency = v)),
          ],
        ),
        SmbCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(T('圖示'), style: TextStyle(color: theme.muted, fontSize: 13)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  for (final icon in accountIcons)
                    Semantics(
                      button: true,
                      selected: _profile.icon == icon,
                      label: icon.substring(3),
                      child: InkResponse(
                        onTap: () => setState(() => _profile.icon = _profile.icon == icon ? '' : icon),
                        child: Container(
                          width: 46,
                          height: 46,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _profile.icon == icon ? theme.primary.withValues(alpha: 0.3) : theme.button,
                          ),
                          child: Fa(icon, size: 20, color: theme.primary),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        Field(
          cash ? T('期初金額') : (widget.account == null ? T('目前欠款') : T('期初欠款（之後的交易另外累加）')),
          _opening,
          number: true,
          signed: true,
          hint: '0',
        ),
        if (!cash) ...[
          Field(T('信用額度（選填）'), _limit, number: true),
          SmbSection(
            children: [
              _dayRow(T('結帳日'), _profile.closeDay, (v) => _profile.closeDay = v),
              _dayRow(T('繳款日'), _profile.dueDay, (v) => _profile.dueDay = v),
            ],
          ),
        ],
        SmbSection(
          children: [
            SwitchRow(
              T('列入資產'),
              _profile.includeInAssets,
              onChanged: (v) => setState(() => _profile.includeInAssets = v),
            ),
            if (cash)
              SwitchRow(
                T('列入群組統計'),
                _profile.includeInGroupStatistics,
                onChanged: (v) => setState(() => _profile.includeInGroupStatistics = v),
              ),
          ],
        ),
      ],
    );
  }
}
