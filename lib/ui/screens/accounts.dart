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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text(title, style: TextStyle(color: theme.muted, fontSize: 12)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(MoneyFormat.text(minor), style: amountStyle(color, 17)),
            ),
          ],
        ),
      ),
    );

    Widget summaryRow(String title, int minor, Widget page, {bool debt = false}) => Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => context.push(page, dialog: true),
        child: Row(
          children: [
            Expanded(child: Text(title)),
            Text(
              MoneyFormat.text(minor),
              style: amountStyle(debt && minor > 0 ? theme.danger : theme.text, 17, FontWeight.w400),
            ),
            const SizedBox(width: 8),
            Icon(CupertinoIcons.chevron_right, size: 12, color: theme.muted),
          ],
        ),
      ),
    );

    return Scaffold(
      appBar: SmbNavBar(
        title: T('資產'),
        leading: const Glass(child: LedgerSwitcher(bar: true)),
        actions: [
          IconButton(
            tooltip: T('管理帳戶'),
            onPressed: () => context.push(const AccountManagementScreen(), dialog: true),
            icon: const Icon(CupertinoIcons.gear_alt_fill, size: 22),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: SmbList(
          children: [
            SmbCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  Row(
                    children: [
                      Text(T('總資產'), style: TextStyle(color: theme.muted, fontSize: 12)),
                      const SizedBox(width: 8),
                      Tooltip(
                        message: T('查看總資產說明'),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () =>
                              alert(context, T('總資產'), T('總資產 = 可支配 + 借出 - 借入 + 未報銷 + 有價證券市值（計入者）。信用卡等負債另外顯示。')),
                          child: Icon(CupertinoIcons.info_circle, size: 14, color: theme.primary),
                        ),
                      ),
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
                  Row(
                    spacing: 10,
                    children: [
                      split(T('可支配'), summary.disposableMinor, theme.ok),
                      split(T('負債'), summary.liabilityMinor, theme.danger),
                    ],
                  ),
                ],
              ),
            ),
            SmbCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 14,
                children: [
                  Text(T('資產簡表'), style: const TextStyle(fontWeight: FontWeight.w600)),
                  summaryRow(T('借出'), loans.receivable, const LoansScreen(lend: true)),
                  summaryRow(T('借入'), loans.payable, const LoansScreen(lend: false)),
                  summaryRow(T('有價證券'), store.book.includedSecuritiesMinor(ledgerId), const SecuritiesScreen()),
                  summaryRow(T('信用卡欠款'), debt, const CardsScreen(), debt: true),
                ],
              ),
            ),
            Text(T('資產帳戶'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            for (final MapEntry(key: name, value: members) in groups.entries)
              _GroupCard(name, members, key: ValueKey('$ledgerId/$name')),
          ],
        ),
      ),
    );
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard(this.name, this.members, {super.key});
  final String name;
  final List<Account> members;

  /// Collapsed groups as "ledgerId/group", kept between launches.
  static const _setting = 'assets.collapsed';

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final settings = context.services.settings;
    final key = '${store.activeLedgerId}/$name';
    final total = members.where((a) => a.countsInGroup).fold<int>(0, (sum, a) => sum + store.baseBalance(a));
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final all = settings.string(_setting).split('\n').where((e) => e.isNotEmpty).toSet();
        final closed = all.contains(key);
        return SmbCard(
          child: Column(
            spacing: 12,
            children: [
              Semantics(
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => settings.set(_setting, (closed ? all.difference({key}) : {...all, key}).join('\n')),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      Text(MoneyFormat.text(total), style: amountStyle(theme.muted, 17, FontWeight.w400)),
                      const SizedBox(width: 8),
                      Icon(
                        closed ? CupertinoIcons.chevron_right : CupertinoIcons.chevron_down,
                        size: 12,
                        color: theme.muted,
                      ),
                    ],
                  ),
                ),
              ),
              if (!closed)
                for (final a in members) AccountRow(a, inset: false),
            ],
          ),
        );
      },
    );
  }
}

class AccountRow extends StatelessWidget {
  const AccountRow(this.account, {super.key, this.inset = true});
  final Account account;

  /// Off inside a card; a row of a list also has the arrow of a link.
  final bool inset;

