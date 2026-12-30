part of '../ledger_book.dart';

void _skip(Recurrence rule, CivilDate day) {
  final done = CivilDate.tryParse(rule.doneThrough);
  if (done != null && done >= day) return;
  rule.doneThrough = day.toString();
}

extension RecurrenceSchedule on Recurrence {
  CivilDate _step(CivilDate from, CivilDate start) =>
      SubscriptionSchedule.addInterval(from, max(1, intervalValue), unit, chargeDay: chargeDay, anchorDay: start.day);

  /// Unhandled occurrences up to [today], oldest first; at most [limit] per run.
  List<CivilDate> due(CivilDate today, {int limit = 400}) {
    final start = CivilDate.tryParse(startDay);
    if (start == null || paused) return [];
    final done = CivilDate.tryParse(doneThrough);
    final out = <CivilDate>[];
    for (var d = start; d <= today && out.length < limit; d = _step(d, start)) {
      if (done == null || d > done) out.add(d);
    }
    return out;
  }

  /// First occurrence strictly after [today].
  CivilDate? next(CivilDate today) {
    final start = CivilDate.tryParse(startDay);
    if (start == null || paused) return null;
    var d = start;
    while (d <= today) {
      d = _step(d, start);
    }
    return d;
  }
}

class CardStatus {
  const CardStatus({
    required this.debtMinor,
    this.availableMinor,
    this.utilization,
    this.statementCloseDay,
    this.statementBalanceMinor = 0,
    this.remainingMinor = 0,
    this.dueDay,
    this.isOverdue = false,
  });
  final int debtMinor;
  final int? availableMinor;
  final double? utilization;

  /// Last closed statement, when the card has a close day.
  final CivilDate? statementCloseDay;
  final int statementBalanceMinor, remainingMinor;
  final CivilDate? dueDay;
  final bool isOverdue;
}

/// One billing period of a credit card.
class CardStatement {
  const CardStatement(
    this.start,
    this.closeDay,
    this.dueDay,
    this.chargedMinor,
    this.remainingMinor,
    this.isOpen,
    this.transactionIds,
  );
  final CivilDate start, closeDay;
  final CivilDate? dueDay;

  /// [chargedMinor] is what the period added to the debt; [remainingMinor] is still unpaid.
  final int chargedMinor, remainingMinor;
  final bool isOpen;
  final List<String> transactionIds;
  bool isOverdue(CivilDate today) => !isOpen && remainingMinor > 0 && dueDay != null && today > dueDay!;
}

extension Recurring on LedgerBook {
  void _validateAmount(int amount) {
    if (amount <= 0) throw CoreError('金額必須大於 0');
    if (amount > LedgerBook.maxAmountMinor) throw CoreError('金額超過上限');
  }

  void _validateRule(Recurrence rule) {
    final start = CivilDate.tryParse(rule.startDay);
    if (start == null || start.year < 2000) throw CoreError('日期格式錯誤：${rule.startDay}');
    if (rule.intervalValue < 1 || rule.intervalValue > 999) throw CoreError('週期必須介於 1 到 999');
  }

  void saveSubscription(Subscription sub) {
    sub.name = LedgerBook.cleanName(sub.name);
    if (!accounts.any((a) => a.id == sub.accountId && a.ledgerId == sub.ledgerId)) throw CoreError('找不到帳戶');
    if (!categories.any(
      (c) => c.id == sub.categoryId && c.ledgerId == sub.ledgerId && c.kind == CategoryKind.expense,
    )) {
      throw CoreError('找不到支出分類');
    }
    _validateAmount(sub.amountMinor);
    _validateRule(sub.rule);
    final i = subscriptions.indexWhere((s) => s.id == sub.id);
    if (i >= 0) {
      subscriptions[i] = sub;
    } else {
      subscriptions.add(sub);
    }
  }

  void deleteSubscription(String id) => subscriptions.removeWhere((s) => s.id == id);

