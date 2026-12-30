part of '../ledger_book.dart';

/// Home period filter: all / year / month (or pay cycle) / day.
enum HomeFilterMode { all, year, month, day }

class HomeDayGroup {
  const HomeDayGroup(this.dayKey, this.items, this.incomeMinor, this.expenseMinor);
  final String dayKey;
  final List<Transaction> items;
  final int incomeMinor, expenseMinor;
}

abstract final class HomeFeed {
  static const _everything = DayRange(CivilDate(1, 1, 1), CivilDate(9999, 12, 31));

  /// [anchor] is any day inside the wanted period.
  static DayRange range(HomeFilterMode mode, CivilDate anchor, int? payDay) => switch (mode) {
        HomeFilterMode.all => _everything,
        HomeFilterMode.year => DayRange(CivilDate(anchor.year, 1, 1), CivilDate(anchor.year, 12, 31)),
        HomeFilterMode.day => DayRange(anchor, anchor),
        HomeFilterMode.month => PayCycle.containing(anchor, payDay).range,
      };

  /// Anchor for the previous (-1) or next (+1) period.
  static CivilDate step(HomeFilterMode mode, CivilDate anchor, int? payDay, int direction) {
    switch (mode) {
      case HomeFilterMode.all:
        return anchor;
      case HomeFilterMode.year:
        final y = anchor.year + direction;
        return CivilDate(y, anchor.month, min(anchor.day, CivilDate.daysIn(y, anchor.month)));
      case HomeFilterMode.day:
        return anchor.addDays(direction);
      case HomeFilterMode.month:
        final current = range(HomeFilterMode.month, anchor, payDay);
        return direction < 0 ? current.start.addDays(-1) : current.end.addDays(1);
    }
  }

  static String title(HomeFilterMode mode, CivilDate anchor, int? payDay) {
    switch (mode) {
      case HomeFilterMode.all:
        return '全部交易';
      case HomeFilterMode.year:
        return '${anchor.year} 年';
      case HomeFilterMode.day:
        return anchor.toString();
      case HomeFilterMode.month:
        if (payDay == null) return '${anchor.year} 年 ${anchor.month} 月';
        final r = range(mode, anchor, payDay);
        return '${r.start}–${r.end}';
    }
  }

  /// Groups rows already sorted newest first.
  static List<HomeDayGroup> groups(List<Transaction> rows, LedgerBook book, {bool countingAll = false}) {
    final byDay = <String, List<Transaction>>{};
    for (final t in rows) {
      (byDay[t.dayKey] ??= []).add(t);
    }
    final net = {for (final t in book.netTransactions) t.id: t};
    return [
      for (final MapEntry(key: day, value: items) in byDay.entries)
        _group(day, items, LedgerBook.totals(items.map((t) => net[t.id] ?? t), countingAll: countingAll))
    ];
  }

  static HomeDayGroup _group(String day, List<Transaction> items, PeriodSummary s) =>
      HomeDayGroup(day, items, s.incomeMinor, s.expenseMinor);
}

/// Cells of a Sunday-first month grid; null is a blank cell.
List<CivilDate?> calendarCells(int year, int month) {
  final lead = CivilDate(year, month, 1).weekday % 7;
  final cells = <CivilDate?>[
    ...List<CivilDate?>.filled(lead, null),
    for (var d = 1; d <= CivilDate.daysIn(year, month); d++) CivilDate(year, month, d),
  ];
  while (cells.length % 7 != 0) {
    cells.add(null);
  }
  return cells;
}

/// Analysis rows made from add-ons carry this prefix instead of a category id.
const addonSharePrefix = 'addon:';

class CategoryShare {
  const CategoryShare(this.categoryId, this.amountMinor, this.count, this.ratio);
  final String categoryId;
  final int amountMinor, count;
  final double ratio;
}

class Breakdown {
  const Breakdown(this.total, this.shares);
  final int total;
  final List<CategoryShare> shares;
}

