part of '../ledger_book.dart';

/// "2026-03" or "pay:2026-03-05:2026-04-04".
DayRange? rangeOfPeriodKey(String key) {
  final parts = key.split(':');
  if (parts.length == 3 && parts[0] == 'pay') {
    final start = CivilDate.tryParse(parts[1]), end = CivilDate.tryParse(parts[2]);
    if (start != null && end != null) return DayRange(start, end);
  }
  final start = CivilDate.tryParse('$key-01');
  if (start == null) return null;
  return DayRange(start, CivilDate(start.year, start.month, CivilDate.daysIn(start.year, start.month)));
}

extension BudgetItemRules on BudgetItem {
  /// Weekdays or month days this daily item applies to; empty for fixed items.
  List<int> get activeValues => isDaily && ruleUnit != null ? normalizeDayValues(ruleUnit!.name, ruleValues) : const [];
  bool isActiveOn(CivilDate day) => isDaily && dayRuleActive(ruleUnit?.name, activeValues, day);

  /// Daily amounts are multiplied by the matching days in the period.
  int resolvedMinor(DayRange range) {
    final amount = max(0, amountMinor);
    if (!isDaily) return amount;
    var count = 0;
    for (var day = range.start; day <= range.end; day = day.addDays(1)) {
      if (isActiveOn(day)) count++;
    }
    if (count != 0 && amount > int64Max ~/ count) return int64Max;
    return amount * count;
  }
}

double usedRatio(int spent, int budget) => budget > 0 ? spent / budget : 0;

class BudgetRow {
  const BudgetRow(this.item, this.budgetMinor, this.spentMinor);
  final BudgetItem item;
  final int budgetMinor, spentMinor;
  int get remainMinor => satAdd(budgetMinor, satNeg(spentMinor));
  double get ratio => usedRatio(spentMinor, budgetMinor);
}

class BudgetOverview {
  const BudgetOverview(this.rows, this.budgetMinor, this.spentMinor);
  final List<BudgetRow> rows;
  final int budgetMinor, spentMinor;
  int get remainMinor => satAdd(budgetMinor, satNeg(spentMinor));
  double get ratio => usedRatio(spentMinor, budgetMinor);
  bool get isOver => spentMinor > budgetMinor;
}

class PoolStats {
  const PoolStats({
    required this.rolls,
    required this.periodBudgetMinor,
    required this.spentPeriodMinor,
    required this.spentBeforeMinor,
    required this.spentOnDayMinor,
    required this.remainingDays,
    required this.todayAllowanceMinor,
  });
  final bool rolls;
  final int periodBudgetMinor, spentPeriodMinor, spentBeforeMinor, spentOnDayMinor, remainingDays, todayAllowanceMinor;
  int get todayRemainMinor => todayAllowanceMinor - spentOnDayMinor;
  int get periodRemainMinor => periodBudgetMinor - spentPeriodMinor;
  bool get isOver => todayAllowanceMinor > 0 && spentOnDayMinor > todayAllowanceMinor;
  bool get isPeriodOver => periodBudgetMinor > 0 && spentPeriodMinor > periodBudgetMinor;
}

/// Shared budget pool math (SMB `budget-pool-daily.js`):
/// todayAllowance = floor(max(0, periodBudget - spentBefore) / remainingDays)
abstract final class SharedPool {
  /// Days from [day] (inclusive) to the period end; 0 when past it.
  static int remainingDays(DayRange period, CivilDate day) {
    if (day > period.end) return 0;
    final start = day > period.start ? day : period.start;
    return max(1, period.end.dayNumber - start.dayNumber + 1);
  }

  static int periodBudget(int amountMinor, bool daily, DayRange period) =>
      max(0, amountMinor) * (daily ? period.days : 1);

  static int todayAllowance(int periodBudget, int spentBefore, int remainingDays) =>
      max(0, periodBudget - spentBefore) ~/ max(1, remainingDays);