  /// Creates the jar account when needed and stores its goal and auto-save rule.
  void saveJar(SavingsJar jar, String name, {bool? includeInAssets}) {
    if (jar.targetMinor != null) _validateAmount(jar.targetMinor!);
    final rule = jar.autoRule;
    if (rule != null) {
      final source = jar.autoSourceAccountId;
      if (source == null || source == jar.id || !accounts.any((a) => a.id == source && a.ledgerId == jar.ledgerId)) {
        throw CoreError('找不到轉出帳戶');
      }
      if (jars.any((j) => j.id == source)) throw CoreError('自動存錢來源帳戶不可為存錢罐');
      final currency = account(jar.id)?.currencyCode ?? LedgerBook.baseCurrency;
      if (account(source)?.currencyCode != currency) throw CoreError('自動存錢來源帳戶需與存錢罐幣別相同');
      _validateAmount(jar.autoAmountMinor ?? 0);
      _validateRule(rule);
    }
    final old = account(jar.id);
    final profile = old != null ? AccountProfile.of(old) : AccountProfile(name: name, group: '存錢筒');
    profile.name = name;
    // A new jar stays out of total assets unless asked otherwise.
    profile.includeInAssets = includeInAssets ?? (old == null ? false : profile.includeInAssets);
    saveAccount(jar.ledgerId, profile, id: jar.id);
    final i = jars.indexWhere((j) => j.id == jar.id);
    if (i >= 0) {
      jars[i] = jar;
    } else {
      jars.add(jar);
    }
  }

  /// Records every subscription charge and automatic deposit that is due. Safe to call repeatedly.
  int runDue(CivilDate today) {
    var created = 0;
    for (final sub in subscriptions) {
      // An archived account is not charged, and those days are not made up later.
      if (accounts.any((a) => a.id == sub.accountId && a.archived == true)) {
        _skip(sub.rule, today);
        continue;
      }
      for (final date in sub.rule.due(today)) {
        final id = 'sub-${sub.id}-$date';
        if (transaction(id) == null) {
          // A missing account or category stops this subscription; it is retried next time.
          try {
            saveTransaction(
              id: id,
              ledgerId: sub.ledgerId,
              kind: TransactionKind.expense,
              accountId: sub.accountId,
              categoryId: sub.categoryId,
              amountMajor: sub.amountMinor / 100,
              dayKey: date.toString(),
              extras: TransactionExtras(note: '訂閱扣款：${sub.name}${sub.note.isEmpty ? '' : '\n${sub.note}'}'),
            );
          } on CoreError {
            break;
          }
          created++;
        }
        sub.rule.doneThrough = date.toString();
      }
    }
    for (final jar in jars) {
      final rule = jar.autoRule, source = jar.autoSourceAccountId, amount = jar.autoAmountMinor;
      if (rule == null || source == null || amount == null || account(jar.id)?.isArchived != false) continue;
      for (final date in rule.due(today)) {
        final id = 'jar-${jar.id}-$date';
        if (transaction(id) == null) {
          try {
            saveTransaction(
              id: id,
              ledgerId: jar.ledgerId,
              kind: TransactionKind.transfer,
              accountId: source,
              peerAccountId: jar.id,
              amountMajor: amount / 100,
              dayKey: date.toString(),
              extras: const TransactionExtras(note: '自動存錢'),
            );
          } on CoreError {
            break;
          }
          created++;
        }
        rule.doneThrough = date.toString();
      }
    }
    created += runBudgetSave(today);
    return created + settleDueTrades(today);
  }

  // ---- credit cards

  /// Statement view of a credit account. A negative balance is debt.
  CardStatus? cardStatus(String accountId, CivilDate today) {
    final a = account(accountId);
    final balanceNow = balance(accountId);
    if (a == null || a.accountKind != AccountKind.credit || balanceNow == null) return null;
    final debt = max(0, satNeg(balanceNow));
    final limit = a.creditLimitMinor;
    CivilDate? close, due;
    var statement = 0, remaining = 0;
    if (a.closeDay case final closeDay?) {
      final lastClose = CreditPeriod.period(today, closeDay).start.addDays(-1);
      close = lastClose;
      var atClose = a.openingMinor, paid = 0;
      for (final row in history(accountId)) {
        final day = CivilDate.tryParse(row.transaction.dayKey);
        if (day == null) continue;
        if (day <= lastClose) {
          atClose = satAdd(atClose, row.changeMinor);
        } else if (day <= today && row.changeMinor > 0 && row.transaction.refundSourceId == null) {
          paid = satAdd(paid, row.changeMinor);
        }
      }
      statement = max(0, satNeg(atClose));
      remaining = CreditPeriod.remainingMinor(statement, paid);
      if (a.dueDay != null) due = CreditPeriod.dueDate(lastClose, a.dueDay!);
    }
    return CardStatus(
      debtMinor: debt,
      availableMinor: limit == null ? null : max(0, limit - min(debt, limit)),
      utilization: limit != null && limit > 0 ? debt / limit : null,
      statementCloseDay: close,
      statementBalanceMinor: statement,
      remainingMinor: remaining,
      dueDay: due,
      isOverdue: remaining > 0 && due != null && today > due,
    );
  }