extension Analysis on LedgerBook {
  /// Entries with refunds taken off the amount they refund.
  List<Transaction> get netTransactions {
    final refunded = <String, int>{};
    for (final t in transactions) {
      final source = t.refundSourceId;
      if (source != null) refunded[source] = satAdd(refunded[source] ?? 0, satAbs(t.amountMinor));
    }
    if (refunded.isEmpty) return transactions;
    return [
      for (final t in transactions)
        if (refunded[t.id] case final back?)
          (t.copy()..amountMinor = (t.amountMinor < 0 ? -1 : 1) * max(0, satAbs(t.amountMinor) - back))
        else
          t
    ];
  }

  /// Income and expense totals of the given entries, as the home page shows them.
  PeriodSummary homeTotals(List<Transaction> rows) {
    final ids = {for (final t in rows) t.id};
    return LedgerBook.totals(netTransactions.where((t) => ids.contains(t.id)));
  }

  /// Case-insensitive match on note, category, account names or amount.
  List<Transaction> search(String ledgerId, String keyword, {CivilDate? from, CivilDate? to}) {
    final needle = keyword.trim().toLowerCase();
    final range = DayRange(from ?? const CivilDate(1, 1, 1), to ?? const CivilDate(9999, 12, 31));
    final categoryNames = {for (final c in categories) c.id: c.name};
    final accountNames = {for (final a in accounts) a.id: a.name};
    return transactionsIn(ledgerId, range).where((t) {
      if (needle.isEmpty) return true;
      final m = satAbs(t.amountMinor);
      final amount = m % 100 == 0 ? '${m ~/ 100}' : '${m ~/ 100}.${(m % 100).toString().padLeft(2, '0')}';
      return [
        t.note,
        categoryNames[t.categoryId] ?? '',
        accountNames[t.accountId] ?? '',
        accountNames[t.peerAccountId] ?? '',
        amount
      ].any((f) => f.toLowerCase().contains(needle));
    }).toList();
  }

  Iterable<Transaction> _analysed(String ledgerId, CategoryKind kind, DayRange range) => netTransactions.where((t) =>
      t.ledgerId == ledgerId &&
      t.kind.name == kind.name &&
      t.includeInAnalysis != false &&
      range.contains(t.dayKey));

  /// Analysis by category, largest first; surcharges are listed on their own.
  Breakdown breakdown(String ledgerId, CategoryKind kind, DayRange range) {
    final sums = <String, (int, int)>{};
    var total = 0;
    void add(String key, int value) {
      final old = sums[key] ?? (0, 0);
      sums[key] = (satAdd(old.$1, value), old.$2 + 1);
    }

    for (final t in _analysed(ledgerId, kind, range)) {
      final magnitude = satAbs(t.baseMinor);
      // Fully refunded entries disappear.
      if (magnitude <= 0) continue;
      final plus = [
        for (final p in AddonNote.items(t.note))
          if (p.minor > 0) (label: p.label, minor: (p.minor * (t.rate ?? 1)).round())
      ];
      final extra = plus.fold(0, (a, p) => satAdd(a, p.minor));
      var left = magnitude;
      for (final p in plus) {
        final value = extra <= magnitude ? p.minor : min(left, (p.minor / extra * magnitude).round());
        if (value <= 0) continue;
        add(addonSharePrefix + p.label, value);
        left -= value;
      }
      if (left > 0) add(t.categoryId, left);
      total = satAdd(total, magnitude);
    }
    return _shares(sums, total);
  }

  /// Expense or income per account; `categoryId` of each share holds the account id.
  Breakdown accountBreakdown(String ledgerId, CategoryKind kind, DayRange range) {
    final sums = <String, (int, int)>{};
    var total = 0;
    for (final t in _analysed(ledgerId, kind, range)) {
      final magnitude = satAbs(t.baseMinor);
      final old = sums[t.accountId] ?? (0, 0);
      sums[t.accountId] = (satAdd(old.$1, magnitude), old.$2 + 1);
      total = satAdd(total, magnitude);
    }
    return _shares(sums, total);
  }

  Breakdown _shares(Map<String, (int, int)> sums, int total) {
    final shares = [
      for (final e in sums.entries)
        CategoryShare(e.key, e.value.$1, e.value.$2, total > 0 ? e.value.$1 / total : 0)
    ]..sort((a, b) {
        final c = b.amountMinor.compareTo(a.amountMinor);
        return c != 0 ? c : a.categoryId.compareTo(b.categoryId);
      });
    return Breakdown(total, shares);
  }
}