  static PoolStats stats({
    required int amountMinor,
    required bool daily,
    required bool rolls,
    required DayRange period,
    required int spentPeriodMinor,
    required int spentOnDayMinor,
    required CivilDate day,
  }) {
    final budget = periodBudget(amountMinor, daily, period);
    final spentPeriod = max(0, spentPeriodMinor), spentOnDay = max(0, spentOnDayMinor);
    final spentBefore = max(0, spentPeriod - spentOnDay);
    final remaining = remainingDays(period, day);
    return PoolStats(
      rolls: rolls,
      periodBudgetMinor: budget,
      spentPeriodMinor: spentPeriod,
      spentBeforeMinor: spentBefore,
      spentOnDayMinor: spentOnDay,
      remainingDays: remaining,
      todayAllowanceMinor: remaining > 0 ? todayAllowance(budget, spentBefore, remaining) : 0,
    );
  }

  /// SMB `resolvePoolReservedMinor`.
  static int reserved({
    required int amountMinor,
    required bool daily,
    required bool rolls,
    required DayRange period,
    required int spentPeriodMinor,
    required int spentOnDayMinor,
    required int remainingDaysInclusive,
    required bool includeReferenceDay,
  }) {
    final amount = max(0, amountMinor);
    if (!rolls && daily) {
      return remainingDaysInclusive <= 0 || amount <= 0 ? 0 : amount * remainingDaysInclusive;
    }
    final budget = periodBudget(amountMinor, daily, period);
    final int spentPeriod = max(0, spentPeriodMinor), spentOnDay = max(0, spentOnDayMinor);
    final int spentBefore = max(0, spentPeriod - spentOnDay);
    final int remaining = max(0, remainingDaysInclusive);
    if (remaining <= 0) return 0;
    final allowance = todayAllowance(budget, spentBefore, remaining);
    final int pot = max(0, budget - spentBefore);
    return includeReferenceDay ? pot : max(0, pot - allowance);
  }
}

class DayMetrics {
  const DayMetrics(this.plannedMinor, this.spentOnDayMinor);
  final int plannedMinor, spentOnDayMinor;
  int get remainMinor => plannedMinor - spentOnDayMinor;
}

extension Budgets on LedgerBook {
  List<BudgetItem> budgetItemsOf(String ledgerId, String periodKey) =>
      budgetItems.where((i) => i.ledgerId == ledgerId && i.periodKey == periodKey).toList();
  List<BudgetPool> budgetPoolsOf(String ledgerId, String periodKey) =>
      budgetPools.where((p) => p.ledgerId == ledgerId && p.periodKey == periodKey).toList();

  /// Creates or replaces an item. One item per category per period.
  void saveBudgetItem(BudgetItem item) {
    if (ledger(item.ledgerId) == null) throw CoreError('找不到帳本');
    if (!categories.any(
      (c) => c.id == item.categoryId && c.ledgerId == item.ledgerId && c.kind == CategoryKind.expense,
    )) {
      throw CoreError('找不到支出分類');
    }
    if (item.amountMinor <= 0) throw CoreError('預算金額必須大於 0');
    if (item.amountMinor > LedgerBook.maxAmountMinor) throw CoreError('金額超過上限');
    if (item.isDaily && item.activeValues.isEmpty) throw CoreError('請選擇日均的日期');
    if (budgetPoolsOf(item.ledgerId, item.periodKey).any((p) => p.categoryIds.contains(item.categoryId))) {
      throw CoreError('這個分類已在共享額度池');
    }
    if (budgetItemsOf(item.ledgerId, item.periodKey).any((i) => i.id != item.id && i.categoryId == item.categoryId)) {
      throw CoreError('這個分類本期已經有預算');
    }
    final at = budgetItems.indexWhere((i) => i.id == item.id);
    if (at >= 0) {
      budgetItems[at] = item;
    } else {
      budgetItems.add(item);
    }
  }

  /// The same new item in several periods, all or nothing.
  void saveBudgetItemRange(BudgetItem item, List<String> alsoIn) => atomic((b) {
    b.saveBudgetItem(item);
    for (final key in alsoIn) {
      if (key == item.periodKey) continue;
      try {
        b.saveBudgetItem(
          BudgetItem(
            id: newId(),
            ledgerId: item.ledgerId,
            periodKey: key,
            categoryId: item.categoryId,
            amountMinor: item.amountMinor,
            isDaily: item.isDaily,
            ruleUnit: item.ruleUnit,
            ruleValues: item.ruleValues.toList(),
          ),
        );
      } on CoreError catch (e) {
        throw CoreError('$key：${e.message}');
      }
    }
  });

