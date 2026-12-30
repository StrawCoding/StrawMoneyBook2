/// Stored entities. JSON keys and "omit when null" match the Swift `Codable` files written by
/// StrawMB 0.x, so an existing ledger file loads unchanged.
library;

import 'money.dart';

typedef Json = Map<String, dynamic>;

int? _int(Object? v) => (v as num?)?.toInt();
double? _double(Object? v) => (v as num?)?.toDouble();
List<String>? _strings(Object? v) => (v as List?)?.cast<String>().toList();
Map<String, int>? _intMap(Object? v) =>
    (v as Map?)?.map((k, x) => MapEntry(k as String, (x as num).toInt()));
List<T>? _list<T>(Object? v, T Function(Json) f) => (v as List?)?.map((e) => f(e as Json)).toList();

/// Drops null values, as Swift's `encodeIfPresent` does.
Json _compact(Json j) => j..removeWhere((_, v) => v == null);

enum CategoryKind { expense, income }

enum TransactionKind {
  expense,
  income,
  transfer,

  /// Cash movement from loans, claims or securities: neither income nor expense.
  adjust;

  bool get isFlow => this == expense || this == income;
}

enum AccountKind { cash, credit }

enum DayRuleUnit { weekday, monthday }

DayRuleUnit? _unit(Object? v) => v == null ? null : DayRuleUnit.values.byName(v as String);

class Ledger {
  Ledger({required this.id, required this.name, this.payDay, this.accountGroupOrder});
  final String id;
  String name;

  /// null = calendar month; 1...31 = pay cycle starting that day.
  int? payDay;
  List<String>? accountGroupOrder;

  factory Ledger.fromJson(Json j) => Ledger(
      id: j['id'], name: j['name'], payDay: _int(j['payDay']), accountGroupOrder: _strings(j['accountGroupOrder']));
  Json toJson() => _compact({
        'id': id,
        'name': name,
        'payDay': payDay,
        'accountGroupOrder': accountGroupOrder?.toList(),
      });
}

class Account {
  Account({
    required this.id,
    required this.ledgerId,
    required this.name,
    this.openingMinor = 0,
    this.kind,
    this.group,
    this.includeInAssets,
    this.includeInGroupStatistics,
    this.creditLimitMinor,
    this.closeDay,
    this.dueDay,
    this.archived,
    this.deleted,
    this.currency,
    this.icon,
  });
  final String id, ledgerId;
  String name;
  int openingMinor;
  AccountKind? kind;
  String? group;
  bool? includeInAssets, includeInGroupStatistics;
  int? creditLimitMinor, closeDay, dueDay;
  bool? archived, deleted;

  /// ISO code; null means TWD.
  String? currency;

  /// SMB Font Awesome name (older builds: SF Symbol name).
  String? icon;

  AccountKind get accountKind => kind ?? AccountKind.cash;
  bool get isArchived => archived ?? false;
  bool get countsInAssets => includeInAssets ?? true;
  bool get countsInGroup => includeInGroupStatistics ?? true;
  String get currencyCode => currency ?? 'TWD';

  factory Account.fromJson(Json j) => Account(
        id: j['id'],
        ledgerId: j['ledgerId'],
        name: j['name'],
        openingMinor: _int(j['openingMinor'])!,
        kind: j['kind'] == null ? null : AccountKind.values.byName(j['kind']),
        group: j['group'],
        includeInAssets: j['includeInAssets'],
        includeInGroupStatistics: j['includeInGroupStatistics'],
        creditLimitMinor: _int(j['creditLimitMinor']),
        closeDay: _int(j['closeDay']),
        dueDay: _int(j['dueDay']),
        archived: j['archived'],
        deleted: j['deleted'],
        currency: j['currency'],
        icon: j['icon'],
      );
  Json toJson() => _compact({
        'id': id,
        'ledgerId': ledgerId,
        'name': name,
        'openingMinor': openingMinor,
        'kind': kind?.name,
        'group': group,
        'includeInAssets': includeInAssets,
        'includeInGroupStatistics': includeInGroupStatistics,
        'creditLimitMinor': creditLimitMinor,
        'closeDay': closeDay,
        'dueDay': dueDay,
        'archived': archived,
        'deleted': deleted,
        'currency': currency,
        'icon': icon,
      });
}

class LedgerCategory {
  LedgerCategory({
    required this.id,
    required this.ledgerId,
    required this.name,
    required this.kind,
    this.icon,
    this.group,
    this.archived,
    this.defaultReimbursable,
    this.defaultInBudget,
    this.defaultInAnalysis,
    this.deleted,
  });
  final String id, ledgerId;
  String name;
  CategoryKind kind;
  String? icon, group;
  bool? archived, defaultReimbursable, defaultInBudget, defaultInAnalysis, deleted;
  bool get isArchived => archived ?? false;