  /// A repayment aimed at a chosen statement.
  void repayCard(String accountId, String from, int amountMinor, String dayKey, String statementClose) {
    final card = accounts.where((a) => a.id == accountId && a.accountKind == AccountKind.credit).firstOrNull;
    if (card == null) throw CoreError('找不到信用卡');
    final id = newId();
    saveTransaction(
      id: id,
      ledgerId: card.ledgerId,
      kind: TransactionKind.transfer,
      accountId: from,
      peerAccountId: accountId,
      amountMajor: amountMinor / 100,
      dayKey: dayKey,
    );
    transaction(id)!.statementClose = statementClose;
  }

  /// Newest first. Empty when the card has no close day.
  List<CardStatement> cardStatements(String accountId, CivilDate today) {
    final a = account(accountId);
    final closeDay = a?.closeDay;
    if (a == null || a.accountKind != AccountKind.credit || closeDay == null) return [];

    final charged = <String, int>{}, refunded = <String, int>{}, aimed = <String, int>{};
    final ids = <String, List<String>>{};
    final starts = <String, CivilDate>{}, closes = <String, CivilDate>{};
    var paid = max(0, a.openingMinor);
    CivilDate? first;
    for (final row in history(accountId)) {
      final day = CivilDate.tryParse(row.transaction.dayKey);
      if (day == null || day > today) continue;
      final period = CreditPeriod.period(day, closeDay);
      final key = period.closeDay.toString();
      closes[key] = period.closeDay;
      starts[key] = period.start;
      (ids[key] ??= []).add(row.transaction.id);
      final target = row.transaction.statementClose;
      if (row.changeMinor < 0) {
        charged[key] = satAdd(charged[key] ?? 0, satNeg(row.changeMinor));
      } else if (row.transaction.refundSourceId != null) {
        refunded[key] = satAdd(refunded[key] ?? 0, row.changeMinor);
      } else if (target != null) {
        aimed[target] = satAdd(aimed[target] ?? 0, row.changeMinor);
      } else {
        paid = satAdd(paid, row.changeMinor);
      }
      if (first == null || period.closeDay < first) first = period.closeDay;
    }
    // Debt the card started with belongs to the oldest period.
    final opening = max(0, satNeg(a.openingMinor));
    if (opening > 0) {
      final period = CreditPeriod.period(today, closeDay);
      final close = first ?? period.closeDay;
      final key = close.toString();
      closes[key] = close;
      starts[key] ??= period.start;
      charged[key] = satAdd(charged[key] ?? 0, opening);
    }
    // A refund bigger than its period's charges is credit towards the others.
    refunded.forEach((key, back) {
      final used = min(back, charged[key] ?? 0);
      charged[key] = (charged[key] ?? 0) - used;
      paid = satAdd(paid, back - used);
    });
    // Money aimed at a statement beyond what it owes joins the general pot.
    for (final key in aimed.keys.toList()) {
      final used = min(aimed[key]!, charged[key] ?? 0);
      paid = satAdd(paid, aimed[key]! - used);
      aimed[key] = used;
    }
    final openClose = CreditPeriod.period(today, closeDay).closeDay;
    final out = <CardStatement>[];
    for (final key in starts.keys.toList()..sort()) {
      final close = closes[key]!;
      final amount = charged[key] ?? 0;
      final direct = aimed[key] ?? 0;
      final general = min(amount - direct, paid);
      paid -= general;
      out.add(
        CardStatement(
          starts[key]!,
          close,
          a.dueDay == null ? null : CreditPeriod.dueDate(close, a.dueDay!),
          amount,
          amount - direct - general,
          close == openClose,
          ids[key] ?? const [],
        ),
      );
    }
    return out.reversed.toList();
  }
}