  /// Keys of the periods after the one containing [day].
  static List<String> periodKeysAfter(CivilDate day, int count, int? payDay) {
    final keys = <String>[];
    var cursor = day;
    while (keys.length < count) {
      cursor = PayCycle.containing(cursor, payDay).range.end.addDays(1);
      keys.add(LedgerBook.periodKeyFor(cursor, payDay));
    }
    return keys;
  }

  void deleteBudgetItem(String id) => budgetItems.removeWhere((i) => i.id == id);

  bool hasBudget(String ledgerId, String periodKey) =>
      budgetItemsOf(ledgerId, periodKey).isNotEmpty || budgetPoolsOf(ledgerId, periodKey).isNotEmpty;

  /// Copies a period's budget into an empty one. Returns how many items and pools were copied.
  int copyBudget(String ledgerId, String source, String target) {
    if (source == target || !hasBudget(ledgerId, source) || hasBudget(ledgerId, target)) return 0;
    budgetSaveRules.removeWhere((r) => r.ledgerId == ledgerId && r.periodKey == target);
    final deleted = {
      for (final c in categories)
        if (c.deleted == true) c.id,
    };
    final sources = budgetItemsOf(ledgerId, source);
    final copies = [
      for (final i in sources)
        if (!deleted.contains(i.categoryId))
          BudgetItem(
            id: newId(),
            ledgerId: ledgerId,
            periodKey: target,
            categoryId: i.categoryId,
            amountMinor: i.amountMinor,
            isDaily: i.isDaily,
            ruleUnit: i.ruleUnit,
            ruleValues: i.ruleValues.toList(),
          ),
    ];
    budgetItems.addAll(copies);
    final saveRules = budgetSaveRules.where((r) => r.ledgerId == ledgerId && r.periodKey == source).toList();
    void follow(BudgetSaveRule rule, String ref) {
      try {
        saveBudgetSaveRule(
          BudgetSaveRule(
            ledgerId: ledgerId,
            periodKey: target,
            scope: rule.scope,
            refId: ref,
            sourceAccountId: rule.sourceAccountId,
            targetAccountId: rule.targetAccountId,
          ),
        );
      } on CoreError {
        // The account no longer fits: the copy goes without automatic saving.
      }
    }

    // Automatic saving follows the copied budgets; pool rules follow once the pools have ids.
    for (final rule in saveRules.where((r) => r.scope != SaveScope.pool)) {
      var ref = '';
      if (rule.scope == SaveScope.item) {
        final category = sources.where((i) => i.id == rule.refId).firstOrNull?.categoryId;
        final copy = copies.where((i) => i.categoryId == category).firstOrNull;
        if (copy == null) continue;
        ref = copy.id;
      }
      follow(rule, ref);
    }
    final taken = <String>{
      ...budgetItemsOf(ledgerId, target).map((i) => i.categoryId),
      ...budgetPoolsOf(ledgerId, target).expand((p) => p.categoryIds),
    };
    final pools = <BudgetPool>[];
    for (final p in budgetPoolsOf(ledgerId, source)) {
      if (p.categoryIds.any(taken.contains)) continue;
      final ids = p.categoryIds.where((c) => !deleted.contains(c)).toList();
      if (ids.isEmpty) continue;
      taken.addAll(ids);
      pools.add(
        BudgetPool(
          id: newId(),
          ledgerId: ledgerId,
          periodKey: target,
          name: p.name,
          amountMinor: p.amountMinor,
          isDaily: p.isDaily,
          categoryIds: ids,
          rolls: p.rolls,
          children: p.children
              ?.where((c) => !deleted.contains(c.categoryId))
              .map((c) => PoolChild.fromJson(c.toJson()))
              .toList(),
        ),
      );
    }
    budgetPools.addAll(pools);
    for (final rule in saveRules.where((r) => r.scope == SaveScope.pool)) {
      final name = budgetPoolsOf(ledgerId, source).where((p) => p.id == rule.refId).firstOrNull?.name;
      final copy = pools.where((p) => p.name == name).firstOrNull;
      if (copy != null) follow(rule, copy.id);
    }
    return copies.length + pools.length;
  }

  /// Spent = expenses flagged for the budget, as positive amounts, per category.
  Map<String, int> _budgetSpent(String ledgerId, DayRange range) {
    final spent = <String, int>{};
    for (final t in netTransactions) {
      if (t.ledgerId == ledgerId &&
          t.kind == TransactionKind.expense &&
          t.includeInBudget != false &&
          range.contains(t.dayKey)) {
        spent[t.categoryId] = satAdd(spent[t.categoryId] ?? 0, satNeg(t.baseMinor));
      }
    }
    return spent;
  }

