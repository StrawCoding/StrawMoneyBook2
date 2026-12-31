/// 預算: the home card, the period page, category budgets, shared pools and leftover transfers.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/ledger_book.dart';
import '../scope.dart';
import '../widgets/kit.dart';
import '../widgets/transaction_row.dart';

class BudgetSummaryCard extends StatelessWidget {
  const BudgetSummaryCard({super.key, required this.day});
  final CivilDate day;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final settings = context.services.settings;
    final ledgerId = store.activeLedgerId;
    final period = store.budgetPeriod(day);
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final daily = settings.flag('home.budgetDaily');
        final overview = store.book.budgetOverview(ledgerId, period.key, period.range);
        final today = store.book.dailyBudget(ledgerId, period.key, day);
        final pools = store.book
            .budgetPoolsOf(ledgerId, period.key)
            .map((p) => store.book.poolStats(p, period.range, day))
            .toList();
        final budget = daily
            ? pools.fold<int>(today.plannedMinor, (s, p) => s + p.todayAllowanceMinor)
            : overview.budgetMinor;
        final spent = daily
            ? pools.fold<int>(today.spentOnDayMinor, (s, p) => s + p.spentOnDayMinor)
            : overview.spentMinor;
        final remain = daily
            ? pools.fold<int>(today.remainMinor, (s, p) => s + p.todayRemainMinor)
            : overview.remainMinor;
        final ratio = budget > 0 ? spent / budget : 0.0;
        final reserved = store.book.reservedMinor(ledgerId, period.key, period.range, day, includeDay: !daily);
        return SmbCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 180,
                    child: Segments(
                      [(false, T('本期')), (true, T('當日可用'))],
                      daily,
                      onChanged: (v) => settings.set('home.budgetDaily', v),
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => context.push(BudgetScreen(day: day), dialog: true),
                    child: Text(T('查看')),
                  ),
                ],
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  MoneyFormat.text(remain),
                  style: amountStyle(remain < 0 ? theme.danger : theme.text, 30, FontWeight.w700),
                ),
              ),
              Text(
                T('剩餘 · 已用 {0}%', [(ratio * 100).round()]),
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.muted, fontSize: 12.5),
              ),
              if (daily && day != store.today)
                Text(
                  '$day',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.muted, fontSize: 12.5),
                ),
              const SizedBox(height: 8),
              Meter(ratio, label: T('預算')),
              if (reserved > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    T('保留 {0}', [MoneyFormat.text(reserved)]),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: theme.muted, fontSize: 13),
                  ),
                ),
              const SizedBox(height: 8),
              _Ends(T('預算 {0}', [MoneyFormat.text(budget)]), T('已用 {0}', [MoneyFormat.text(spent)])),
            ],
          ),
        );
      },
    );
  }
}

class _Ends extends StatelessWidget {
  const _Ends(this.left, this.right);
  final String left, right;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: context.smb.muted, fontSize: 12.5);
    return Row(
      children: [
        Expanded(child: Text(left, style: style)),
        Expanded(
          child: Text(right, textAlign: TextAlign.end, style: style),
        ),
      ],
    );
  }
}

class BudgetScreen extends StatefulWidget {
  const BudgetScreen({super.key, this.day});
  final CivilDate? day;

  @override
  State<BudgetScreen> createState() => _BudgetScreenState();
}

class _BudgetScreenState extends State<BudgetScreen> {
  late var _picked = widget.day;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final ledgerId = store.activeLedgerId;
    final day = _picked ?? store.today;
    final period = store.budgetPeriod(day);
    final previous = store.budgetPeriod(period.range.start.addDays(-1));
    final overview = store.book.budgetOverview(ledgerId, period.key, period.range);
    final pools = store.book.budgetPoolsOf(ledgerId, period.key);
    final empty = overview.rows.isEmpty && pools.isEmpty;
    final rules = store.book.budgetSaveRules.where((r) => r.ledgerId == ledgerId && r.periodKey == period.key).length;

    void addItem() => context.push(BudgetForm(periodKey: period.key), dialog: true);