  @override
  Widget build(BuildContext context) {
    final note = [
      if (!account.countsInAssets) T('不計入資產'),
      if (!account.countsInGroup) T('不計入群組統計'),
      if (account.archived == true) T('已封存'),
    ].join(' · ');
    return Opacity(
      opacity: account.countsInAssets && account.archived != true ? 1 : 0.55,
      child: EntryRow(
        leading: IconBadge(accountIcon(account), size: 32),
        title: account.name,
        detail: note,
        amount: accountMoney(context, context.store.money(account), account.id),
        chevron: inset,
        inset: inset,
        onTap: () => context.push(AccountScreen(account.id)),
      ),
    );
  }
}

/// 帳戶管理: all accounts, including cards and archived ones, with ordering and group names.
class AccountManagementScreen extends StatefulWidget {
  const AccountManagementScreen({super.key});

  @override
  State<AccountManagementScreen> createState() => _AccountManagementScreenState();
}

class _AccountManagementScreenState extends State<AccountManagementScreen> {
  var _editing = false;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final accounts = store.activeAccounts;
    // Groups in the order the screens show them.
    final names = {for (final a in accounts) ?a.group}.toList();
    Widget link(Account account) => SwipeDelete(
      key: ValueKey(account.id),
      onDelete: () => deleteAccount(context, account),
      child: AccountRow(account),
    );
    return SmbPage(
      title: T('帳戶管理'),
      actions: [
        EditButton(_editing, onChanged: (v) => setState(() => _editing = v)),
        IconButton(
          tooltip: T('新增帳戶'),
          onPressed: () => context.push(const AccountForm(), dialog: true),
          icon: const Icon(CupertinoIcons.plus),
        ),
      ],
      children: [
        for (final group in accountGroups(accounts))
          MovableSection(
            title: group.title,
            editing: _editing,
            ids: [for (final o in group.options) o.id],
            row: (id) => link(store.book.account(id)!),
            onMoved: (ids) => store.run((b) => b.reorderAccounts(ids)),
          ),
        if (names.isNotEmpty)
          MovableSection(
            title: T('群組順序與名稱（點一下改名，按「編輯」拖曳排序）'),
            editing: _editing,
            ids: names,
            row: (name) => ButtonRow(name, onPressed: () => context.push(GroupRenameForm(name), dialog: true)),
            onMoved: (order) => store.run((b) => b.setAccountGroupOrder(store.activeLedgerId, order)),
          ),
        if (store.archivedAccounts.isNotEmpty)
          SmbSection(title: T('已封存'), children: [for (final a in store.archivedAccounts) link(a)]),
      ],
    );
  }
}

class GroupRenameForm extends StatefulWidget {
  const GroupRenameForm(this.old, {super.key});
  final String old;

  @override
  State<GroupRenameForm> createState() => _GroupRenameFormState();
}

class _GroupRenameFormState extends State<GroupRenameForm> {
  late final _name = TextEditingController(text: widget.old);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: T('群組改名'),
    onSave: () {
      final store = context.store;
      final ok = store.run((b) => b.renameAccountGroup(store.activeLedgerId, widget.old, _name.text));
      return ok ? null : store.takeError();
    },
    builder: (_) => [Field(T('群組名稱'), _name)],
  );
}