  PoolStats poolStats(BudgetPool pool, DayRange range, CivilDate day) {
    final ids = pool.categoryIds.toSet();
    final dayKey = day.toString();
    var period = 0, onDay = 0;
    for (final t in netTransactions) {
      if (t.ledgerId != pool.ledgerId ||
          t.kind != TransactionKind.expense ||
          t.includeInBudget == false ||
          !ids.contains(t.categoryId) ||
          !range.contains(t.dayKey)) {
        continue;
      }
      final spent = satNeg(t.baseMinor);
      period = satAdd(period, spent);
      if (t.dayKey == dayKey) onDay = satAdd(onDay, spent);
    }
    return SharedPool.stats(
      amountMinor: pool.amountMinor,
      daily: pool.isDaily,
      rolls: pool.rolls != false,
      period: range,
      spentPeriodMinor: period,
      spentOnDayMinor: onDay,
      day: day,
    );
  }

  /// Spending of each pooled category, largest first, and the entries behind it.
  ({List<({String id, int spentMinor})> categories, List<Transaction> entries}) poolDetail(
    BudgetPool pool,
    DayRange range,
  ) {
    final ids = pool.categoryIds.toSet();
    final entries =
        netTransactions
            .where(
              (t) =>
                  t.ledgerId == pool.ledgerId &&
                  t.kind == TransactionKind.expense &&
                  t.includeInBudget != false &&
                  ids.contains(t.categoryId) &&
                  range.contains(t.dayKey),
            )
            .toList()
          ..sort((a, b) => b.dayKey.compareTo(a.dayKey));
    final sums = <String, int>{};
    for (final t in entries) {
      sums[t.categoryId] = satAdd(sums[t.categoryId] ?? 0, satNeg(t.baseMinor));
    }
    final rows = [for (final id in pool.categoryIds) (id: id, spentMinor: sums[id] ?? 0)]
      ..sort((a, b) {
        final c = b.spentMinor.compareTo(a.spentMinor);
        return c != 0 ? c : a.id.compareTo(b.id);
      });
    return (categories: rows, entries: entries);
  }

  BudgetOverview budgetOverview(String ledgerId, String periodKey, DayRange range) {
    final spent = _budgetSpent(ledgerId, range);
    final rows = [
      for (final i in budgetItemsOf(ledgerId, periodKey))
        BudgetRow(i, i.resolvedMinor(range), spent[i.categoryId] ?? 0),
    ];
    var budget = rows.fold(0, (a, r) => satAdd(a, r.budgetMinor));
    var used = rows.fold(0, (a, r) => satAdd(a, r.spentMinor));
    for (final p in budgetPoolsOf(ledgerId, periodKey)) {
      final s = poolStats(p, range, range.start);
      budget = satAdd(budget, s.periodBudgetMinor);
      used = satAdd(used, s.spentPeriodMinor);
    }
    return BudgetOverview(rows, budget, used);
  }

  /// What daily budgets and rolling pools still hold back.
  int reservedMinor(String ledgerId, String periodKey, DayRange range, CivilDate day, {required bool includeDay}) {
    if (day > range.end) return 0;
    final from = includeDay ? day : day.addDays(1);
    final first = from > range.start ? from : range.start;
    var total = 0;
    if (first <= range.end) {
      for (final i in budgetItemsOf(ledgerId, periodKey).where((i) => i.isDaily)) {
        total = satAdd(total, i.resolvedMinor(DayRange(first, range.end)));
      }
    }
    final remaining = SharedPool.remainingDays(range, day);
    for (final p in budgetPoolsOf(ledgerId, periodKey).where((p) => p.isDaily || p.rolls != false)) {
      final s = poolStats(p, range, day);
      total = satAdd(
        total,
        SharedPool.reserved(
          amountMinor: p.amountMinor,
          daily: p.isDaily,
          rolls: p.rolls != false,
          period: range,
          spentPeriodMinor: s.spentPeriodMinor,
          spentOnDayMinor: s.spentOnDayMinor,
          remainingDaysInclusive: remaining,
          includeReferenceDay: includeDay,
        ),
      );
    }
    return total;
  }