    // Each tool is a card of its own.
    Widget action(String title, String icon, VoidCallback run, {String value = '', IconData? symbol}) => SmbSection(
      children: [MenuRow(title, icon, detail: value, symbol: symbol, onTap: run)],
    );

    Widget meterCard({
      required Widget icon,
      required String name,
      required int remain,
      required double ratio,
      required String left,
      required String right,
      required VoidCallback onTap,
      bool daily = false,
    }) => SmbCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              icon,
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: name,
                    children: [
                      if (daily)
                        TextSpan(
                          text: '  ${T('日均')}',
                          style: TextStyle(color: theme.primary, fontSize: 11),
                        ),
                    ],
                  ),
                  style: TextStyle(color: theme.text, fontSize: 17),
                ),
              ),
              Text(
                T('剩 {0}', [MoneyFormat.text(remain)]),
                style: amountStyle(remain < 0 ? theme.danger : theme.text, 17, FontWeight.w400),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Meter(ratio, label: name),
          const SizedBox(height: 4),
          _Ends(left, right),
        ],
      ),
    );

    return SmbPage(
      title: T('預算'),
      actions: [IconButton(tooltip: T('新增預算'), onPressed: addItem, icon: const Icon(Icons.add))],
      children: [
        Stepper2(
          L(HomeFeed.title(HomeFilterMode.month, day, store.activePayDay)),
          onStep: (d) => setState(() => _picked = d < 0 ? period.range.start.addDays(-1) : period.range.end.addDays(1)),
        ),
        SmbCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                MoneyFormat.text(overview.remainMinor),
                textAlign: TextAlign.center,
                style: amountStyle(overview.isOver ? theme.danger : theme.text, 30, FontWeight.w700),
              ),
              Text(
                T('剩餘'),
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.muted, fontSize: 12.5),
              ),
              const SizedBox(height: 8),
              Meter(overview.ratio, label: T('預算')),
              const SizedBox(height: 4),
              _Ends(
                T('預算 {0}', [MoneyFormat.text(overview.budgetMinor)]),
                T('已用 {0}', [MoneyFormat.text(overview.spentMinor)]),
              ),
            ],
          ),
        ),
        for (final row in overview.rows)
          meterCard(
            icon: CategoryIcon(store.categoryIcon(row.item.categoryId), size: 18, color: theme.text),
            name: store.categoryName(row.item.categoryId),
            daily: row.item.isDaily,
            remain: row.remainMinor,
            ratio: row.ratio,
            left: T('預算 {0}', [MoneyFormat.text(row.budgetMinor)]),
            right: T('已用 {0}', [MoneyFormat.text(row.spentMinor)]),
            onTap: () => context.push(BudgetForm(periodKey: period.key, item: row.item), dialog: true),
          ),
        for (final pool in pools)
          () {
            final s = store.book.poolStats(pool, period.range, store.today);
            return meterCard(
              icon: Icon(Icons.layers, size: 20, color: theme.text),
              name: pool.name,
              remain: s.periodRemainMinor,
              ratio: s.periodBudgetMinor > 0 ? s.spentPeriodMinor / s.periodBudgetMinor : 0,
              left: T('今日可用 {0}', [MoneyFormat.text(s.todayRemainMinor)]),
              right: T('預算 {0}', [MoneyFormat.text(s.periodBudgetMinor)]),
              onTap: () => context.push(PoolScreen(poolId: pool.id, range: period.range)),
            );
          }(),
        if (empty) EmptyState(T('這一期還沒有預算'), icon: 'fa-chart-pie', action: T('新增分類預算'), onAction: addItem),
        if (empty && store.book.hasBudget(ledgerId, previous.key))
          action(
            T('沿用上期預算'),
            'fa-rotate-left',
            () => store.run((b) => b.copyBudget(ledgerId, previous.key, period.key)),
          ),
        if (!empty) action(T('新增分類預算'), '', addItem, symbol: Icons.add),
        action(
          T('新增共享額度池'),
          '',
          () => context.push(PoolForm(periodKey: period.key), dialog: true),
          symbol: Icons.layers_outlined,
        ),
        if (!empty)
          action(
            T('結餘自動轉帳'),
            'fa-arrow-right-arrow-left',
            () => context.push(AutoSaveScreen(period.key)),
            value: rules > 0 ? T('已啟用 {0} 項', [rules]) : T('關閉'),
          ),
        if (period.range.end < store.today && overview.remainMinor > 0)
          action(T('結餘存入帳戶'), 'fa-piggy-bank', () => context.push(SurplusForm(overview.remainMinor), dialog: true)),
      ],
    );
  }
}