  factory LedgerCategory.fromJson(Json j) => LedgerCategory(
        id: j['id'],
        ledgerId: j['ledgerId'],
        name: j['name'],
        kind: CategoryKind.values.byName(j['kind']),
        icon: j['icon'],
        group: j['group'],
        archived: j['archived'],
        defaultReimbursable: j['defaultReimbursable'],
        defaultInBudget: j['defaultInBudget'],
        defaultInAnalysis: j['defaultInAnalysis'],
        deleted: j['deleted'],
      );
  Json toJson() => _compact({
        'id': id,
        'ledgerId': ledgerId,
        'name': name,
        'kind': kind.name,
        'icon': icon,
        'group': group,
        'archived': archived,
        'defaultReimbursable': defaultReimbursable,
        'defaultInBudget': defaultInBudget,
        'defaultInAnalysis': defaultInAnalysis,
        'deleted': deleted,
      });
}

class Transaction {
  Transaction({
    required this.id,
    required this.ledgerId,
    required this.accountId,
    this.categoryId = '',
    required this.kind,
    required this.amountMinor,
    required this.dayKey,
    this.note = '',
    this.time,
    this.peerAccountId,
    this.includeInBudget,
    this.includeInAnalysis,
    this.isReimbursable,
    this.rate,
    this.peerAmountMinor,
    this.refundOf,
    this.statementClose,
  });
  final String id, ledgerId;
  String accountId;

  /// Empty for transfers.
  String categoryId;
  TransactionKind kind;

  /// Signed: expense < 0, income > 0. Transfers store the moved amount, > 0.
  int amountMinor;
  String dayKey;
  String note;
  String? time, peerAccountId;
  bool? includeInBudget, includeInAnalysis, isReimbursable;

  /// TWD per unit of the account's currency when recorded; null for TWD.
  double? rate;
  int? peerAmountMinor;
  String? refundOf, statementClose;

  /// Refunds made by older builds only say so in their id.
  String? get refundSourceId => refundOf ?? (id.startsWith('refund-') ? id.substring(7) : null);

  /// Loan entries stay out of income and expense totals.
  bool get isLoanEntry => id.startsWith('loan-') || id.startsWith('pay-') || id.startsWith('int-');

  /// Amount in TWD at the recorded rate.
  int get baseMinor {
    final r = rate;
    if (r == null) return amountMinor;
    final v = amountMinor * r;
    return v.isFinite && v.abs() < 9.0e18 ? jsRound(v).toInt() : amountMinor;
  }

  Transaction copy() => Transaction.fromJson(toJson());

  factory Transaction.fromJson(Json j) => Transaction(
        id: j['id'],
        ledgerId: j['ledgerId'],
        accountId: j['accountId'],
        categoryId: j['categoryId'],
        kind: TransactionKind.values.byName(j['kind']),
        amountMinor: _int(j['amountMinor'])!,
        dayKey: j['dayKey'],
        note: j['note'],
        time: j['time'],
        peerAccountId: j['peerAccountId'],
        includeInBudget: j['includeInBudget'],
        includeInAnalysis: j['includeInAnalysis'],
        isReimbursable: j['isReimbursable'],
        rate: _double(j['rate']),
        peerAmountMinor: _int(j['peerAmountMinor']),
        refundOf: j['refundOf'],
        statementClose: j['statementClose'],
      );
  Json toJson() => _compact({
        'id': id,
        'ledgerId': ledgerId,
        'accountId': accountId,
        'categoryId': categoryId,
        'kind': kind.name,
        'amountMinor': amountMinor,
        'dayKey': dayKey,
        'note': note,
        'time': time,
        'peerAccountId': peerAccountId,
        'includeInBudget': includeInBudget,
        'includeInAnalysis': includeInAnalysis,
        'isReimbursable': isReimbursable,
        'rate': rate,
        'peerAmountMinor': peerAmountMinor,
        'refundOf': refundOf,
        'statementClose': statementClose,
      });
}

/// One category budget inside one period.
class BudgetItem {
  BudgetItem({
    required this.id,
    required this.ledgerId,
    required this.periodKey,
    required this.categoryId,
    required this.amountMinor,
    this.isDaily = false,
    this.ruleUnit,
    List<int>? ruleValues,
  }) : ruleValues = ruleValues ?? [];
  final String id, ledgerId;
  String periodKey, categoryId;

  /// Fixed: the whole period. Daily: per matching day.
  int amountMinor;
  bool isDaily;
  DayRuleUnit? ruleUnit;

  /// weekday: 1 = Monday ... 7 = Sunday. monthday: 1...31.
  List<int> ruleValues;