  /// "當日可用": daily-average items active on [day]; only their categories count.
  DayMetrics dailyBudget(String ledgerId, String periodKey, CivilDate day) {
    final spent = _budgetSpent(ledgerId, DayRange(day, day));
    final active = <String>{};
    var planned = 0;
    for (final i in budgetItemsOf(ledgerId, periodKey).where((i) => i.isActiveOn(day))) {
      active.add(i.categoryId);
      planned += max(0, i.amountMinor);
    }
    return DayMetrics(planned, active.fold(0, (a, c) => a + (spent[c] ?? 0)));
  }

  void saveBudgetPool(BudgetPool pool) {
    pool.name = LedgerBook.cleanName(pool.name);
    if (pool.amountMinor <= 0) throw CoreError('預算金額必須大於 0');
    if (pool.amountMinor > LedgerBook.maxAmountMinor) throw CoreError('金額超過上限');
    final expense = {for (final c in categoriesOf(pool.ledgerId, CategoryKind.expense)) c.id};
    if (pool.categoryIds.isEmpty || !pool.categoryIds.every(expense.contains)) throw CoreError('請選擇支出分類');
    final taken = <String>{
      ...budgetPoolsOf(pool.ledgerId, pool.periodKey).where((p) => p.id != pool.id).expand((p) => p.categoryIds),
      ...budgetItemsOf(pool.ledgerId, pool.periodKey).map((i) => i.categoryId),
    };
    if (pool.categoryIds.any(taken.contains)) throw CoreError('有分類本期已經有預算');
    pool.children = pool.children?.where((c) => c.amountMinor > 0 && pool.categoryIds.contains(c.categoryId)).toList();
    final at = budgetPools.indexWhere((p) => p.id == pool.id);
    if (at >= 0) {
      budgetPools[at] = pool;
    } else {
      budgetPools.add(pool);
    }
  }

  void deleteBudgetPool(String id) => budgetPools.removeWhere((p) => p.id == id);

  // ---- add-on items

  void saveAddon(String ledgerId, String name, {String? id, int amountMinor = 0, bool isMinus = false}) {
    if (amountMinor < 0 || amountMinor > LedgerBook.maxAmountMinor) throw CoreError('金額必須大於 0');
    final clean = LedgerBook.cleanName(name);
    final addonId = id ?? newId();
    addons.removeWhere((a) => a.id == addonId);
    addons.add(AddonTemplate(id: addonId, ledgerId: ledgerId, name: clean, amountMinor: amountMinor, isMinus: isMinus));
  }

  void deleteAddon(String id) => addons.removeWhere((a) => a.id == id);

  // ---- saving what a budget did not spend

  void saveBudgetSaveRule(BudgetSaveRule rule) {
    final jarIds = {for (final j in jars) j.id};
    final own = {
      for (final a in accountsOf(rule.ledgerId))
        if (a.currencyCode == LedgerBook.baseCurrency) a.id,
    };
    if (!own.contains(rule.sourceAccountId) || !own.contains(rule.targetAccountId)) throw CoreError('請選擇新台幣帳戶');
    if (rule.sourceAccountId == rule.targetAccountId) throw CoreError('轉出與轉入帳戶不可相同');
    if (!jarIds.contains(rule.targetAccountId)) throw CoreError('轉入帳戶必須是存錢筒');
    if (jarIds.contains(rule.sourceAccountId)) throw CoreError('存錢罐不可作為轉出帳戶');
    final at = budgetSaveRules.indexWhere((r) => r.id == rule.id);
    if (at >= 0) {
      rule.done = budgetSaveRules[at].done;
      rule.moved = budgetSaveRules[at].moved;
      budgetSaveRules[at] = rule;
    } else {
      budgetSaveRules.add(rule);
    }
  }

  void deleteBudgetSaveRule(String id) => budgetSaveRules.removeWhere((r) => r.id == id);

  int _spentIn(String ledgerId, Set<String> ids, DayRange range) => netTransactions.fold(0, (total, t) {
    if (t.ledgerId != ledgerId ||
        t.kind != TransactionKind.expense ||
        t.includeInBudget == false ||
        !ids.contains(t.categoryId) ||
        !range.contains(t.dayKey)) {
      return total;
    }
    return satAdd(total, satNeg(t.baseMinor));
  });