/// Confirms deleting an account and says what happens to its records. True when it is gone.
Future<bool> deleteAccount(BuildContext context, Account account) async {
  final store = context.store;
  final history = store.book.accountHasHistory(account.id);
  final count = store.book.removableAccountEntries(account.id).length;
  final removing = await actionSheet(
    context,
    history
        ? T('刪除「{0}」？目前餘額 {1}。可刪除的紀錄 {2} 筆；和其他帳戶的轉帳會保留。保留的資料之後可在「資料管理與備份 → 進階管理」刪除。刪除後無法復原。', [
            account.name,
            accountMoney(context, store.money(account), account.id),
            count,
          ])
        : T('刪除「{0}」？', [account.name]),
    [
      (history ? T('刪除帳戶，保留資料') : T('刪除帳戶'), false, destructive: true),
      if (history && count > 0) (T('刪除帳戶和資料'), true, destructive: true),
    ],
  );
  if (removing == null) return false;
  if (store.run((b) => removing ? b.deleteAccountWithData(account.id) : b.deleteAccount(account.id))) return true;
  final error = store.takeError();
  if (context.mounted) await alert(context, error);
  return false;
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

    Widget line(String title, String value, {Color? color}) => InfoRow(title, value, color: color, size: 15);
    const title3 = TextStyle(fontSize: 20, fontWeight: FontWeight.w700);

    final header = <Widget>[
      SmbCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Row(
              children: [
                Expanded(child: Text(account.name, style: title3)),
                Text(money(balance), style: amountStyle(theme.text, 20, FontWeight.w700)),
              ],
            ),
            if (archived) Text(T('此帳戶已封存'), style: TextStyle(color: theme.danger, fontSize: 13)),
            line(T('帳戶類型'), credit ? T('信用帳戶') : T('現金帳戶')),
            if (credit) ...[
              line(T('目前欠款'), money(debt), color: debt > 0 ? theme.danger : null),
              if (limit != null) ...[
                line(T('信用額度'), money(limit)),
                line(T('可用額度'), money(limit > debt ? limit - debt : 0)),
              ],
              line(T('結帳日'), dayOfMonth(account.closeDay)),
              line(T('繳款日'), dayOfMonth(account.dueDay)),
            ] else ...[
              line(T('所屬群組'), account.group ?? T('未分組')),
              line(T('列入群組統計'), account.countsInGroup ? T('是') : T('否')),
            ],
            line(T('列入資產'), account.countsInAssets ? T('是') : T('否')),
          ],
        ),
      ),
      Text(T('交易紀錄（{0} 筆）', [rows.length]), style: title3),
    ];
    final red = TextButton.styleFrom(foregroundColor: theme.danger);
    final footer = <Widget>[
      if (archived)
        TextButton(onPressed: () => store.setArchivedAccount(false, accountId), child: Text(T('恢復帳戶')))
      else
        TextButton(
          style: red,
          onPressed: () async {
            if (await confirm(context, T('封存這個帳戶？交易紀錄會保留。'), action: T('封存帳戶'))) {
              store.setArchivedAccount(true, accountId);
            }
          },
          child: Text(T('封存帳戶')),
        ),
      TextButton(
        style: red,
        onPressed: () async {
          final navigator = Navigator.of(context);
          if (await deleteAccount(context, account)) navigator.pop();
        },
        child: Text(T('刪除帳戶')),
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
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: header.length + rows.length + footer.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, i) {
                if (i < header.length) return header[i];
                final row = i - header.length;
                if (row >= rows.length) return Center(child: footer[row - rows.length]);
                final item = rows[row];
                return TransactionCard(item.transaction, history: item, historyAccountId: accountId);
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

  Widget _dayPicker(String title, int? value, ValueChanged<int?> onChanged) => MenuPicker<int?>(title, value, [
    (null, T('未設定')),
    for (var d = 1; d <= 31; d++) (d, T('{0} 日', [d])),
  ], onChanged: (v) => setState(() => onChanged(v)));

  @override
  Widget build(BuildContext context) {
    final cash = _profile.kind == AccountKind.cash;
    final theme = context.smb;
    return FormPage(
      title: widget.account == null ? T('新增帳戶') : T('編輯帳戶'),
      onSave: _save,
      builder: (context) => [
        SmbSection(
          children: [
            Field(T('帳戶名稱'), _name),
            MenuPicker(T('幣別'), _profile.currency, [
              for (final c in currencyCodes) (c, c),
            ], onChanged: (v) => setState(() => _profile.currency = v)),
            MenuPicker(T('帳戶類型'), _profile.kind, [
              (AccountKind.cash, T('現金帳戶')),
              (AccountKind.credit, T('信用帳戶')),
            ], onChanged: (v) => setState(() => _profile.kind = v)),
            if (cash) Field(T('所屬群組（選填）'), _group),
          ],
        ),
        SmbSection(
          title: T('圖示'),
          children: [
            GridView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 6,
                mainAxisSpacing: 10,
                mainAxisExtent: 40,
              ),
              children: [
                for (final icon in accountIcons)
                  Semantics(
                    button: true,
                    selected: _profile.icon == icon,
                    label: icon.substring(3),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _profile.icon = _profile.icon == icon ? '' : icon),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _profile.icon == icon ? theme.primary.withValues(alpha: 0.3) : null,
                        ),
                        child: Fa(icon, color: theme.text),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
        SmbSection(
          title: cash ? T('期初金額') : (widget.account == null ? T('目前欠款') : T('期初欠款（之後的交易另外累加）')),
          children: [Field('0', _opening, number: true, signed: true)],
        ),
        if (!cash)
          SmbSection(
            title: T('信用卡'),
            children: [
              Field(T('信用額度（選填）'), _limit, number: true),
              _dayPicker(T('結帳日'), _profile.closeDay, (v) => _profile.closeDay = v),
              _dayPicker(T('繳款日'), _profile.dueDay, (v) => _profile.dueDay = v),
            ],
          ),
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