  factory BudgetItem.fromJson(Json j) => BudgetItem(
        id: j['id'],
        ledgerId: j['ledgerId'],
        periodKey: j['periodKey'],
        categoryId: j['categoryId'],
        amountMinor: _int(j['amountMinor'])!,
        isDaily: j['isDaily'],
        ruleUnit: _unit(j['ruleUnit']),
        ruleValues: (j['ruleValues'] as List).map((e) => (e as num).toInt()).toList(),
      );
  Json toJson() => _compact({
        'id': id,
        'ledgerId': ledgerId,
        'periodKey': periodKey,
        'categoryId': categoryId,
        'amountMinor': amountMinor,
        'isDaily': isDaily,
        'ruleUnit': ruleUnit?.name,
        'ruleValues': ruleValues.toList(),
      });
}

/// A repeat rule shared by subscriptions and savings-jar auto save.
class Recurrence {
  Recurrence({
    required this.startDay,
    this.intervalValue = 1,
    this.unit = 'month',
    this.chargeDay,
    this.paused = false,
    this.doneThrough,
  });
  String startDay;
  int intervalValue;
  String unit;
  int? chargeDay;
  bool paused;

  /// Occurrences up to and including this day have been handled.
  String? doneThrough;

  factory Recurrence.fromJson(Json j) => Recurrence(
        startDay: j['startDay'],
        intervalValue: _int(j['intervalValue'])!,
        unit: j['unit'],
        chargeDay: _int(j['chargeDay']),
        paused: j['paused'],
        doneThrough: j['doneThrough'],
      );
  Json toJson() => _compact({
        'startDay': startDay,
        'intervalValue': intervalValue,
        'unit': unit,
        'chargeDay': chargeDay,
        'paused': paused,
        'doneThrough': doneThrough,
      });
}

class Subscription {
  Subscription({
    required this.id,
    required this.ledgerId,
    required this.name,
    required this.amountMinor,
    required this.accountId,
    required this.categoryId,
    this.note = '',
    required this.rule,
  });
  final String id, ledgerId;
  String name;
  int amountMinor;
  String accountId, categoryId, note;
  Recurrence rule;

  factory Subscription.fromJson(Json j) => Subscription(
        id: j['id'],
        ledgerId: j['ledgerId'],
        name: j['name'],
        amountMinor: _int(j['amountMinor'])!,
        accountId: j['accountId'],
        categoryId: j['categoryId'],
        note: j['note'],
        rule: Recurrence.fromJson(j['rule']),
      );
  Json toJson() => {
        'id': id,
        'ledgerId': ledgerId,
        'name': name,
        'amountMinor': amountMinor,
        'accountId': accountId,
        'categoryId': categoryId,
        'note': note,
        'rule': rule.toJson(),
      };
}

/// An account with a goal and optional automatic deposits; `id` is the account.
class SavingsJar {
  SavingsJar({
    required this.id,
    required this.ledgerId,
    this.targetMinor,
    this.autoSourceAccountId,
    this.autoAmountMinor,
    this.autoRule,
  });
  final String id, ledgerId;
  int? targetMinor;
  String? autoSourceAccountId;
  int? autoAmountMinor;
  Recurrence? autoRule;

  factory SavingsJar.fromJson(Json j) => SavingsJar(
        id: j['id'],
        ledgerId: j['ledgerId'],
        targetMinor: _int(j['targetMinor']),
        autoSourceAccountId: j['autoSourceAccountId'],
        autoAmountMinor: _int(j['autoAmountMinor']),
        autoRule: j['autoRule'] == null ? null : Recurrence.fromJson(j['autoRule']),
      );
  Json toJson() => _compact({
        'id': id,
        'ledgerId': ledgerId,
        'targetMinor': targetMinor,
        'autoSourceAccountId': autoSourceAccountId,
        'autoAmountMinor': autoAmountMinor,
        'autoRule': autoRule?.toJson(),
      });
}

class LoanPayment {
  LoanPayment({
    required this.id,
    required this.dayKey,
    required this.accountId,
    required this.principalMinor,
    required this.interestMinor,
  });
  final String id;
  String dayKey, accountId;
  int principalMinor, interestMinor;
  int get amountMinor => satAdd(principalMinor, interestMinor);

  factory LoanPayment.fromJson(Json j) => LoanPayment(
        id: j['id'],
        dayKey: j['dayKey'],
        accountId: j['accountId'],
        principalMinor: _int(j['principalMinor'])!,
        interestMinor: _int(j['interestMinor'])!,
      );
  Json toJson() => {
        'id': id,
        'dayKey': dayKey,
        'accountId': accountId,
        'principalMinor': principalMinor,
        'interestMinor': interestMinor,
      };
}

enum LoanStatus { active, partial, settled }

class Loan {
  Loan({
    required this.id,
    required this.ledgerId,
    required this.counterparty,
    required this.isLend,
    required this.principalMinor,
    required this.dayKey,
    required this.accountId,
    this.note = '',
    List<LoanPayment>? payments,
    this.presetInterestMinor,
    this.dueDay,
    this.closed,
    this.voided,
  }) : payments = payments ?? [];
  final String id, ledgerId;
  String counterparty;
  bool isLend;
  int principalMinor;
  String dayKey, accountId, note;
  List<LoanPayment> payments;
  int? presetInterestMinor;
  String? dueDay;
  bool? closed, voided;

