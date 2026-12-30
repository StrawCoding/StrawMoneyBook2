// Every expected value was produced by running SMB v1.7.8's JavaScript (tools/export-golden.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:strawmoneybook2/core/ledger_book.dart';

List<Map<String, dynamic>> load(String name) =>
    (jsonDecode(File('test/fixtures/$name').readAsStringSync()) as List).cast<Map<String, dynamic>>();

/// Mirrors JS `Number(x)` for the shapes in the fixtures.
double? jsNumber(Object? v) {
  if (v is num) return v.toDouble();
  if (v is bool) return v ? 1 : 0;
  if (v is String) return v.trim().isEmpty ? 0 : double.tryParse(v.trim());
  return null;
}

/// Compares `{"ok": value}` or `{"error": message}`.
String? check(Object? expected, Object? Function() run) {
  final e = expected as Map<String, dynamic>;
  try {
    final actual = run();
    if (e.containsKey('error')) return 'expected error «${e['error']}» got $actual';
    final ok = e['ok'];
    if (ok is Map) {
      final m = actual as Map;
      return ok.entries.every((x) => m[x.key] == x.value) ? null : 'expected $ok got $m';
    }
    return ok == actual ? null : 'expected $ok got $actual';
  } on CoreError catch (err) {
    return e['error'] == err.message ? null : 'expected $expected got error «${err.message}»';
  }
}

void report(List<String> bad, int total) {
  expect(total, greaterThan(0));
  expect(bad.take(20).toList(), isEmpty, reason: '${bad.length}/$total mismatches');
}

