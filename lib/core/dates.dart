/// Timezone-free calendar math: budget periods, credit statements, repeat rules.
library;

import 'dart:math';

class CivilDate implements Comparable<CivilDate> {
  const CivilDate(this.year, this.month, this.day);
  final int year, month, day;

  static final _shape = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  /// Strict "YYYY-MM-DD"; null when the day does not exist.
  static CivilDate? tryParse(String? key) {
    final m = key == null ? null : _shape.firstMatch(key);
    if (m == null || m.end != key!.length) return null;
    final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
    if (mo < 1 || mo > 12 || d < 1 || d > daysIn(y, mo)) return null;
    return CivilDate(y, mo, d);
  }

  static CivilDate fromDateTime(DateTime d) => CivilDate(d.year, d.month, d.day);
  DateTime toDateTime() => DateTime(year, month, day);

  static bool isLeap(int y) => (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;
  static int daysIn(int y, int m) =>
      const [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][m - 1] + (m == 2 && isLeap(y) ? 1 : 0);

  /// Days since 1970-01-01.
  int get dayNumber => DateTime.utc(year, month, day).millisecondsSinceEpoch ~/ 86400000;

  static CivilDate fromDayNumber(int n) => fromDateTime(DateTime.fromMillisecondsSinceEpoch(n * 86400000, isUtc: true));

  CivilDate addDays(int days) => fromDayNumber(dayNumber + days);

  /// 1 = Monday ... 7 = Sunday.
  int get weekday => DateTime.utc(year, month, day).weekday;

  @override
  int compareTo(CivilDate o) => year != o.year
      ? year - o.year
      : month != o.month
      ? month - o.month
      : day - o.day;
  bool operator <(CivilDate o) => compareTo(o) < 0;
  bool operator <=(CivilDate o) => compareTo(o) <= 0;
  bool operator >(CivilDate o) => compareTo(o) > 0;
  bool operator >=(CivilDate o) => compareTo(o) >= 0;
  @override
  bool operator ==(Object other) => other is CivilDate && compareTo(other) == 0;
  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => '$year-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
}

class YearMonth {
  const YearMonth(this.year, this.month);
  final int year, month;
  YearMonth shifted(int offset) {
    final i = year * 12 + (month - 1) + offset;
    return YearMonth(i ~/ 12, i % 12 + 1);
  }
}

/// Inclusive day range.
class DayRange {
  const DayRange(this.start, this.end);
  final CivilDate start, end;
  bool contains(String dayKey) {
    final d = CivilDate.tryParse(dayKey);
    return d != null && d >= start && d <= end;
  }

  int get days => max(1, end.dayNumber - start.dayNumber + 1);
}

class BudgetPeriod {
  const BudgetPeriod(this.startDate, this.endDate, this.key, this.label, this.nextPayDate);
  final String startDate, endDate, key, label;
  final String? nextPayDate;
  DayRange get range => DayRange(CivilDate.tryParse(startDate)!, CivilDate.tryParse(endDate)!);
}

/// Calendar month and pay cycle (SMB `budget-period.js`).
abstract final class PayCycle {
  static int startDay(int year, int month, int payDay) => min(min(31, max(1, payDay)), CivilDate.daysIn(year, month));

  static BudgetPeriod period(CivilDate date, int payDay) {
    final here = YearMonth(date.year, date.month);
    final startMonth = date.day >= startDay(date.year, date.month, payDay) ? here : here.shifted(-1);
    final next = startMonth.shifted(1);
    String key(YearMonth ym) => CivilDate(ym.year, ym.month, startDay(ym.year, ym.month, payDay)).toString();
    final start = key(startMonth);
    final nextStart = key(next);
    final end = CivilDate.tryParse(nextStart)!.addDays(-1).toString();
    return BudgetPeriod(start, end, 'pay:$start:$end', '$start~$end', nextStart);
  }

  static BudgetPeriod calendarMonth(int year, int month) {
    final key = '$year-${month.toString().padLeft(2, '0')}';
    return BudgetPeriod('$key-01', '$key-${CivilDate.daysIn(year, month)}', key, key, null);
  }