  int get presetInterest => presetInterestMinor ?? 0;
  int get paidPrincipalMinor => payments.fold(0, (a, p) => satAdd(a, p.principalMinor));
  int get paidInterestMinor => payments.fold(0, (a, p) => satAdd(a, p.interestMinor));
  int get principalRemainingMinor => _max0(principalMinor - paidPrincipalMinor);
  int get remainingMinor => closed == true || voided == true
      ? 0
      : satAdd(principalRemainingMinor, _max0(presetInterest - paidInterestMinor));
  LoanStatus get status => remainingMinor == 0
      ? LoanStatus.settled
      : payments.isEmpty
          ? LoanStatus.active
          : LoanStatus.partial;

  factory Loan.fromJson(Json j) => Loan(
        id: j['id'],
        ledgerId: j['ledgerId'],
        counterparty: j['counterparty'],
        isLend: j['isLend'],
        principalMinor: _int(j['principalMinor'])!,
        dayKey: j['dayKey'],
        accountId: j['accountId'],
        note: j['note'],
        payments: _list(j['payments'], LoanPayment.fromJson),
        presetInterestMinor: _int(j['presetInterestMinor']),
        dueDay: j['dueDay'],
        closed: j['closed'],
        voided: j['voided'],
      );
  Json toJson() => _compact({
        'id': id,
        'ledgerId': ledgerId,
        'counterparty': counterparty,
        'isLend': isLend,
        'principalMinor': principalMinor,
        'dayKey': dayKey,
        'accountId': accountId,
        'note': note,
        'payments': payments.map((e) => e.toJson()).toList(),
        'presetInterestMinor': presetInterestMinor,
        'dueDay': dueDay,
        'closed': closed,
        'voided': voided,
      });
}

int _max0(int v) => v < 0 ? 0 : v;

/// An amount claimed that has no expense entry of its own.
class ClaimLine {
  ClaimLine({
    required this.id,
    required this.title,
    required this.amountMinor,
    this.loanId,
    this.isAdvance,
    this.isIncome,
    this.categoryId,
    this.dayKey,
  });
  final String id;
  String title;
  int amountMinor;
  String? loanId;
  bool? isAdvance, isIncome;
  String? categoryId, dayKey;

  factory ClaimLine.fromJson(Json j) => ClaimLine(
        id: j['id'],
        title: j['title'],
        amountMinor: _int(j['amountMinor'])!,
        loanId: j['loanId'],
        isAdvance: j['isAdvance'],
        isIncome: j['isIncome'],
        categoryId: j['categoryId'],
        dayKey: j['dayKey'],
      );
  Json toJson() => _compact({
        'id': id,
        'title': title,
        'amountMinor': amountMinor,
        'loanId': loanId,
        'isAdvance': isAdvance,
        'isIncome': isIncome,
        'categoryId': categoryId,
        'dayKey': dayKey,
      });
}

/// Money received ahead of a claim.
class Advance {
  Advance({
    required this.id,
    required this.ledgerId,
    required this.accountId,
    required this.amountMinor,
    this.usedMinor = 0,
    required this.dayKey,
    this.note = '',
    this.returnMinor,
  });
  final String id, ledgerId;
  String accountId;
  int amountMinor, usedMinor;
  String dayKey, note;

  /// The part to be paid back, which cannot offset anything.
  int? returnMinor;
  int get availableMinor => _max0(amountMinor - usedMinor - (returnMinor ?? 0));

  factory Advance.fromJson(Json j) => Advance(
        id: j['id'],
        ledgerId: j['ledgerId'],
        accountId: j['accountId'],
        amountMinor: _int(j['amountMinor'])!,
        usedMinor: _int(j['usedMinor'])!,
        dayKey: j['dayKey'],
        note: j['note'],
        returnMinor: _int(j['returnMinor']),
      );
  Json toJson() => _compact({
        'id': id,
        'ledgerId': ledgerId,
        'accountId': accountId,
        'amountMinor': amountMinor,
        'usedMinor': usedMinor,
        'dayKey': dayKey,
        'note': note,
        'returnMinor': returnMinor,
      });
}

class ClaimPayment {
  ClaimPayment({
    required this.id,
    required this.dayKey,
    required this.accountId,
    required this.amountMinor,
    this.advances,
    this.loanPayments,
    this.createdAdvances,
  });
  final String id;
  String dayKey, accountId;
  int amountMinor;

  /// The part paid from advances (advance id → amount).
  Map<String, int>? advances;

  /// Loan repayments (payment id → loan id) this receipt created.
  Map<String, String>? loanPayments;
  List<String>? createdAdvances;