class BudgetForm extends StatefulWidget {
  const BudgetForm({super.key, required this.periodKey, this.item});
  final String periodKey;
  final BudgetItem? item;

  @override
  State<BudgetForm> createState() => _BudgetFormState();
}

class _BudgetFormState extends State<BudgetForm> {
  late var _category = widget.item?.categoryId ?? '';
  late final _amount = TextEditingController(
    text: widget.item == null ? '' : MoneyFormat.editable(widget.item!.amountMinor),
  );
  late var _daily = widget.item?.isDaily ?? false;
  late var _unit = widget.item?.ruleUnit ?? DayRuleUnit.weekday;
  late final _values = <int>{...?widget.item?.ruleValues};
  var _months = 1;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  String? _save() {
    final store = context.store;
    if (_category.isEmpty) return T('請選擇分類');
    final minor = signedMinor(_amount.text);
    if (minor == null) return T('金額格式錯誤');
    final saved = BudgetItem(
      id: widget.item?.id ?? newId(),
      ledgerId: store.activeLedgerId,
      periodKey: widget.periodKey,
      categoryId: _category,
      amountMinor: minor,
      isDaily: _daily,
      ruleUnit: _daily ? _unit : null,
      ruleValues: _daily ? (_values.toList()..sort()) : [],
    );
    // The key's first day anchors the following periods.
    final parts = widget.periodKey.split(RegExp(r'\D+')).map(int.tryParse).whereType<int>().toList();
    final start = parts.length >= 2 ? CivilDate(parts[0], parts[1], parts.length > 2 ? parts[2] : 1) : store.today;
    final later = widget.item != null || _months <= 1
        ? <String>[]
        : Budgets.periodKeysAfter(start, _months - 1, store.activePayDay);
    final ok = store.run((b) => b.saveBudgetItemRange(saved, later));
    return ok ? null : store.takeError();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final item = widget.item;
    final names = weekdayNames(sundayFirst: false);
    return FormPage(
      title: item == null ? T('新增預算') : T('編輯預算'),
      onSave: _save,
      builder: (context) => [
        SmbSection(
          children: [
            PickerRow(
              T('分類'),
              _category,
              categoryGroups(store.categories(CategoryKind.expense)),
              onChanged: (v) => setState(() => _category = v),
            ),
          ],
        ),
        Segments([(false, T('固定金額')), (true, T('日均'))], _daily, onChanged: (v) => setState(() => _daily = v)),
        Field(_daily ? T('每日金額') : T('本期金額'), _amount, number: true),
        if (item == null)
          SmbCard(
            child: Row(
              children: [
                Expanded(child: Text(T('套用期數：{0}', [_months]))),
                IconButton(
                  tooltip: T('減'),
                  onPressed: _months > 1 ? () => setState(() => _months--) : null,
                  icon: const Icon(Icons.remove),
                ),
                IconButton(
                  tooltip: T('加'),
                  onPressed: _months < 12 ? () => setState(() => _months++) : null,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
          ),
        if (_daily) ...[
          Segments(
            [(DayRuleUnit.weekday, T('依星期')), (DayRuleUnit.monthday, T('依日期'))],
            _unit,
            onChanged: (v) {
              if (v != _unit) {
                setState(() {
                  _unit = v;
                  _values.clear();
                });
              }
            },
          ),
          SmbCard(
            child: GridView.count(
              crossAxisCount: 7,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (var v = 1; v <= (_unit == DayRuleUnit.weekday ? 7 : 31); v++)
                  Semantics(
                    button: true,
                    selected: _values.contains(v),
                    child: InkResponse(
                      onTap: () => setState(() => _values.contains(v) ? _values.remove(v) : _values.add(v)),
                      child: Container(
                        margin: const EdgeInsets.all(2),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _values.contains(v) ? theme.primary.withValues(alpha: 0.35) : null,
                        ),
                        child: Text(_unit == DayRuleUnit.weekday ? names[v - 1] : '$v'),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (item != null)
          WideButton(
            T('刪除預算'),
            destructive: true,
            onPressed: () async {
              if (!await confirm(context, T('刪除預算'), action: T('刪除')) || !context.mounted) return;
              if (store.run((b) => b.deleteBudgetItem(item.id))) Navigator.pop(context);
            },
          ),
      ],
    );
  }
}

/// A pool's use, its categories and this period's entries.
class PoolScreen extends StatelessWidget {
  const PoolScreen({super.key, required this.poolId, required this.range});
  final String poolId;
  final DayRange range;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final pool = store.book.budgetPools.where((p) => p.id == poolId).firstOrNull;
    if (pool == null) return SmbPage(title: T('額度池詳情'), children: const []);
    final stats = store.book.poolStats(pool, range, store.today);
    final detail = store.book.poolDetail(pool, range);
    return SmbPage(
      title: T('額度池詳情'),
      actions: [
        TextButton(
          onPressed: () => context.push(PoolForm(periodKey: pool.periodKey, pool: pool), dialog: true),
          child: Text(T('編輯')),
        ),
      ],
      children: [
        SmbCard(
          child: Column(
            children: [
              Text(pool.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              InfoRow(pool.isDaily ? T('每日金額') : T('本期總額'), MoneyFormat.text(pool.amountMinor)),
              if (pool.isDaily) InfoRow(T('本期總額'), MoneyFormat.text(stats.periodBudgetMinor)),
              InfoRow(T('已用'), MoneyFormat.text(stats.spentPeriodMinor)),
              InfoRow(T('剩餘'), MoneyFormat.text(stats.periodRemainMinor)),
              InfoRow(T('今日可用'), MoneyFormat.text(stats.todayRemainMinor)),
            ],
          ),
        ),
        SmbSection(
          title: T('子項目'),
          children: [
            for (final item in detail.categories)
              () {
                final child = pool.children?.where((c) => c.categoryId == item.id).firstOrNull;
                final own = child == null ? '' : ' / ${MoneyFormat.text(child.item(pool).resolvedMinor(range))}';
                return EntryRow(
                  icon: store.categoryIcon(item.id),
                  title: store.categoryName(item.id),
                  amount: '${MoneyFormat.text(item.spentMinor)}$own',
                );
              }(),
          ],
        ),
        SmbSection(
          title: T('本期交易'),
          children: [
            if (detail.entries.isEmpty) EntryRow(title: T('這一期還沒有交易')),
            for (final tx in detail.entries) TransactionRow(tx),
          ],
        ),
      ],
    );
  }
}

class PoolForm extends StatefulWidget {
  const PoolForm({super.key, required this.periodKey, this.pool});
  final String periodKey;
  final BudgetPool? pool;

  @override
  State<PoolForm> createState() => _PoolFormState();
}

class _PoolFormState extends State<PoolForm> {
  late final _name = TextEditingController(text: widget.pool?.name ?? '');
  late final _amount = TextEditingController(
    text: widget.pool == null ? '' : MoneyFormat.editable(widget.pool!.amountMinor),
  );
  late var _daily = widget.pool?.isDaily ?? false;
  late var _rolls = widget.pool?.rolls != false;
  late final _picked = <String>{...?widget.pool?.categoryIds};
  late final _own = <String, TextEditingController>{
    for (final c in widget.pool?.children ?? const <PoolChild>[])
      c.categoryId: TextEditingController(text: MoneyFormat.editable(c.amountMinor)),
  };

  @override
  void dispose() {
    for (final c in [_name, _amount, ..._own.values]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _save() {
    final store = context.store;
    final minor = positiveMinor(_amount.text);
    if (minor == null) return T('請輸入大於 0 的金額');
    final children = <PoolChild>[];
    for (final id in _picked) {
      final value = positiveMinor(_own[id]?.text ?? '');
      if (value == null) continue;
      // Keeps the daily rule an imported child item came with.
      final old = widget.pool?.children?.where((c) => c.categoryId == id).firstOrNull;
      children.add(
        PoolChild(
          categoryId: id,
          amountMinor: value,
          isDaily: old?.isDaily ?? false,
          ruleUnit: old?.ruleUnit,
          ruleValues: old?.ruleValues ?? [],
        ),
      );
    }
    final result =
        BudgetPool(
            id: widget.pool?.id ?? newId(),
            ledgerId: store.activeLedgerId,
            periodKey: widget.periodKey,
            name: _name.text,
            amountMinor: minor,
            isDaily: _daily,
            categoryIds: _picked.toList(),
          )
          ..rolls = _rolls ? null : false
          ..children = children;
    final ok = store.run((b) => b.saveBudgetPool(result));
    return ok ? null : store.takeError();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final categories = store.categories(CategoryKind.expense);
    final pool = widget.pool;
    return FormPage(
      title: pool == null ? T('新增共享額度池') : T('編輯共享額度池'),
      onSave: _save,
      builder: (context) => [
        Field(T('名稱'), _name),
        Segments([(false, T('本期總額')), (true, T('每日額度'))], _daily, onChanged: (v) => setState(() => _daily = v)),
        Field(_daily ? T('每日金額') : T('本期金額'), _amount, number: true),
        SmbSection(children: [SwitchRow(T('剩餘額度留在池內'), _rolls, onChanged: (v) => setState(() => _rolls = v))]),
        for (final group in categoryGroups(categories))
          SmbSection(
            title: T('共用的分類') + ' · ' + group.title,
            children: [
              for (final c in group.options)
                EntryRow(
                  selected: _picked.contains(c.id),
                  icon: c.icon,
                  title: c.name,
                  onTap: () => setState(() => _picked.contains(c.id) ? _picked.remove(c.id) : _picked.add(c.id)),
                ),
            ],
          ),
        if (_picked.isNotEmpty)
          SmbSection(
            title: T('子項目預算（選填）'),
            children: [
              for (final c in categories.where((c) => _picked.contains(c.id)))
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  child: Row(
                    children: [
                      CategoryIcon(c.icon, size: 20, color: theme.primary),
                      const SizedBox(width: 10),
                      Expanded(child: Text(c.name)),
                      SizedBox(
                        width: 130,
                        child: TextField(
                          controller: _own.putIfAbsent(c.id, TextEditingController.new),
                          textAlign: TextAlign.end,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(hintText: T('不限')),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        if (pool != null)
          WideButton(
            T('刪除額度池'),
            destructive: true,
            onPressed: () async {
              if (!await confirm(context, T('刪除額度池'), action: T('刪除')) || !context.mounted) return;
              final navigator = Navigator.of(context);
              if (store.run((b) => b.deleteBudgetPool(pool.id))) {
                navigator
                  ..pop()
                  ..pop();
              }
            },
          ),
      ],
    );
  }
}

/// 結餘自動轉帳: the whole period, each category budget and each pool can move what is left.
class AutoSaveScreen extends StatelessWidget {
  const AutoSaveScreen(this.periodKey, {super.key});
  final String periodKey;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final ledgerId = store.activeLedgerId;

    Widget row(String title, String icon, SaveScope scope, String refId) {
      final draft = BudgetSaveRule(
        ledgerId: ledgerId,
        periodKey: periodKey,
        scope: scope,
        refId: refId,
        sourceAccountId: '',
        targetAccountId: '',
      );
      final current = store.book.budgetSaveRules.where((r) => r.id == draft.id).firstOrNull;
      return EntryRow(
        icon: icon,
        title: title,
        amount: current == null ? T('關閉') : T('存到 {0}', [store.accountName(current.targetAccountId)]),
        amountColor: theme.muted,
        chevron: true,
        onTap: () => context.push(AutoSaveForm(draft: draft, current: current), dialog: true),
      );
    }

    final items = store.book.budgetItemsOf(ledgerId, periodKey);
    final pools = store.book.budgetPoolsOf(ledgerId, periodKey);
    return SmbPage(
      title: T('結餘自動轉帳'),
      children: [
        SmbSection(title: T('整期結餘'), children: [row(T('全部結餘'), 'fa-coins', SaveScope.total, '')]),
        SmbSection(
          title: items.isEmpty && pools.isEmpty ? null : T('其他池'),
          footer: T('固定預算在期間結束後轉帳；日均預算每天結算前一天。轉出帳戶餘額不足時，下次開啟 App 再試。'),
          children: [
            for (final item in items)
              row(store.categoryName(item.categoryId), store.categoryIcon(item.categoryId), SaveScope.item, item.id),
            for (final pool in pools) row(pool.name, 'fa-vault', SaveScope.pool, pool.id),
          ],
        ),
      ],
    );
  }
}

class AutoSaveForm extends StatefulWidget {
  const AutoSaveForm({super.key, required this.draft, this.current});
  final BudgetSaveRule draft;
  final BudgetSaveRule? current;

  @override
  State<AutoSaveForm> createState() => _AutoSaveFormState();
}

class _AutoSaveFormState extends State<AutoSaveForm> {
  late var _source = widget.current?.sourceAccountId ?? '';
  late var _target = widget.current?.targetAccountId ?? '';

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final jars = {for (final j in store.jars) j.id};
    return FormPage(
      title: T('自動轉帳'),
      saveLabel: T('啟用'),
      onSave: () {
        final d = widget.draft;
        final rule = BudgetSaveRule(
          ledgerId: d.ledgerId,
          periodKey: d.periodKey,
          scope: d.scope,
          refId: d.refId,
          sourceAccountId: _source,
          targetAccountId: _target,
        );
        final ok = store.run((b) => b.saveBudgetSaveRule(rule));
        return ok ? null : store.takeError();
      },
      builder: (context) => [
        SmbSection(
          footer: jars.isEmpty ? T('轉入的帳戶要是存錢筒，請先到「功能 → 存錢筒」建立。') : null,
          children: [
            PickerRow(
              T('轉出帳戶'),
              _source,
              accountGroups(store.activeAccounts),
              onChanged: (v) => setState(() => _source = v),
            ),
            PickerRow(
              T('轉入存錢筒'),
              _target,
              accountGroups(store.activeAccounts.where((a) => jars.contains(a.id))),
              onChanged: (v) => setState(() => _target = v),
            ),
            SwitchRow(
              T('事後修改時自動補轉差額'),
              store.book.budgetSaveFollowsChanges == true,
              onChanged: (on) => store.run((b) => b.budgetSaveFollowsChanges = on),
            ),
          ],
        ),
        if (widget.current != null)
          WideButton(
            T('關閉自動轉帳'),
            destructive: true,
            onPressed: () {
              store.run((b) => b.deleteBudgetSaveRule(widget.draft.id));
              Navigator.pop(context);
            },
          ),
      ],
    );
  }
}

/// Moves what was left of a finished period by hand.
class SurplusForm extends StatefulWidget {
  const SurplusForm(this.remaining, {super.key});
  final int remaining;

  @override
  State<SurplusForm> createState() => _SurplusFormState();
}

class _SurplusFormState extends State<SurplusForm> {
  late final _amount = TextEditingController(text: MoneyFormat.editable(widget.remaining));
  var _from = '', _to = '';

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return FormPage(
      title: T('結餘存入帳戶'),
      onSave: () {
        final minor = positiveMinor(_amount.text);
        if (minor == null) return T('請輸入大於 0 的金額');
        if (_from.isEmpty || _to.isEmpty) return T('請選擇帳戶');
        final ok = store.saveTransaction(
          kind: TransactionKind.transfer,
          accountId: _from,
          peerAccountId: _to,
          amountMajor: minor / 100,
          dayKey: '${store.today}',
          extras: TransactionExtras(note: T('預算結餘')),
        );
        return ok ? null : store.takeError();
      },
      builder: (context) => [
        SmbSection(
          children: [
            PickerRow(
              T('轉出帳戶'),
              _from,
              accountGroups(store.activeAccounts),
              onChanged: (v) => setState(() => _from = v),
            ),
            PickerRow(T('存入帳戶'), _to, accountGroups(store.activeAccounts), onChanged: (v) => setState(() => _to = v)),
          ],
        ),
        Field(T('金額'), _amount, number: true),
      ],
    );
  }
}
