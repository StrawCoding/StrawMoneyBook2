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
        final small = TextStyle(color: theme.muted, fontSize: 13);
        return SmbCard(
          child: Column(
            spacing: 8,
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
                  Semantics(
                    button: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => context.push(BudgetScreen(day: day), dialog: true),
                      child: Text(T('查看'), style: TextStyle(color: theme.primary)),
                    ),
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
              Text(T('剩餘 · 已用 {0}%', [(ratio * 100).round()]), style: small),
              if (daily && day != store.today) Text('$day', style: small),
              Meter(ratio, label: T('預算')),
              if (reserved > 0) Text(T('保留 {0}', [MoneyFormat.text(reserved)]), style: small),
              _Ends(T('預算 {0}', [MoneyFormat.text(budget)]), T('已用 {0}', [MoneyFormat.text(spent)])),
            ],
          ),
        );
      },
    );
  }
}

class _Ends extends StatelessWidget {
  const _Ends(this.left, this.right, {this.size = 13});
  final String left, right;
  final double size;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: context.smb.muted, fontSize: size);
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

    // One full-width row per thing that can be done here, with its current setting.
    Widget action(String title, IconData icon, VoidCallback run, {String? value}) => Semantics(
      button: true,
      child: SmbCard(
        onTap: run,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 32),
          child: Row(
            children: [
              SizedBox(width: 28, child: Icon(icon, size: 22, color: theme.primary)),
              const SizedBox(width: 12),
              Expanded(child: Text(title)),
              if (value != null) Text(value, style: TextStyle(color: theme.muted)),
              const SizedBox(width: 12),
              Icon(CupertinoIcons.chevron_right, size: 17, color: theme.muted),
            ],
          ),
        ),
      ),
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
        spacing: 6,
        children: [
          Row(
            children: [
              icon,
              const SizedBox(width: 8),
              Expanded(
                child: Row(
                  spacing: 8,
                  children: [
                    Flexible(child: Text(name)),
                    if (daily) Text(T('日均'), style: TextStyle(color: theme.primary, fontSize: 11)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                T('剩 {0}', [MoneyFormat.text(remain)]),
                style: amountStyle(remain < 0 ? theme.danger : theme.text, 17, FontWeight.w400),
              ),
            ],
          ),
          Meter(ratio, label: name),
          _Ends(left, right, size: 12),
        ],
      ),
    );

    return SmbPage(
      title: T('預算'),
      actions: [IconButton(tooltip: T('新增預算'), onPressed: addItem, icon: const Icon(CupertinoIcons.plus))],
      children: [
        Stepper2(
          L(HomeFeed.title(HomeFilterMode.month, day, store.activePayDay)),
          onStep: (d) => setState(() => _picked = d < 0 ? period.range.start.addDays(-1) : period.range.end.addDays(1)),
        ),
        SmbCard(
          child: Column(
            spacing: 6,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  MoneyFormat.text(overview.remainMinor),
                  style: amountStyle(overview.isOver ? theme.danger : theme.text, 30, FontWeight.w700),
                ),
              ),
              Text(T('剩餘'), style: TextStyle(color: theme.muted, fontSize: 13)),
              Meter(overview.ratio, label: T('預算')),
              _Ends(
                T('預算 {0}', [MoneyFormat.text(overview.budgetMinor)]),
                T('已用 {0}', [MoneyFormat.text(overview.spentMinor)]),
              ),
            ],
          ),
        ),
        for (final row in overview.rows)
          meterCard(
            icon: CategoryIcon(store.categoryIcon(row.item.categoryId), color: theme.text),
            name: store.categoryName(row.item.categoryId),
            daily: row.item.isDaily,
            remain: row.remainMinor,
            ratio: row.ratio,
            left: T('預算 {0}', [MoneyFormat.text(row.budgetMinor)]),
            right: T('已用 {0}', [MoneyFormat.text(row.spentMinor)]),
            onTap: () => context.push(BudgetForm(periodKey: period.key, item: row.item), dialog: true),
          ),
        for (final (pool, s) in pools.map((p) => (p, store.book.poolStats(p, period.range, store.today))))
          meterCard(
            icon: Icon(CupertinoIcons.square_stack_3d_up_fill, size: 20, color: theme.text),
            name: pool.name,
            remain: s.periodRemainMinor,
            ratio: s.periodBudgetMinor > 0 ? s.spentPeriodMinor / s.periodBudgetMinor : 0,
            left: T('今日可用 {0}', [MoneyFormat.text(s.todayRemainMinor)]),
            right: T('預算 {0}', [MoneyFormat.text(s.periodBudgetMinor)]),
            onTap: () => context.push(PoolScreen(poolId: pool.id, range: period.range), dialog: true),
          ),
        if (empty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              T('這一期還沒有預算'),
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.muted),
            ),
          ),
        if (empty && store.book.hasBudget(ledgerId, previous.key))
          action(
            T('沿用上期預算'),
            CupertinoIcons.arrow_uturn_right,
            () => store.run((b) => b.copyBudget(ledgerId, previous.key, period.key)),
          ),
        action(T('新增分類預算'), CupertinoIcons.plus, addItem),
        action(
          T('新增共享額度池'),
          CupertinoIcons.square_stack_3d_up,
          () => context.push(PoolForm(periodKey: period.key), dialog: true),
        ),
        if (!empty)
          action(
            T('結餘自動轉帳'),
            CupertinoIcons.arrow_right_arrow_left,
            () => context.push(AutoSaveScreen(period.key), dialog: true),
            value: rules > 0 ? T('已啟用 {0} 項', [rules]) : T('關閉'),
          ),
        if (period.range.end < store.today && overview.remainMinor > 0)
          action(
            T('結餘存入帳戶'),
            CupertinoIcons.tray_arrow_down,
            () => context.push(SurplusForm(overview.remainMinor), dialog: true),
          ),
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
            SegmentRow([(false, T('固定金額')), (true, T('日均'))], _daily, onChanged: (v) => setState(() => _daily = v)),
            Field(_daily ? T('每日金額') : T('本期金額'), _amount, number: true),
          ],
        ),
        if (item == null)
          SmbSection(
            children: [
              StepperRow(
                T('套用期數：{0}', [_months]),
                _months,
                min: 1,
                max: 12,
                onChanged: (v) => setState(() => _months = v),
              ),
            ],
          ),
        if (_daily)
          SmbSection(
            title: T('適用日期'),
            children: [
              SegmentRow(
                [(DayRuleUnit.weekday, T('依星期')), (DayRuleUnit.monthday, T('依日期'))],
                _unit,
                onChanged: (v) {
                  if (v == _unit) return;
                  setState(() {
                    _unit = v;
                    _values.clear();
                  });
                },
              ),
              GridView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisSpacing: 6,
                  mainAxisExtent: 32,
                ),
                children: [
                  for (var v = 1; v <= (_unit == DayRuleUnit.weekday ? 7 : 31); v++)
                    Semantics(
                      button: true,
                      selected: _values.contains(v),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _values.contains(v) ? _values.remove(v) : _values.add(v)),
                        child: Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _values.contains(v) ? theme.primary.withValues(alpha: 0.35) : null,
                          ),
                          child: FittedBox(child: Text(_unit == DayRuleUnit.weekday ? names[v - 1] : '$v')),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        if (item != null)
          ConfirmButton(
            T('刪除預算'),
            onConfirmed: () {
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
    Widget line(String title, int minor) => EntryRow(title: title, amount: MoneyFormat.text(minor));
    String own(String categoryId) {
      final child = pool.children?.where((c) => c.categoryId == categoryId).firstOrNull;
      return child == null ? '' : ' / ${MoneyFormat.text(child.item(pool).resolvedMinor(range))}';
    }

    return SmbPage(
      title: T('額度池詳情'),
      actions: [
        TextButton(
          onPressed: () => context.push(PoolForm(periodKey: pool.periodKey, pool: pool), dialog: true),
          child: Text(T('編輯')),
        ),
      ],
      children: [
        SmbSection(
          title: pool.name,
          children: [
            line(pool.isDaily ? T('每日金額') : T('本期總額'), pool.amountMinor),
            if (pool.isDaily) line(T('本期總額'), stats.periodBudgetMinor),
            line(T('已用'), stats.spentPeriodMinor),
            line(T('剩餘'), stats.periodRemainMinor),
            line(T('今日可用'), stats.todayRemainMinor),
          ],
        ),
        SmbSection(
          title: T('子項目'),
          children: [
            for (final item in detail.categories)
              EntryRow(
                leading: IconBadge(store.categoryIcon(item.id), size: 30),
                title: store.categoryName(item.id),
                amount: MoneyFormat.text(item.spentMinor) + own(item.id),
              ),
          ],
        ),
        SmbSection(
          title: T('本期交易'),
          children: [
            if (detail.entries.isEmpty) Text(T('這一期還沒有交易'), style: TextStyle(color: context.smb.muted)),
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
        SegmentRow([(false, T('本期總額')), (true, T('每日額度'))], _daily, onChanged: (v) => setState(() => _daily = v)),
        Field(_daily ? T('每日金額') : T('本期金額'), _amount, number: true),
        SwitchRow(T('剩餘額度留在池內'), _rolls, onChanged: (v) => setState(() => _rolls = v)),
        SmbSection(
          children: [
            LinkRow(
              value: T('已選 {0} 個', [_picked.length]),
              onTap: () async {
                await context.push(_PoolCategoryPicker(_picked));
                if (mounted) setState(() {});
              },
              child: Text(T('共用的分類')),
            ),
          ],
        ),
        if (_picked.isNotEmpty)
          SmbSection(
            title: T('子項目預算（選填）'),
            children: [
              for (final c in categories.where((c) => _picked.contains(c.id)))
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 28,
                        child: Center(child: CategoryIcon(c.icon, color: theme.text)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Text(c.name)),
                      SizedBox(
                        width: 120,
                        child: TextField(
                          controller: _own.putIfAbsent(c.id, TextEditingController.new),
                          textAlign: TextAlign.end,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            hintText: T('不限'),
                            filled: false,
                            contentPadding: const EdgeInsets.symmetric(vertical: 15),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        if (pool != null)
          ConfirmButton(
            T('刪除額度池'),
            onConfirmed: () {
              final navigator = Navigator.of(context);
              // The pool's own page has nothing left to show either.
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

/// Which categories draw from a pool.
class _PoolCategoryPicker extends StatefulWidget {
  const _PoolCategoryPicker(this.picked);

  /// Changed in place; the form reads it again when this page closes.
  final Set<String> picked;

  @override
  State<_PoolCategoryPicker> createState() => _PoolCategoryPickerState();
}

class _PoolCategoryPickerState extends State<_PoolCategoryPicker> {
  @override
  Widget build(BuildContext context) {
    final picked = widget.picked;
    return SmbPage(
      title: T('共用的分類'),
      children: [
        for (final group in categoryGroups(context.store.categories(CategoryKind.expense)))
          SmbSection(
            title: group.title,
            children: [
              for (final c in group.options)
                Semantics(
                  button: true,
                  selected: picked.contains(c.id),
                  child: InkWell(
                    onTap: () => setState(() => picked.contains(c.id) ? picked.remove(c.id) : picked.add(c.id)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Row(
                        children: [
                          IconBadge(c.icon, size: 30),
                          const SizedBox(width: 12),
                          Expanded(child: Text(c.name)),
                          Icon(
                            picked.contains(c.id) ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                            color: context.smb.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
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

    Widget row(String title, Widget icon, SaveScope scope, String refId) {
      final draft = BudgetSaveRule(
        ledgerId: ledgerId,
        periodKey: periodKey,
        scope: scope,
        refId: refId,
        sourceAccountId: '',
        targetAccountId: '',
      );
      final current = store.book.budgetSaveRules.where((r) => r.id == draft.id).firstOrNull;
      return LinkRow(
        value: current == null ? T('關閉') : T('存到 {0}', [store.accountName(current.targetAccountId)]),
        onTap: () => context.push(AutoSaveForm(draft: draft, current: current)),
        child: Row(
          children: [
            SizedBox(width: 28, child: Center(child: icon)),
            const SizedBox(width: 12),
            Expanded(child: Text(title)),
          ],
        ),
      );
    }

    final items = store.book.budgetItemsOf(ledgerId, periodKey);
    final pools = store.book.budgetPoolsOf(ledgerId, periodKey);
    return SmbPage(
      title: T('結餘自動轉帳'),
      children: [
        SmbSection(title: T('整期結餘'), children: [row(T('全部結餘'), const Icon(CupertinoIcons.sum), SaveScope.total, '')]),
        SmbSection(
          title: items.isEmpty && pools.isEmpty ? null : T('其他池'),
          footer: T('固定預算在期間結束後轉帳；日均預算每天結算前一天。轉出帳戶餘額不足時，下次開啟 App 再試。'),
          children: [
            for (final item in items)
              row(
                store.categoryName(item.categoryId),
                CategoryIcon(store.categoryIcon(item.categoryId), color: theme.text),
                SaveScope.item,
                item.id,
              ),
            for (final pool in pools)
              row(pool.name, const Icon(CupertinoIcons.square_stack_3d_up), SaveScope.pool, pool.id),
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
  String? _error;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final jars = {for (final j in store.jars) j.id};
    return SmbPage(
      title: T('自動轉帳'),
      form: true,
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
        ButtonRow(
          T('啟用'),
          onPressed: () {
            final d = widget.draft;
            final rule = BudgetSaveRule(
              ledgerId: d.ledgerId,
              periodKey: d.periodKey,
              scope: d.scope,
              refId: d.refId,
              sourceAccountId: _source,
              targetAccountId: _target,
            );
            if (store.run((b) => b.saveBudgetSaveRule(rule))) {
              Navigator.pop(context);
            } else {
              setState(() => _error = store.takeError());
            }
          },
        ),
        if (widget.current != null)
          ButtonRow(
            T('關閉自動轉帳'),
            destructive: true,
            onPressed: () {
              store.run((b) => b.deleteBudgetSaveRule(widget.draft.id));
              Navigator.pop(context);
            },
          ),
        if (_error case final error?) Text(error, style: TextStyle(color: context.smb.danger)),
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
        PickerRow(T('轉出帳戶'), _from, accountGroups(store.activeAccounts), onChanged: (v) => setState(() => _from = v)),
        PickerRow(T('存入帳戶'), _to, accountGroups(store.activeAccounts), onChanged: (v) => setState(() => _to = v)),
        Field(T('金額'), _amount, number: true),
      ],
    );
  }
}