  factory ClaimPayment.fromJson(Json j) => ClaimPayment(
        id: j['id'],
        dayKey: j['dayKey'],
        accountId: j['accountId'],
        amountMinor: _int(j['amountMinor'])!,
        advances: _intMap(j['advances']),
        loanPayments: (j['loanPayments'] as Map?)?.cast<String, String>().map(MapEntry.new),
        createdAdvances: _strings(j['createdAdvances']),
      );
  Json toJson() => _compact({
        'id': id,
        'dayKey': dayKey,
        'accountId': accountId,
        'amountMinor': amountMinor,
        'advances': advances == null ? null : {...advances!},
        'loanPayments': loanPayments == null ? null : {...loanPayments!},
        'createdAdvances': createdAdvances?.toList(),
      });
}

/// 請款單.
class ClaimSheet {
  ClaimSheet({
    required this.id,
    required this.ledgerId,
    required this.title,
    required this.createdDay,
    required this.transactionIds,
    this.paidDay,
    this.paidAccountId,
    this.status,
    this.payments,
    this.lines,
    this.counterparty,
    this.note,
    this.updatedDay,
    this.amounts,
    this.order,
  });
  final String id, ledgerId;
  String title, createdDay;
  List<String> transactionIds;
  String? paidDay, paidAccountId;

  /// draft, submitted, in_review, approved or rejected; "paid" follows from [paidDay].
  String? status;
  List<ClaimPayment>? payments;
  List<ClaimLine>? lines;
  String? counterparty, note, updatedDay;
  Map<String, int>? amounts;
  List<String>? order;

  factory ClaimSheet.fromJson(Json j) => ClaimSheet(
        id: j['id'],
        ledgerId: j['ledgerId'],
        title: j['title'],
        createdDay: j['createdDay'],
        transactionIds: _strings(j['transactionIds'])!,
        paidDay: j['paidDay'],
        paidAccountId: j['paidAccountId'],
        status: j['status'],
        payments: _list(j['payments'], ClaimPayment.fromJson),
        lines: _list(j['lines'], ClaimLine.fromJson),
        counterparty: j['counterparty'],
        note: j['note'],
        updatedDay: j['updatedDay'],
        amounts: _intMap(j['amounts']),
        order: _strings(j['order']),
      );
  Json toJson() => _compact({
        'id': id,
        'ledgerId': ledgerId,
        'title': title,
        'createdDay': createdDay,
        'transactionIds': transactionIds.toList(),
        'paidDay': paidDay,
        'paidAccountId': paidAccountId,
        'status': status,
        'payments': payments?.map((e) => e.toJson()).toList(),
        'lines': lines?.map((e) => e.toJson()).toList(),
        'counterparty': counterparty,
        'note': note,
        'updatedDay': updatedDay,
        'amounts': amounts == null ? null : {...amounts!},
        'order': order?.toList(),
      });
}

/// What happened to one reimbursable expense; `id` is the expense's id.
class Reimbursement {
  Reimbursement({
    required this.id,
    required this.ledgerId,
    this.targetMinor,
    this.settledDay,
    this.accountId,
    this.cashMinor,
    this.advances,
  });
  final String id, ledgerId;
  int? targetMinor;
  String? settledDay, accountId;
  int? cashMinor;
  Map<String, int>? advances;
  bool get settled => settledDay != null;

  factory Reimbursement.fromJson(Json j) => Reimbursement(
        id: j['id'],
        ledgerId: j['ledgerId'],
        targetMinor: _int(j['targetMinor']),
        settledDay: j['settledDay'],
        accountId: j['accountId'],
        cashMinor: _int(j['cashMinor']),
        advances: _intMap(j['advances']),
      );
  Json toJson() => _compact({
        'id': id,
        'ledgerId': ledgerId,
        'targetMinor': targetMinor,
        'settledDay': settledDay,
        'accountId': accountId,
        'cashMinor': cashMinor,
        'advances': advances == null ? null : {...advances!},
      });
}

enum TradeStatus { scheduled, confirmed, cancelled }

class SecurityTrade {
  SecurityTrade({
    required this.id,
    required this.dayKey,
    required this.isBuy,
    required this.quantity,
    required this.priceMajor,
    required this.feeMinor,
    required this.accountId,
    this.isFunds,
    this.principalMinor,
    this.proceedsMinor,
    this.settleDay,
    this.statusRaw,
    this.sourceBuyId,
  });
  final String id;
  String dayKey;
  bool isBuy;

  /// 0 for funds-only rows.
  double quantity, priceMajor;
  int feeMinor;
  String accountId;
  bool? isFunds;
  int? principalMinor, proceedsMinor;
  String? settleDay, statusRaw, sourceBuyId;

  TradeStatus get status =>
      TradeStatus.values.where((s) => s.name == statusRaw).firstOrNull ?? TradeStatus.confirmed;
  bool get fundsOnly => isFunds ?? false;
  int get buyPrincipalMinor {
    final p = principalMinor;
    if (p != null) return p;
    final v = quantity * priceMajor * 100 + feeMinor;
    return v.isFinite && v.abs() < 9.0e18 ? jsRound(v).toInt() : 0;
  }