  /// The period containing [day] for a ledger's pay day (null = calendar month).
  static BudgetPeriod containing(CivilDate day, int? payDay) =>
      payDay == null ? calendarMonth(day.year, day.month) : period(day, payDay);
}

class CreditStatementPeriod {
  const CreditStatementPeriod(this.start, this.endExclusive, this.closeDay);
  final CivilDate start, endExclusive, closeDay;
}

/// Credit statement math (SMB `utils/credit-period.js`): the close day belongs to the period it ends.
abstract final class CreditPeriod {
  static int clampDay(int year, int month, int day) => min(max(1, min(31, day)), CivilDate.daysIn(year, month));

  static CivilDate _close(YearMonth ym, int closeDay) =>
      CivilDate(ym.year, ym.month, clampDay(ym.year, ym.month, closeDay));

  static CreditStatementPeriod period(CivilDate posted, int closeDay) {
    var month = YearMonth(posted.year, posted.month);
    if (posted > _close(month, closeDay)) month = month.shifted(1);
    final close = _close(month, closeDay);
    final start = _close(month.shifted(-1), closeDay).addDays(1);
    return CreditStatementPeriod(start, close.addDays(1), close);
  }

  static CivilDate dueDate(CivilDate closeDate, int paymentDueDay) {
    final m = YearMonth(closeDate.year, closeDate.month).shifted(1);
    return CivilDate(m.year, m.month, clampDay(m.year, m.month, paymentDueDay));
  }

  static int remainingMinor(int closingBalance, int paid, {int openLiability = 0, bool isOpen = false}) =>
      max(0, (isOpen ? openLiability : closingBalance) - paid);

  static int normalizeDay(int? value, int fallback) => value != null && value >= 1 && value <= 31 ? value : fallback;
}

/// "day", "month" or "year"; anything else counts as months (SMB).
String normalizeUnit(String? raw) {
  final t = (raw ?? '').trim().toLowerCase();
  return t == 'year' || t == 'day' ? t : 'month';
}

/// Subscription charge dates (SMB `utils/subscription-schedule.js`), anchored to the start day.
abstract final class SubscriptionSchedule {
  static int normalizeChargeDay(num? value, CivilDate fallback) {
    if (value == null || !value.isFinite) return fallback.day;
    final v = value.truncate();
    return v >= 1 && v <= 31 ? v : fallback.day;
  }

  /// One step from [base]. Exactly SMB's `addSubscriptionInterval` when [anchorDay] is null.
  static CivilDate addInterval(CivilDate base, int value, String unit, {int? chargeDay, int? anchorDay}) {
    final step = max(1, value);
    int clamp(int d, int top) => min(max(1, d), top);
    switch (normalizeUnit(unit)) {
      case 'year':
        final y = base.year + step;
        return CivilDate(y, base.month, clamp(anchorDay ?? base.day, CivilDate.daysIn(y, base.month)));
      case 'day':
        return base.addDays(step);
      default:
        final m = YearMonth(base.year, base.month).shifted(step);
        final explicit = chargeDay != null && chargeDay >= 1 && chargeDay <= 31 ? chargeDay : null;
        final wanted = normalizeChargeDay(explicit ?? anchorDay, base);
        return CivilDate(m.year, m.month, clamp(wanted, CivilDate.daysIn(m.year, m.month)));
    }
  }
}

/// Days a daily-average budget item is active. [unit] is "weekday", "monthday" or anything else (never).
List<int> normalizeDayValues(String? unit, List<num> values) {
  final top = unit == 'weekday'
      ? 7
      : unit == 'monthday'
      ? 31
      : 0;
  final kept = <int>{};
  for (final v in values) {
    if (v.isFinite && v.truncate() >= 1 && v.truncate() <= top) kept.add(v.truncate());
  }
  return kept.toList()..sort();
}

bool dayRuleActive(String? unit, List<int> values, CivilDate day) => switch (unit) {
  'weekday' => values.contains(day.weekday),
  'monthday' => values.contains(day.day),
  _ => false,
};