  /// What is left to move for each unsettled key of a rule.
  List<(String, CivilDate, int)> _unsettled(BudgetSaveRule rule, CivilDate today) {
    final range = rangeOfPeriodKey(rule.periodKey);
    if (range == null) return const [];
    final from = CivilDate.tryParse(rule.fromDay);
    bool wanted(String key, CivilDate day) =>
        day < today &&
        (from == null || day >= from) &&
        (!rule.done.contains(key) || (budgetSaveFollowsChanges && rule.moved?[key] != null));
    int left(int budget, Iterable<String> ids, DayRange span) =>
        max(0, satAdd(budget, satNeg(_spentIn(rule.ledgerId, ids.toSet(), span))));

    final pools = budgetPoolsOf(rule.ledgerId, rule.periodKey);
    final items = budgetItemsOf(rule.ledgerId, rule.periodKey);
    final all = [...items, for (final p in pools) ...(p.children ?? const <PoolChild>[]).map((c) => c.item(p))];
    final item = all.where((i) => i.id == rule.refId).firstOrNull;

    if (rule.scope == SaveScope.item && item != null && item.isDaily) {
      return [
        for (var day = range.start; day <= range.end; day = day.addDays(1))
          if (item.isActiveOn(day) && wanted(day.toString(), day))
            (day.toString(), day, left(item.amountMinor, [item.categoryId], DayRange(day, day))),
      ];
    }
    if (!wanted(rule.periodKey, range.end)) return const [];
    final int amount;
    switch (rule.scope) {
      case SaveScope.item:
        if (item == null) return const [];
        amount = left(item.resolvedMinor(range), [item.categoryId], range);
      case SaveScope.pool:
        final pool = pools.where((p) => p.id == rule.refId).firstOrNull;
        if (pool == null) return const [];
        amount = left(poolStats(pool, range, range.end).periodBudgetMinor, pool.categoryIds, range);
      case SaveScope.total:
        // SMB adds up the category items only, and skips what has its own rule.
        final ruled = {
          for (final r in budgetSaveRules)
            if (r.scope != SaveScope.total) r.refId,
        };
        final inRuledPool = {
          for (final p in pools)
            if (ruled.contains(p.id)) ...p.categoryIds,
        };
        amount = items
            .where((i) => !ruled.contains(i.id) && !inRuledPool.contains(i.categoryId))
            .fold(0, (a, i) => satAdd(a, left(i.resolvedMinor(range), [i.categoryId], range)));
    }
    return [(rule.periodKey, range.end, amount)];
  }

  /// Makes the transfers that are due. A source without enough money is retried later.
  int runBudgetSave(CivilDate today) {
    var created = 0;
    for (final rule in budgetSaveRules) {
      final source = account(rule.sourceAccountId);
      if (source == null || account(rule.targetAccountId) == null) continue;
      for (final (key, day, amount) in _unsettled(rule, today)) {
        final before = rule.moved?[key] ?? 0;
        final settled = rule.done.contains(key);
        final change = settled ? amount - before : amount;
        if (change != 0) {
          // A negative change takes the difference back out of the jar.
          final from = change > 0 ? source.id : rule.targetAccountId;
          final to = change > 0 ? rule.targetAccountId : source.id;
          final value = change.abs();
          if (account(from)?.accountKind != AccountKind.credit && (balance(from) ?? 0) < value) break;
          final prefix = 'bsave-${rule.id}-$key';
          var id = prefix + (settled ? '-$before-$amount' : '');
          // Only the latest transfer being this one means it is already made.
          final made = transactions.where((t) => t.id == prefix || t.id.startsWith('$prefix-')).toList();
          final latest = made.isNotEmpty && (made.last.id == id || made.last.id.startsWith('$id#'));
          if (!latest && made.any((t) => t.id == id)) id += '#${made.length}';
          if (!latest) {
            try {
              saveTransaction(
                id: id,
                ledgerId: rule.ledgerId,
                kind: TransactionKind.transfer,
                accountId: from,
                peerAccountId: to,
                amountMajor: value / 100,
                dayKey: day.toString(),
                extras: TransactionExtras(note: '預算結餘 $key'),
              );
            } on CoreError {
              break;
            }
            created++;
          }
        }
        (rule.moved ??= {})[key] = amount;
        if (!settled) rule.done.add(key);
      }
    }
    return created;
  }
}