  factory SecurityTrade.fromJson(Json j) => SecurityTrade(
        id: j['id'],
        dayKey: j['dayKey'],
        isBuy: j['isBuy'],
        quantity: _double(j['quantity'])!,
        priceMajor: _double(j['priceMajor'])!,
        feeMinor: _int(j['feeMinor'])!,
        accountId: j['accountId'],
        isFunds: j['isFunds'],
        principalMinor: _int(j['principalMinor']),
        proceedsMinor: _int(j['proceedsMinor']),
        settleDay: j['settleDay'],
        statusRaw: j['statusRaw'],
        sourceBuyId: j['sourceBuyId'],
      );
  Json toJson() => _compact({
        'id': id,
        'dayKey': dayKey,
        'isBuy': isBuy,
        'quantity': quantity,
        'priceMajor': priceMajor,
        'feeMinor': feeMinor,
        'accountId': accountId,
        'isFunds': isFunds,
        'principalMinor': principalMinor,
        'proceedsMinor': proceedsMinor,
        'settleDay': settleDay,
        'statusRaw': statusRaw,
        'sourceBuyId': sourceBuyId,
      });
}

class Holding {
  Holding({
    required this.id,
    required this.ledgerId,
    required this.symbol,
    required this.name,
    this.priceMajor,
    this.priceDay,
    List<SecurityTrade>? trades,
    this.assetClass,
    this.includeInAssets,
    this.settlementAccountId,
  }) : trades = trades ?? [];
  final String id, ledgerId;
  String symbol, name;

  /// Entered by hand: quotes are not fetched.
  double? priceMajor;
  String? priceDay;
  List<SecurityTrade> trades;
  String? assetClass;
  bool? includeInAssets;
  String? settlementAccountId;
  bool get countsInAssets => includeInAssets ?? true;

  factory Holding.fromJson(Json j) => Holding(
        id: j['id'],
        ledgerId: j['ledgerId'],
        symbol: j['symbol'],
        name: j['name'],
        priceMajor: _double(j['priceMajor']),
        priceDay: j['priceDay'],
        trades: _list(j['trades'], SecurityTrade.fromJson),
        assetClass: j['assetClass'],
        includeInAssets: j['includeInAssets'],
        settlementAccountId: j['settlementAccountId'],
      );
  Json toJson() => _compact({
        'id': id,
        'ledgerId': ledgerId,
        'symbol': symbol,
        'name': name,
        'priceMajor': priceMajor,
        'priceDay': priceDay,
        'trades': trades.map((e) => e.toJson()).toList(),
        'assetClass': assetClass,
        'includeInAssets': includeInAssets,
        'settlementAccountId': settlementAccountId,
      });
}

/// A category's own budget inside a pool.
class PoolChild {
  PoolChild({
    required this.categoryId,
    required this.amountMinor,
    this.isDaily = false,
    this.ruleUnit,
    List<int>? ruleValues,
  }) : ruleValues = ruleValues ?? [];
  String categoryId;
  int amountMinor;
  bool isDaily;
  DayRuleUnit? ruleUnit;
  List<int> ruleValues;

  BudgetItem item(BudgetPool pool) => BudgetItem(
      id: '${pool.id}/$categoryId',
      ledgerId: pool.ledgerId,
      periodKey: pool.periodKey,
      categoryId: categoryId,
      amountMinor: amountMinor,
      isDaily: isDaily,
      ruleUnit: ruleUnit,
      ruleValues: ruleValues.toList());

  factory PoolChild.fromJson(Json j) => PoolChild(
        categoryId: j['categoryId'],
        amountMinor: _int(j['amountMinor'])!,
        isDaily: j['isDaily'],
        ruleUnit: _unit(j['ruleUnit']),
        ruleValues: (j['ruleValues'] as List).map((e) => (e as num).toInt()).toList(),
      );
  Json toJson() => _compact({
        'categoryId': categoryId,
        'amountMinor': amountMinor,
        'isDaily': isDaily,
        'ruleUnit': ruleUnit?.name,
        'ruleValues': ruleValues.toList(),
      });
}

/// Several categories sharing one amount.
class BudgetPool {
  BudgetPool({
    required this.id,
    required this.ledgerId,
    required this.periodKey,
    required this.name,
    required this.amountMinor,
    this.isDaily = false,
    required this.categoryIds,
    this.rolls,
    this.children,
  });
  final String id, ledgerId;
  String periodKey, name;

  /// Whole period, or per day when [isDaily].
  int amountMinor;
  bool isDaily;
  List<String> categoryIds;

  /// null or true rolls what is left back into the pool; false saves it.
  bool? rolls;
  List<PoolChild>? children;