void main() {
  test('money primitives', () {
    final cases = load('golden-money.json');
    final bad = <String>[];
    for (final c in cases) {
      final v = jsNumber(c['input']);
      final m = check(c['expected'], () {
        return switch (c['fn']) {
          'normalizeMinor' => Minor.normalize(v),
          'absoluteMinor' => Minor.absolute(v),
          'negateMinor' => Minor.negate(v),
          'assertNonNegativeMinor' => Minor.assertNonNegative(v),
          'assertPositiveMinor' => Minor.assertPositive(v),
          'assertNonZeroMinor' => Minor.assertNonZero(v),
          _ => 'unknown',
        };
      });
      if (m != null) bad.add('${c['fn']}(${c['input']}) $m');
    }
    report(bad, cases.length);
  });

  test('amount expressions', () {
    final cases = load('golden-expression.json');
    final bad = <String>[];
    for (final c in cases) {
      if (c['input'] is String) {
        final actual = AmountExpression.evaluate(c['input']);
        if (actual != c['expected']) bad.add('${c['input']}: expected ${c['expected']} got $actual');
      } else if (c['normalizeInput'] is String) {
        final actual = AmountExpression.normalizeSource(c['normalizeInput']);
        if (actual != c['expectedNormalized']) bad.add('normalize ${c['normalizeInput']} got $actual');
      }
    }
    report(bad, cases.length);
  });

  test('posting signs and transfer legs', () {
    final cases = load('golden-posting.json');
    final bad = <String>[];
    for (final c in cases) {
      final fn = c['fn'];
      final m = check(c['expected'], () {
        if (fn == 'toTransferLegAmounts') {
          final i = c['input'] as Map<String, dynamic>;
          final legs = TransferLegs.make(
            jsNumber(i['amountMinor']),
            sourceExtraMinor: jsNumber(i['sourceExtraMinor']),
            toAmountMinor: jsNumber(i['toAmountMinor']),
          );
          return {
            'amountMinor': legs.amountMinor,
            'sourceExtraMinor': legs.sourceExtraMinor,
            'outAmountMinor': legs.outAmountMinor,
            'toAmountMinor': legs.toAmountMinor,
          };
        }
        final amount = jsNumber(c['amountMinor']);
        return fn == 'toSignedIncomeExpenseMinor'
            ? Posting.signedIncomeExpense(c['type'], amount)
            : Posting.signedManualUpdate(c['type'], amount);
      });
      if (m != null) bad.add('$c $m');
    }
    report(bad, cases.length);
  });

  test('pay cycle and calendar periods', () {
    final bad = <String>[];
    final cases = load('golden-paycycle.json');
    for (final c in cases) {
      final p = PayCycle.period(CivilDate.tryParse(c['dateKey'])!, (c['payDay'] as num).toInt());
      if (p.startDate != c['startDate'] ||
          p.endDate != c['endDate'] ||
          p.nextPayDate != c['nextPayDate'] ||
          p.key != c['key'] ||
          p.label != c['label']) {
        bad.add('${c['dateKey']} ${c['payDay']}: ${p.startDate}..${p.endDate}');
      }
    }
    report(bad, cases.length);
    for (final c in load('golden-calendar.json')) {
      final parts = (c['monthKey'] as String).split('-');
      final p = PayCycle.calendarMonth(int.parse(parts[0]), int.parse(parts[1]));
      expect([p.key, p.startDate, p.endDate], [c['key'], c['startDate'], c['endDate']]);
    }
  });

  test('credit periods, due dates and remaining', () {
    final bad = <String>[];
    final periods = load('golden-credit-period.json');
    for (final c in periods) {
      final p = CreditPeriod.period(CivilDate.tryParse(c['postedDay'])!, (c['closeDay'] as num).toInt());
      if ('${p.start}' != c['start'] ||
          '${p.endExclusive}' != c['endExclusive'] ||
          '${p.closeDay}' != c['closeDayDate']) {
        bad.add('$c got ${p.start} ${p.endExclusive}');
      }
    }
    report(bad, periods.length);
    for (final c in load('golden-credit-due.json')) {
      switch (c['fn']) {
        case 'computeDueOn':
          expect(
            '${CreditPeriod.dueDate(CivilDate.tryParse(c['closeDate'])!, (c['dueDay'] as num).toInt())}',
            c['expected'],
          );
        case 'computeRemainingMinor':
          final i = c['input'] as Map<String, dynamic>;
          expect(
            CreditPeriod.remainingMinor(
              i['closingBalanceMinor'],
              i['paidMinor'],
              openLiability: i['openLiabilityMinor'],
              isOpen: i['status'] == 'open',
            ),
            c['expected'],
          );
        case 'normalizeCloseDay' || 'normalizeDueDay':
          final raw = (c['input'] is num) ? (c['input'] as num).round() : null;
          expect(CreditPeriod.normalizeDay(raw, c['fn'] == 'normalizeCloseDay' ? 25 : 15), c['expected'], reason: '$c');
      }
    }
  });

  test('daily average rules', () {
    final bad = <String>[];
    var total = 0;
    for (final c in load('golden-daily-rules.json')) {
      final values = [for (final v in c['values'] as List) v == null ? 0.0 : jsNumber(v) ?? double.nan];
      final unit = c['unit'] as String?;
      final rule = normalizeDayValues(unit, values);
      if (unit == 'weekday' || unit == 'monthday') {
        final expected = (c['normalizedValues'] as List).cast<num>().map((e) => e.toInt()).toList();
        if ('$rule' != '$expected') bad.add('$unit normalize $expected got $rule');
      }
      (c['activeByDay'] as Map<String, dynamic>).forEach((day, active) {
        total++;
        if (dayRuleActive(unit, rule, CivilDate.tryParse(day)!) != active) bad.add('$unit $rule $day');
      });
    }
    report(bad, total);
  });

  DayRange period(String label) => switch (label) {
    'cal-2027-02' => PayCycle.calendarMonth(2027, 2).range,
    'cal-2028-02' => PayCycle.calendarMonth(2028, 2).range,
    'pay-2027-02' => PayCycle.period(const CivilDate(2027, 3, 1), 25).range,
    'pay-2027-12' => PayCycle.period(const CivilDate(2027, 12, 31), 25).range,
    _ => throw StateError(label),
  };
  (int, bool, bool) container(String label) => switch (label) {
    'monthly-roll' => (10000, false, true),
    'monthly-save' => (10000, false, false),
    'daily-roll' => (1000, true, true),
    'daily-save' => (1000, true, false),
    'legacy-save-flag' => (10000, false, false),
    _ => throw StateError(label),
  };
  int i(Object? v) => (v as num).toInt();

  test('shared pool stats and reserved amounts', () {
    final bad = <String>[];
    final cases = load('golden-pool-stats.json');
    for (final c in cases) {
      final (amount, daily, rolls) = container(c['clabel']);
      final s = SharedPool.stats(
        amountMinor: amount,
        daily: daily,
        rolls: rolls,
        period: period(c['plabel']),
        spentPeriodMinor: i(c['spentPeriodMinor']),
        spentOnDayMinor: i(c['spentOnDayMinor']),
        day: CivilDate.tryParse(c['dayKey'])!,
      );
      final actual = [
        s.periodBudgetMinor,
        s.spentBeforeMinor,
        s.remainingDays,
        s.todayAllowanceMinor,
        s.todayRemainMinor,
        s.periodRemainMinor,
        s.isOver,
        s.isPeriodOver,
        s.rolls ? 'roll' : 'save',
      ];
      final expected = [
        for (final k in [
          'periodBudgetMinor',
          'spentBeforeMinor',
          'remainingDays',
          'todayAllowanceMinor',
          'todayRemainMinor',
          'periodRemainMinor',
          'isOver',
          'isPeriodOver',
          'surplusMode',
        ])
          c[k],
      ];
      if ('$actual' != '$expected') bad.add('${c['clabel']} ${c['dayKey']}: $expected got $actual');
    }
    report(bad, cases.length);
    final reserved = load('golden-pool-reserved.json');
    for (final c in reserved) {
      final (amount, daily, rolls) = container(c['clabel']);
      final actual = SharedPool.reserved(
        amountMinor: amount,
        daily: daily,
        rolls: rolls,
        period: period(c['plabel']),
        spentPeriodMinor: i(c['spentPeriodMinor']),
        spentOnDayMinor: i(c['spentOnDayMinor']),
        remainingDaysInclusive: i(c['remainingDaysInclusive']),
        includeReferenceDay: c['includeReferenceDay'],
      );
      expect(actual, c['reservedMinor'], reason: '$c');
    }
  });

  test('loan posting signs', () {
    final bad = <String>[];
    final cases = load('golden-loan.json');
    var total = 0;
    for (final c in cases) {
      if (c['fn'] == 'shouldBlockLoanOverpayment') continue; // enforced in repayLoan, covered by ledger tests
      total++;
      final isLend = c['direction'] == 'lend';
      final v = (c['amountMinor'] as num);
      final m = check(c['expected'], () {
        return c['fn'] == 'toLoanOpenPrincipalMinor'
            ? LoanPolicy.openPrincipal(isLend, v)
            : LoanPolicy.repaymentPrincipal(isLend, v);
      });
      if (m != null) bad.add('$c $m');
    }
    report(bad, total);
  });

  test('subscription schedule', () {
    CivilDate d(String s) => CivilDate.tryParse(s)!;
    final bad = <String>[];
    final chain = load('golden-subscription-chain.json');
    for (final c in chain) {
      var cur = d(c['base']);
      for (final expected in c['steps'] as List) {
        cur = SubscriptionSchedule.addInterval(
          cur,
          i(c['value']),
          c['unit'] ?? '',
          chargeDay: (c['chargeDay'] as num?)?.toInt(),
        );
        if ('$cur' != expected) {
          bad.add('$c got $cur');
          break;
        }
      }
    }
    report(bad, chain.length);
    for (final c in load('golden-subscription-schedule.json')) {
      final chargeDay = (c['chargeDay'] as num?)?.toInt();
      // SMB drifts for a month-end start with no charge day; SMB2 intentionally does not.
      if (chargeDay == null && d(c['startDate']).day > 28) continue;
      final now = d(c['now'] ?? '2027-12-01');
      final rule = Recurrence(startDay: c['startDate'], chargeDay: chargeDay, paused: c['paused'] ?? false);
      expect([for (final x in rule.due(now, limit: 10000)) '$x'], c['list'], reason: '$c');
      if (c['next'] != null && !rule.paused) expect('${rule.next(now)}', c['next'], reason: '$c');
    }
    for (final c in load('golden-subscription-chargeday.json')) {
      final input = c['input'];
      expect(
        SubscriptionSchedule.normalizeChargeDay(input is num ? input : null, d('2027-02-10')),
        c['expected'],
        reason: '$c',
      );
    }
    final anchored = Recurrence(startDay: '2027-01-31');
    expect(
      [for (final x in anchored.due(d('2027-06-30'))) '$x'],
      ['2027-01-31', '2027-02-28', '2027-03-31', '2027-04-30', '2027-05-31', '2027-06-30'],
    );
    expect('${anchored.next(d('2027-06-30'))}', '2027-07-31');
  });
}