  factory BudgetPool.fromJson(Json j) => BudgetPool(
        id: j['id'],
        ledgerId: j['ledgerId'],
        periodKey: j['periodKey'],
        name: j['name'],
        amountMinor: _int(j['amountMinor'])!,
        isDaily: j['isDaily'],
        categoryIds: _strings(j['categoryIds'])!,
        rolls: j['rolls'],
        children: _list(j['children'], PoolChild.fromJson),
      );
  Json toJson() => _compact({
        'id': id,
        'ledgerId': ledgerId,
        'periodKey': periodKey,
        'name': name,
        'amountMinor': amountMinor,
        'isDaily': isDaily,
        'categoryIds': categoryIds.toList(),
        'rolls': rolls,
        'children': children?.map((e) => e.toJson()).toList(),
      });
}

class AddonTemplate {
  AddonTemplate({required this.id, required this.ledgerId, required this.name, this.amountMinor = 0, this.isMinus});
  final String id, ledgerId;
  String name;

  /// 0 means it is typed when used.
  int amountMinor;
  bool? isMinus;

  factory AddonTemplate.fromJson(Json j) => AddonTemplate(
      id: j['id'],
      ledgerId: j['ledgerId'],
      name: j['name'],
      amountMinor: _int(j['amountMinor'])!,
      isMinus: j['isMinus']);
  Json toJson() =>
      _compact({'id': id, 'ledgerId': ledgerId, 'name': name, 'amountMinor': amountMinor, 'isMinus': isMinus});
}

enum SaveScope { item, pool, total }

/// Move what a budget did not spend from one account to another.
class BudgetSaveRule {
  BudgetSaveRule({
    String? id,
    required this.ledgerId,
    required this.periodKey,
    required this.scope,
    this.refId = '',
    required this.sourceAccountId,
    required this.targetAccountId,
    List<String>? done,
    this.fromDay,
    this.moved,
  })  : id = id ?? '${scope.name}:${scope == SaveScope.total ? '$ledgerId:$periodKey' : refId}',
        done = done ?? [];
  final String id, ledgerId, periodKey;
  final SaveScope scope;

  /// Budget item or pool id; empty for the whole period.
  final String refId;
  String sourceAccountId, targetAccountId;

  /// Keys already settled.
  List<String> done;
  String? fromDay;
  Map<String, int>? moved;

  factory BudgetSaveRule.fromJson(Json j) => BudgetSaveRule(
        id: j['id'],
        ledgerId: j['ledgerId'],
        periodKey: j['periodKey'],
        scope: SaveScope.values.byName(j['scope']),
        refId: j['refId'],
        sourceAccountId: j['sourceAccountId'],
        targetAccountId: j['targetAccountId'],
        done: _strings(j['done']),
        fromDay: j['fromDay'],
        moved: _intMap(j['moved']),
      );
  Json toJson() => _compact({
        'id': id,
        'ledgerId': ledgerId,
        'periodKey': periodKey,
        'scope': scope.name,
        'refId': refId,
        'sourceAccountId': sourceAccountId,
        'targetAccountId': targetAccountId,
        'done': done.toList(),
        'fromDay': fromDay,
        'moved': moved == null ? null : {...moved!},
      });
}

class RuleAddon {
  RuleAddon({required this.name, required this.amountMinor, required this.isMinus});
  String name;
  int amountMinor;
  bool isMinus;
  factory RuleAddon.fromJson(Json j) =>
      RuleAddon(name: j['name'], amountMinor: _int(j['amountMinor'])!, isMinus: j['isMinus']);
  Json toJson() => {'name': name, 'amountMinor': amountMinor, 'isMinus': isMinus};
}

/// Text matching [keyword] fills the other fields of a new entry.
class AutoRule {
  AutoRule({
    required this.id,
    required this.ledgerId,
    required this.keyword,
    this.categoryId = '',
    this.accountId,
    this.type,
    this.peerAccountId,
    this.amountMinor,
    this.note,
    this.reimbursable,
    this.addons,
  });
  final String id, ledgerId;

  /// Plain text, or several joined with 或／or／| (any) and 和／且／and／& (all).
  String keyword;
  String categoryId;
  String? accountId;
  TransactionKind? type;
  String? peerAccountId;
  int? amountMinor;
  String? note;
  bool? reimbursable;
  List<RuleAddon>? addons;

  factory AutoRule.fromJson(Json j) => AutoRule(
        id: j['id'],
        ledgerId: j['ledgerId'],
        keyword: j['keyword'],
        categoryId: j['categoryId'],
        accountId: j['accountId'],
        type: j['type'] == null ? null : TransactionKind.values.byName(j['type']),
        peerAccountId: j['peerAccountId'],
        amountMinor: _int(j['amountMinor']),
        note: j['note'],
        reimbursable: j['reimbursable'],
        addons: _list(j['addons'], RuleAddon.fromJson),
      );
  Json toJson() => _compact({
        'id': id,
        'ledgerId': ledgerId,
        'keyword': keyword,
        'categoryId': categoryId,
        'accountId': accountId,
        'type': type?.name,
        'peerAccountId': peerAccountId,
        'amountMinor': amountMinor,
        'note': note,
        'reimbursable': reimbursable,
        'addons': addons?.map((e) => e.toJson()).toList(),
      });
}

/// Picks the category of an imported bank entry or invoice.
class ImportRule {
  ImportRule({
    required this.id,
    required this.ledgerId,
    this.keyword = '',
    this.minMinor,
    this.maxMinor,
    this.fromTime,
    this.toTime,
    this.weekdays,
    required this.categoryId,
  });
  final String id, ledgerId;
  String keyword;
  int? minMinor, maxMinor;

  /// "HH:mm"; a range may pass midnight.
  String? fromTime, toTime;

  /// 1 = Monday … 7 = Sunday; null or empty means every day.
  List<int>? weekdays;
  String categoryId;

  factory ImportRule.fromJson(Json j) => ImportRule(
        id: j['id'],
        ledgerId: j['ledgerId'],
        keyword: j['keyword'],
        minMinor: _int(j['minMinor']),
        maxMinor: _int(j['maxMinor']),
        fromTime: j['fromTime'],
        toTime: j['toTime'],
        weekdays: (j['weekdays'] as List?)?.map((e) => (e as num).toInt()).toList(),
        categoryId: j['categoryId'],
      );
  Json toJson() => _compact({
        'id': id,
        'ledgerId': ledgerId,
        'keyword': keyword,
        'minMinor': minMinor,
        'maxMinor': maxMinor,
        'fromTime': fromTime,
        'toTime': toTime,
        'weekdays': weekdays?.toList(),
        'categoryId': categoryId,
      });
}

/// One entry booked by bank or invoice sync, so that it can be taken back.
class ImportRecord {
  ImportRecord({
    required this.id,
    required this.ledgerId,
    required this.batch,
    required this.entry,
    this.revoked = false,
    this.pairedWith,
  });
  final String id, ledgerId, batch;
  Transaction entry;
  bool revoked;

  /// On a bank debit: the card top-up transfer that stands for it.
  String? pairedWith;

  factory ImportRecord.fromJson(Json j) => ImportRecord(
        id: j['id'],
        ledgerId: j['ledgerId'],
        batch: j['batch'],
        entry: Transaction.fromJson(j['entry']),
        revoked: j['revoked'],
        pairedWith: j['pairedWith'],
      );
  Json toJson() => _compact({
        'id': id,
        'ledgerId': ledgerId,
        'batch': batch,
        'entry': entry.toJson(),
        'revoked': revoked,
        'pairedWith': pairedWith,
      });
}

/// One line of a bank or stored-value card statement.
class BankRow {
  BankRow({
    required this.id,
    required this.dayKey,
    required this.amountMinor,
    required this.summary,
    this.time,
    this.isCardRecord,
    this.transferFrom,
    this.balance,
  });
  String id;
  final String dayKey;

  /// Signed: money out < 0.
  final int amountMinor;
  final String summary;
  String? time;
  bool? isCardRecord;
  String? transferFrom, balance;

  /// Money put onto a stored-value card: a transfer, not income.
  bool get isTopUp => id.startsWith('card-') && amountMinor > 0 && summary.contains('加值');

  factory BankRow.fromJson(Json j) => BankRow(
        id: j['id'],
        dayKey: j['dayKey'],
        amountMinor: _int(j['amountMinor'])!,
        summary: j['summary'],
        time: j['time'],
        isCardRecord: j['isCardRecord'],
        transferFrom: j['transferFrom'],
        balance: j['balance'],
      );
  Json toJson() => _compact({
        'id': id,
        'dayKey': dayKey,
        'amountMinor': amountMinor,
        'summary': summary,
        'time': time,
        'isCardRecord': isCardRecord,
        'transferFrom': transferFrom,
        'balance': balance,
      });
}

/// A carrier invoice from the government e-invoice platform.
class EInvoice {
  EInvoice({required this.number, required this.amount, required this.dayKey, required this.merchant});
  final String number;

  /// Whole NT dollars.
  final int amount;
  final String dayKey, merchant;

  factory EInvoice.fromJson(Json j) =>
      EInvoice(number: j['number'], amount: _int(j['amount'])!, dayKey: j['dayKey'], merchant: j['merchant']);
  Json toJson() => {'number': number, 'amount': amount, 'dayKey': dayKey, 'merchant': merchant};
}

/// A bank the user added.
class CustomBank {
  CustomBank({required this.id, required this.name, required this.url, List<String>? steps}) : steps = steps ?? [];
  final String id;
  String name, url;

  /// Labels of the links pressed to reach the statement, in order.
  List<String> steps;

  factory CustomBank.fromJson(Json j) =>
      CustomBank(id: j['id'], name: j['name'], url: j['url'], steps: _strings(j['steps']));
  Json toJson() => {'id': id, 'name': name, 'url': url, 'steps': steps.toList()};
}
