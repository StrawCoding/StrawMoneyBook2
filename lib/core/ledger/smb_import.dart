part of '../ledger_book.dart';

typedef _Row = Map<String, dynamic>;

List<_Row> _rowList(Object? v) => v is List
    ? [
        for (final e in v)
          if (e is Map) e.cast<String, dynamic>(),
      ]
    : [];

Object? _tryJson(String text) {
  try {
    return jsonDecode(text);
  } on FormatException {
    return null;
  }
}

/// Rows of one SMB ledger.
class _SmbTables {
  _SmbTables(this.tables, this.utcOffset);
  final Map<String, dynamic> tables;
  final Duration? utcOffset;

  List<_Row> rows(String name) => _rowList(tables[name]).where((r) => r['deleted_at'] is! String).toList();
  static String text(_Row r, String key) => r[key] is String ? r[key] as String : '';
  static int? integer(_Row r, String key) => _asInt(r[key]);
  static double? number(_Row r, String key) => r[key] is num ? (r[key] as num).toDouble() : null;
  static bool? flag(_Row r, String key) {
    final v = integer(r, key);
    return v == null ? null : v != 0;
  }

  /// Date-only values are kept as written; timestamps become local days.
  String? day(_Row r, String key) {
    final value = text(r, key);
    if (value.length == 10 && CivilDate.tryParse(value) != null) return value;
    return localDayTime(value, utcOffset: utcOffset).$1;
  }

  Object? setting(String key) {
    final row = rows('app_settings').where((r) => text(r, 'key') == key).firstOrNull;
    return row == null ? null : _tryJson(text(row, 'value_json'));
  }
}

int? _asInt(Object? v) => v is bool ? (v ? 1 : 0) : (v is num && v.isFinite ? v.toInt() : null);
const _text = _SmbTables.text;
const _int = _SmbTables.integer;
const _flag = _SmbTables.flag;

/// New ids for SMB rows, chosen before the transactions are imported so that each
/// cash row gets the id that editing or deleting its record expects.
class _SmbLinks {
  final loans = <String, String>{};
  final loanPayments = <String, String>{};
  final trades = <String, String>{};
  final claims = <String, String>{};
  final advances = <String, String>{};
  final claimPayments = <String, String>{};

  /// SMB transaction id → id to use here.
  final transactions = <String, String>{};

  _SmbLinks(_SmbTables smb) {
    for (final r in smb.rows('loans')) {
      loans[_text(r, 'id')] = newId();
    }
    final paymentTransactions = <String>{};
    for (final r in smb.rows('loan_payments')) {
      final id = newId();
      loanPayments[_text(r, 'id')] = id;
      for (final (column, prefix) in const [('generated_tx_id', 'pay-'), ('generated_interest_tx_id', 'int-')]) {
        final old = _text(r, column);
        if (old.isEmpty) continue;
        transactions[old] = prefix + id;
        paymentTransactions.add(old);
      }
    }
    for (final r in smb.rows('transactions')) {
      if (_text(r, 'origin_type') != 'loan_payment') continue;
      final loan = loans[_text(r, 'external_ref_id')];
      if (loan == null || paymentTransactions.contains(_text(r, 'id')) || transactions.containsValue('loan-$loan')) {
        continue;
      }
      transactions[_text(r, 'id')] = 'loan-$loan';
    }
    for (final r in smb.rows('security_transactions')) {
      final id = newId();
      trades[_text(r, 'id')] = id;
      for (final (column, prefix) in const [('cash_principal_tx_id', 'trade-'), ('cash_pnl_tx_id', 'pnl-')]) {
        final old = _text(r, column);
        if (old.isNotEmpty) transactions[old] = prefix + id;
      }
    }
    for (final r in smb.rows('reimbursement_advances')) {
      final id = newId();
      advances[_text(r, 'id')] = id;
      final old = _text(r, 'source_tx_id');
      if (old.isNotEmpty) transactions[old] = 'adv-$id';
    }
    for (final r in smb.rows('reimbursements')) {
      claims[_text(r, 'id')] = newId();
    }
    for (final r in smb.rows('reimbursement_payments')) {
      final claim = claims[_text(r, 'reimbursement_id')];
      if (claim == null) continue;
      final id = newId();
      claimPayments[_text(r, 'id')] = id;
      final old = _text(r, 'generated_tx_id');
      // With no cash, SMB points this at an advance or repayment entry, which keeps its own id.
      if (old.isNotEmpty) transactions.putIfAbsent(old, () => 'claim-$claim-$id');
    }
    for (final r in smb.rows('reimbursements')) {
      final old = _text(r, 'paid_tx_id');
      final claim = claims[_text(r, 'id')];
      if (old.isNotEmpty && claim != null) transactions.putIfAbsent(old, () => 'claim-$claim');
    }
  }
}

Map<String, List<_Row>> _groupBy(List<_Row> rows, String key) {
  final out = <String, List<_Row>>{};
  for (final r in rows) {
    (out[_text(r, key)] ??= []).add(r);
  }
  return out;
}

extension SmbImport on LedgerBook {
  /// Adds every ledger of an SMB JSON backup as a new ledger.
  ImportReport importSMBBackup(String json, {Duration? utcOffset}) {
    final root = _tryJson(json);
    if (root is! Map) throw CoreError('不是有效的 JSON 檔');
    final payloads = root['ledgers'] is List && _rowList(root['ledgers']).any((p) => p['tables'] is Map)
        ? _rowList(root['ledgers'])
        : [root.cast<String, dynamic>()];
    return atomic((b) {
      final report = ImportReport();
      for (final payload in payloads) {
        final tables = payload['tables'];
        final ledgerRow = tables is Map ? _rowList(tables['ledgers']).firstOrNull : null;
        if (tables is! Map || ledgerRow == null) throw CoreError('這不是 StrawMoneyBook 的 JSON 備份');
        b._importSMBLedger(ledgerRow, tables.cast<String, dynamic>(), utcOffset, report);
      }
      return report;
    });
  }

  void _importSMBLedger(_Row ledgerRow, Map<String, dynamic> tables, Duration? utcOffset, ImportReport report) {
    final smb = _SmbTables(tables, utcOffset);
    final name = _text(ledgerRow, 'name');
    final ledgerId = addLedger(name.isEmpty ? 'SMB 匯入' : name).id;
    seedDefaults(ledgerId, seedCategories: false);
    report.ledgers++;

    final accountGroups = {for (final r in smb.rows('account_groups')) _text(r, 'id'): _text(r, 'name')};
    // SMB shows accounts and groups in `sort_order`.
    List<_Row> sorted(String table) {
      final list = smb.rows(table).indexed.toList()
        ..sort((a, b) {
          final c = (_int(a.$2, 'sort_order') ?? 0).compareTo(_int(b.$2, 'sort_order') ?? 0);
          return c != 0 ? c : a.$1.compareTo(b.$1);
        });
      return [for (final e in list) e.$2];
    }

    setAccountGroupOrder(ledgerId, [for (final r in sorted('account_groups')) _text(r, 'name')]);
    final accountIds = <String, String>{};
    for (final r in sorted('accounts')) {
      final id = newId();
      final currency = _text(r, 'currency_code').toUpperCase();
      final credit = _text(r, 'account_kind') == 'credit';
      final limit = _int(r, 'credit_limit_minor');
      accountIds[_text(r, 'id')] = id;
      accounts.add(
        Account(
          id: id,
          ledgerId: ledgerId,
          name: _text(r, 'name'),
          openingMinor: _int(r, 'opening_balance_minor') ?? 0,
          kind: credit ? AccountKind.credit : AccountKind.cash,
          group: accountGroups[_text(r, 'group_id')],
          includeInAssets: _flag(r, 'include_in_assets'),
          includeInGroupStatistics: _flag(r, 'include_in_group_statistics'),
          creditLimitMinor: limit != null && limit > 0 ? limit : null,
          closeDay: _int(r, 'statement_close_day') ?? (credit ? _int(r, 'repayment_reminder_day') : null),
          dueDay: _int(r, 'payment_due_day') ?? (credit ? _int(r, 'repayment_reminder_day') : null),
          archived: _flag(r, 'is_archived'),
          currency: currency.length == 3 && currency != LedgerBook.baseCurrency ? currency : null,
          icon: SmbIcon.name(_text(r, 'icon')),
        ),
      );
      report.accounts++;
    }

    final categoryGroups = {for (final r in smb.rows('category_groups')) _text(r, 'id'): _text(r, 'name')};
    final categoryIds = <String, String>{};
    // SMB `both` categories (投資損益) become one category per direction.
    final incomeTwins = <String, String>{};
    for (final r in sorted('categories')) {
      final id = newId();
      categoryIds[_text(r, 'id')] = id;
      categories.add(
        LedgerCategory(
          id: id,
          ledgerId: ledgerId,
          name: _text(r, 'name'),
          kind: _text(r, 'kind') == 'income' ? CategoryKind.income : CategoryKind.expense,
          icon: SmbIcon.name(_text(r, 'icon')),
          group: categoryGroups[_text(r, 'group_id')],
          archived: _flag(r, 'is_archived'),
          defaultReimbursable: _flag(r, 'default_is_reimbursable'),
          defaultInBudget: _flag(r, 'default_include_in_budget'),
          defaultInAnalysis: _flag(r, 'default_include_in_analysis'),
        ),
      );
      if (_text(r, 'kind') == 'both') {
        final twin = newId();
        incomeTwins[_text(r, 'id')] = twin;
        categories.add(
          LedgerCategory(
            id: twin,
            ledgerId: ledgerId,
            name: _text(r, 'name'),
            kind: CategoryKind.income,
            icon: SmbIcon.name(_text(r, 'icon')),
            group: categoryGroups[_text(r, 'group_id')],
            archived: _flag(r, 'is_archived'),
          ),
        );
      }
    }

    final links = _SmbLinks(smb);
    final transactionIds = <String, String>{};
    // SMB stores a transfer as two legs sharing transfer_group_id.
    final legs = <String, List<_Row>>{};
    for (final r in smb.rows('transactions')) {
      final type = _text(r, 'type');
      if (type == 'transfer') {
        final group = _text(r, 'transfer_group_id');
        (legs[group.isEmpty ? _text(r, 'id') : group] ??= []).add(r);
        continue;
      }
      final (day, time) = localDayTime(_text(r, 'occurred_at'), utcOffset: utcOffset);
      final accountId = accountIds[_text(r, 'account_id')];
      final amount = _int(r, 'amount_minor');
      if (accountId == null || amount == null || day == null) {
        report.skipped++;
        continue;
      }
      final category =
          (type == 'income' ? incomeTwins[_text(r, 'category_id')] : null) ??
          categoryIds[_text(r, 'category_id')] ??
          '';
      // Entries typed by hand stay income or expense without a category; generated ones become adjustments.
      final byHand =
          const ['', 'manual', 'import', 'recurring'].contains(_text(r, 'origin_type')) &&
          _flag(r, 'include_in_analysis') != false &&
          !links.transactions.containsKey(_text(r, 'id'));
      final counts = category.isNotEmpty || byHand;
      final kind = type == 'expense' && counts
          ? TransactionKind.expense
          : type == 'income' && counts
          ? TransactionKind.income
          : TransactionKind.adjust;
      final id = links.transactions[_text(r, 'id')] ?? newId();
      transactionIds[_text(r, 'id')] = id;
      transactions.add(
        Transaction(
          id: id,
          ledgerId: ledgerId,
          accountId: accountId,
          categoryId: kind == TransactionKind.adjust ? '' : category,
          kind: kind,
          amountMinor: amount,
          dayKey: day,
          note: _text(r, 'note'),
          time: time,
          includeInBudget: _flag(r, 'include_in_budget'),
          includeInAnalysis: _flag(r, 'include_in_analysis'),
          isReimbursable: _flag(r, 'is_reimbursable'),
        ),
      );
      report.transactions++;
    }
    for (final group in legs.values) {
      final out = group.where((r) => (_int(r, 'amount_minor') ?? 0) < 0).firstOrNull;
      final into = group.where((r) => (_int(r, 'amount_minor') ?? 0) > 0).firstOrNull;
      if (group.length == 2 && out != null && into != null) {
        final from = accountIds[_text(out, 'account_id')], to = accountIds[_text(into, 'account_id')];
        final sent = _int(out, 'amount_minor'), received = _int(into, 'amount_minor');
        final (day, time) = localDayTime(_text(out, 'occurred_at'), utcOffset: utcOffset);
        if (from != null && to != null && sent != null && received != null && day != null) {
          // Between currencies the two legs are both real amounts, not an amount and a fee.
          final crosses = account(from)?.currencyCode != account(to)?.currencyCode;
          transactions.add(
            Transaction(
              id: newId(),
              ledgerId: ledgerId,
              accountId: from,
              kind: TransactionKind.transfer,
              amountMinor: crosses ? sent.abs() : received,
              dayKey: day,
              note: _text(out, 'note'),
              time: time,
              peerAccountId: to,
              peerAmountMinor: crosses ? received : null,
            ),
          );
          if (!crosses && received + sent != 0) {
            transactions.add(
              Transaction(
                id: newId(),
                ledgerId: ledgerId,
                accountId: from,
                kind: TransactionKind.adjust,
                amountMinor: received + sent,
                dayKey: day,
                note: '轉帳手續費',
              ),
            );
          }
          report.transactions++;
          continue;
        }
      }
      // Unpaired legs keep their balance effect.
      for (final r in group) {
        final (day, time) = localDayTime(_text(r, 'occurred_at'), utcOffset: utcOffset);
        final accountId = accountIds[_text(r, 'account_id')];
        final amount = _int(r, 'amount_minor');
        if (accountId == null || amount == null || day == null) {
          report.skipped++;
          continue;
        }
        transactions.add(
          Transaction(
            id: newId(),
            ledgerId: ledgerId,
            accountId: accountId,
            kind: TransactionKind.adjust,
            amountMinor: amount,
            dayKey: day,
            note: _text(r, 'note'),
            time: time,
          ),
        );
        report.transactions++;
      }
    }

    // SMB links a refund to its source through `external_ref_id`.
    final categoryNames = {for (final r in smb.rows('categories')) _text(r, 'id'): _text(r, 'name')};
    for (final r in smb.rows('transactions')) {
      final note = _text(r, 'note');
      final isRefund =
          _text(r, 'origin_type') == 'refund' ||
          categoryNames[_text(r, 'category_id')] == '退款' ||
          note.startsWith('退款：') ||
          note.startsWith('退款:');
      final id = transactionIds[_text(r, 'id')], source = transactionIds[_text(r, 'external_ref_id')];
      if (!isRefund || id == null || source == null) continue;
      transaction(id)?.refundOf = source;
    }
    // Entries of foreign accounts take the rate known here; others get it when a rate is first set.
    final foreign = {
      for (final a in accounts)
        if (a.ledgerId == ledgerId && a.currency != null) a.id: a.currencyCode,
    };
    for (final t in transactions.where((t) => t.ledgerId == ledgerId)) {
      final code = foreign[t.accountId];
      if (code != null) t.rate = rateOf(code);
    }
    _importSMBExtras(smb, links, ledgerRow, ledgerId, accountIds, categoryIds, categoryGroups, transactionIds, report);
  }

  void _importSMBExtras(
    _SmbTables smb,
    _SmbLinks links,
    _Row ledgerRow,
    String ledgerId,
    Map<String, String> accountIds,
    Map<String, String> categoryIds,
    Map<String, String> categoryGroups,
    Map<String, String> transactionIds,
    ImportReport report,
  ) {
    final offset = smb.utcOffset;
    final today = CivilDate.fromDateTime(offset == null ? DateTime.now() : DateTime.now().toUtc().add(offset))
        .toString();

    final payDay = _int(ledgerRow, 'budget_pay_day');
    if (_text(ledgerRow, 'budget_period_mode') == 'pay_cycle' && payDay != null) {
      try {
        setPayDay(payDay, ledgerId);
      } on CoreError {
        // An out-of-range day leaves calendar months.
      }
    }

    // Loans
    final people = {for (final r in smb.rows('counterparties')) _text(r, 'id'): _text(r, 'name')};
    final payments = _groupBy(smb.rows('loan_payments'), 'loan_id');
    for (final r in smb.rows('loans')) {
      final old = _text(r, 'id');
      final id = links.loans[old];
      final principal = _int(r, 'principal_minor');
      final day = smb.day(r, 'start_date');
      if (id == null || principal == null || principal <= 0 || day == null) {
        report.skipped++;
        continue;
      }
      final paid = <LoanPayment>[];
      for (final p in payments[old] ?? const <_Row>[]) {
        final paymentId = links.loanPayments[_text(p, 'id')];
        final paidDay = smb.day(p, 'paid_at');
        if (paymentId == null || paidDay == null) continue;
        final interest = (_int(p, 'interest_component_minor') ?? 0).abs();
        final part =
            _int(p, 'principal_component_minor')?.abs() ?? max<int>(0, (_int(p, 'amount_minor') ?? 0).abs() - interest);
        paid.add(
          LoanPayment(
            id: paymentId,
            dayKey: paidDay,
            accountId: accountIds[_text(p, 'account_id')] ?? '',
            principalMinor: part,
            interestMinor: interest,
          ),
        );
      }
      paid.sort((a, b) => a.dayKey.compareTo(b.dayKey));
      // The booking account is the one on the imported opening row.
      final account =
          transaction('loan-$id')?.accountId ??
          paid.firstOrNull?.accountId ??
          accounts.where((a) => a.ledgerId == ledgerId).firstOrNull?.id ??
          '';
      final rule = _tryJson(_text(r, 'interest_rule_json'));
      final interest = rule is Map ? _asInt(rule['presetInterestMinor']) ?? 0 : 0;
      final loan = Loan(
        id: id,
        ledgerId: ledgerId,
        counterparty: people[_text(r, 'counterparty_id')] ?? '未命名',
        isLend: _text(r, 'direction') == 'lend',
        principalMinor: principal,
        dayKey: day,
        accountId: account,
        note: _text(r, 'note'),
        payments: paid,
        presetInterestMinor: interest > 0 ? interest : null,
        dueDay: smb.day(r, 'due_date'),
      );
      if (_text(r, 'status') == 'settled' && loan.remainingMinor > 0) loan.closed = true;
      if (_text(r, 'status') == 'void') loan.voided = true;
      loans.add(loan);
      report.loans++;
    }

    // Securities
    final trades = _groupBy(smb.rows('security_transactions'), 'security_id');
    for (final r in smb.rows('securities')) {
      final settlement = accountIds[_text(r, 'settlement_account_id')];
      final list = <SecurityTrade>[];
      for (final t in trades[_text(r, 'id')] ?? const <_Row>[]) {
        final id = links.trades[_text(t, 'id')];
        final day = smb.day(t, 'occurred_at');
        if (id == null || day == null) continue;
        final status = TradeStatus.values.where((s) => s.name == _text(t, 'settlement_status')).firstOrNull;
        list.add(
          SecurityTrade(
            id: id,
            dayKey: day,
            isBuy: _text(t, 'type') == 'buy',
            quantity: _SmbTables.number(t, 'quantity') ?? 0,
            priceMajor: (_SmbTables.number(t, 'price_minor') ?? 0) / 100,
            feeMinor: _int(t, 'fee_minor') ?? 0,
            accountId: accountIds[_text(t, 'cash_account_id')] ?? settlement ?? '',
            isFunds: _text(t, 'record_mode') == 'funds',
            principalMinor: _int(t, 'principal_minor'),
            proceedsMinor: _int(t, 'proceeds_minor'),
            settleDay: smb.day(t, 'settle_at'),
            statusRaw: status?.name,
            sourceBuyId: links.trades[_text(t, 'source_buy_tx_id')],
          ),
        );
      }
      list.sort((a, b) => a.dayKey.compareTo(b.dayKey));
      final price = _SmbTables.number(r, 'manual_price_minor');
      final asset = _text(r, 'asset_class');
      holdings.add(
        Holding(
          id: newId(),
          ledgerId: ledgerId,
          symbol: _text(r, 'symbol'),
          name: _text(r, 'name'),
          priceMajor: price != null && price > 0 ? price / 100 : null,
          priceDay: smb.day(r, 'manual_price_at'),
          trades: list,
          assetClass: asset.isEmpty ? null : asset,
          includeInAssets: _flag(r, 'include_in_assets'),
          settlementAccountId: settlement,
        ),
      );
      report.holdings++;
    }

    // Budgets
    final groupMembers = <String, List<String>>{};
    for (final r in smb.rows('categories')) {
      final id = categoryIds[_text(r, 'id')];
      if (id != null) (groupMembers[_text(r, 'group_id')] ??= []).add(id);
    }
    void saveRule(_Row r, String prefix, String period, SaveScope scope, String ref) {
      final source = accountIds[_text(r, '${prefix}source_account_id')];
      final target = accountIds[_text(r, '${prefix}target_account_id')];
      if (_int(r, '${prefix}enabled') != 1 || source == null || target == null) return;
      // History is already in the balances, so only periods from today on are settled.
      budgetSaveRules.add(
        BudgetSaveRule(
          id: newId(),
          ledgerId: ledgerId,
          periodKey: period,
          scope: scope,
          refId: ref,
          sourceAccountId: source,
          targetAccountId: target,
          fromDay: today,
        ),
      );
    }

    final unrealized = smb.setting('securities.unrealized_mode');
    if (unrealized == 'cost' || (unrealized is Map && unrealized['mode'] == 'cost')) securitiesCostMode = true;
    final preferences = smb.setting('budget_save_preferences');
    if (preferences is Map && preferences['retroactiveMode'] == 'delta') budgetSaveFollowsChanges = true;
    final periods = <String, String>{};
    for (final r in smb.rows('budgets')) {
      final key = _text(r, 'period_key');
      final period = key.isEmpty ? _text(r, 'month_key') : key;
      periods[_text(r, 'id')] = period;
      saveRule(r, 'budget_save_total_', period, SaveScope.total, '');
    }
    final containerMembers = <String, List<String>>{};
    final containerChildren = <String, List<(PoolChild, _Row)>>{};
    for (final r in smb.rows('budget_items')) {
      final period = periods[_text(r, 'budget_id')];
      final amount = _int(r, 'amount_minor');
      if (period == null || amount == null) continue;
      final isGroup = _text(r, 'scope_type') == 'group';
      final single = categoryIds[_text(r, 'category_id')];
      final members = isGroup ? (groupMembers[_text(r, 'category_group_id')] ?? <String>[]) : <String>[?single];
      if (members.isEmpty) {
        report.skipped++;
        continue;
      }
      final container = _text(r, 'budget_container_id');
      final daily = _text(r, 'amount_mode') == 'daily_average';
      final raw = _tryJson(_text(r, 'day_rule_values_json'));
      final values = raw is List
          ? [
              for (final v in raw)
                if (v is num) v.toInt(),
            ]
          : <int>[];
      final unit = DayRuleUnit.values.where((u) => u.name == _text(r, 'day_rule_unit')).firstOrNull;
      if (container.isNotEmpty) {
        (containerMembers[container] ??= []).addAll(members);
        if (!isGroup && amount > 0) {
          (containerChildren[container] ??= []).add((
            PoolChild(
              categoryId: members.first,
              amountMinor: amount,
              isDaily: daily,
              ruleUnit: unit,
              ruleValues: values,
            ),
            r,
          ));
        }
        continue;
      }
      if (isGroup) {
        // One amount shared by the whole group.
        final pool = BudgetPool(
          id: newId(),
          ledgerId: ledgerId,
          periodKey: period,
          name: categoryGroups[_text(r, 'category_group_id')] ?? '群組預算',
          amountMinor: amount,
          isDaily: daily,
          categoryIds: members,
        );
        budgetPools.add(pool);
        saveRule(r, 'budget_save_', period, SaveScope.pool, pool.id);
      } else {
        final item = BudgetItem(
          id: newId(),
          ledgerId: ledgerId,
          periodKey: period,
          categoryId: members.first,
          amountMinor: amount,
          isDaily: daily,
          ruleUnit: unit,
          ruleValues: values,
        );
        budgetItems.add(item);
        saveRule(r, 'budget_save_', period, SaveScope.item, item.id);
      }
      report.budgets++;
    }
    for (final r in smb.rows('budget_containers')) {
      final period = periods[_text(r, 'budget_id')];
      final members = containerMembers[_text(r, 'id')];
      if (period == null || members == null) continue;
      final children = containerChildren[_text(r, 'id')] ?? const [];
      final rollsAll = _text(r, 'surplus_mode') == 'roll';
      final pool = BudgetPool(
        id: newId(),
        ledgerId: ledgerId,
        periodKey: period,
        name: _text(r, 'name'),
        amountMinor: _int(r, 'amount_minor') ?? 0,
        isDaily: const ['daily', 'daily_average'].contains(_text(r, 'period_mode')),
        categoryIds: members,
        children: children.isEmpty ? null : [for (final c in children) c.$1],
        rolls: !rollsAll && _int(r, 'budget_save_enabled') == 1 ? false : null,
      );
      budgetPools.add(pool);
      for (final (child, source) in children) {
        saveRule(source, 'budget_save_', period, SaveScope.item, '${pool.id}/${child.categoryId}');
      }
      if (!rollsAll) saveRule(r, 'budget_save_', period, SaveScope.pool, pool.id);
      report.budgets++;
    }

    // Savings jars. Past auto-saves are already in the transactions.
    for (final r in smb.rows('savings_jars')) {
      final accountId = accountIds[_text(r, 'account_id')];
      if (accountId == null) continue;
      final source = accountIds[_text(r, 'auto_save_source_account_id')];
      final raw = _int(r, 'auto_save_amount_minor');
      final amount = raw != null && raw > 0 ? raw : null;
      Recurrence? rule;
      final start = smb.day(r, 'auto_save_start_date');
      if (source != null && amount != null && start != null) {
        final unit = _text(r, 'auto_save_interval_unit');
        rule = Recurrence(
          startDay: start,
          intervalValue: _int(r, 'auto_save_interval_value') ?? 1,
          unit: unit.isEmpty ? 'month' : unit,
          chargeDay: _int(r, 'auto_save_charge_day'),
          paused: _int(r, 'auto_save_paused') == 1,
          doneThrough: today,
        );
      }
      final target = _int(r, 'target_amount_minor');
      jars.add(
        SavingsJar(
          id: accountId,
          ledgerId: ledgerId,
          targetMinor: target != null && target > 0 ? target : null,
          autoSourceAccountId: rule == null ? null : source,
          autoAmountMinor: rule == null ? null : amount,
          autoRule: rule,
        ),
      );
      report.jars++;
    }

    // Subscriptions, with the same fallbacks as SMB `normalizeItem`.
    var stored = smb.setting('subscription_tracker.items');
    if (stored is String) stored = _tryJson(stored);
    for (final item in _rowList(stored)) {
      String string(String key) => _text(item, key).trim();
      double? value(String key) => item[key] is num ? (item[key] as num).toDouble() : double.tryParse(string(key));
      final name = string('name');
      if (name.isEmpty || string('accountId').isEmpty) {
        report.skipped++;
        continue;
      }
      final start =
          ['startDate', 'lastPaidAt', 'nextDueAt', 'createdAt'].map((k) => smb.day(item, k)).nonNulls.firstOrNull ??
          today;
      final paused = item['paused'] is bool
          ? item['paused'] as bool
          : item['paused'] is num
          ? item['paused'] != 0
          : const ['1', 'true', 'yes', 'on'].contains(string('paused').toLowerCase());
      final charge = value('chargeDay')?.toInt();
      final interval = value('intervalValue') ?? 1;
      final rule = Recurrence(
        startDay: start,
        intervalValue: max(1, interval.clamp(0, 1000).toInt()),
        unit: normalizeUnit(string('intervalUnit')),
        chargeDay: charge != null && charge >= 1 && charge <= 31 ? charge : CivilDate.tryParse(start)?.day,
        paused: paused,
        doneThrough: today,
      );
      final minor = (value('amountMinor') ?? 0).clamp(0, LedgerBook.maxAmountMinor.toDouble());
      // A removed account keeps the item; it charges again once an account is chosen.
      subscriptions.add(
        Subscription(
          id: newId(),
          ledgerId: ledgerId,
          name: name,
          amountMinor: jsRound(minor.toDouble()).toInt(),
          accountId: accountIds[string('accountId')] ?? '',
          categoryId: categoryIds[string('categoryId')] ?? '',
          note: string('note'),
          rule: rule,
        ),
      );
      report.subscriptions++;
    }

    // Add-on names and auto-fill rules
    for (final item in _rowList(smb.setting('transaction.addon_templates'))) {
      final name = _text(item, 'label');
      if (name.isEmpty || addons.any((a) => a.ledgerId == ledgerId && a.name == name)) continue;
      addons.add(
        AddonTemplate(
          id: newId(),
          ledgerId: ledgerId,
          name: name,
          amountMinor: 0,
          isMinus: _text(item, 'defaultDirection') == 'minus',
        ),
      );
    }
    for (final item in _rowList(smb.setting('ai_bookkeeping.auto_fill_rules'))) {
      final keyword = _text(item, 'keyword');
      if (keyword.isEmpty) continue;
      int? minor(Object? v) {
        final major = v is num ? v.toDouble() : double.tryParse(v is String ? v : '');
        if (major == null || !(major > 0) || major * 100 > LedgerBook.maxAmountMinor) return null;
        return jsRound(major * 100).toInt();
      }

      final ruleAddons = <RuleAddon>[];
      for (final r in _rowList(item['addonItems'])) {
        final name = _text(r, 'label');
        final amount = minor(r['deltaMajor'] ?? r['amountMajor']);
        if (name.isEmpty || amount == null) continue;
        final isMinus = addons.where((a) => a.ledgerId == ledgerId && a.name == name).firstOrNull?.isMinus ?? false;
        ruleAddons.add(RuleAddon(name: name, amountMinor: amount, isMinus: isMinus));
      }
      final type =
          TransactionKind.values.where((k) => k.name == _text(item, 'type')).firstOrNull ?? TransactionKind.expense;
      final note = _text(item, 'note');
      autoRules.add(
        AutoRule(
          id: newId(),
          ledgerId: ledgerId,
          keyword: keyword,
          categoryId: type == TransactionKind.transfer ? '' : categoryIds[_text(item, 'categoryId')] ?? '',
          accountId: accountIds[_text(item, 'accountId')],
          type: type,
          peerAccountId: accountIds[_text(item, 'peerAccountId')],
          amountMinor: minor(item['amountMajor']),
          note: note.isEmpty ? null : note,
          reimbursable: item['isReimbursable'] is bool ? item['isReimbursable'] as bool : _flag(item, 'isReimbursable'),
          addons: ruleAddons.isEmpty ? null : ruleAddons,
        ),
      );
    }

    // Advances
    for (final r in smb.rows('reimbursement_advances')) {
      final id = links.advances[_text(r, 'id')];
      final account = accountIds[_text(r, 'account_id')];
      final amount = _int(r, 'amount_minor');
      final day = smb.day(r, 'received_at');
      if (id == null || account == null || amount == null || amount <= 0 || day == null) {
        report.skipped++;
        continue;
      }
      final back = _int(r, 'return_amount_minor');
      advances.add(
        Advance(
          id: id,
          ledgerId: ledgerId,
          accountId: account,
          amountMinor: amount,
          usedMinor: (_int(r, 'used_minor') ?? 0).clamp(0, amount),
          dayKey: day,
          note: _text(r, 'note'),
          returnMinor: back != null && back > 0 ? back : null,
        ),
      );
    }

    _importSMBClaims(smb, links, ledgerId, accountIds, categoryIds, transactionIds, people, today, report);
  }

  void _importSMBClaims(
    _SmbTables smb,
    _SmbLinks links,
    String ledgerId,
    Map<String, String> accountIds,
    Map<String, String> categoryIds,
    Map<String, String> transactionIds,
    Map<String, String> people,
    String today,
    ImportReport report,
  ) {
    final items = _groupBy(smb.rows('reimbursement_items'), 'reimbursement_id');
    final claimPayments = _groupBy(smb.rows('reimbursement_payments'), 'reimbursement_id');
    // Imported lent-loan items point at the loan's own transaction.
    final loanOfTransaction = <String, String>{};
    for (final tx in smb.rows('transactions').where((t) => _text(t, 'origin_type') == 'loan_payment')) {
      final loan = links.loans[_text(tx, 'external_ref_id')];
      if (loan != null) loanOfTransaction[_text(tx, 'id')] = loan;
    }
    // What receiving a claim did besides the cash, so reopening it can undo all of it.
    final usages = _groupBy(smb.rows('reimbursement_advance_usages'), 'expense_tx_id');
    final sources = {for (final r in smb.rows('transactions')) _text(r, 'id'): r};

    for (final r in smb.rows('reimbursements')) {
      final old = _text(r, 'id');
      final id = links.claims[old];
      if (id == null) continue;
      final status = _text(r, 'status');
      final ids = <String>[], order = <String>[];
      final lines = <ClaimLine>[];
      final amounts = <String, int>{};
      final created = (items[old] ?? const <_Row>[]).indexed.toList()
        ..sort((a, b) {
          final c = _text(a.$2, 'created_at').compareTo(_text(b.$2, 'created_at'));
          return c != 0 ? c : a.$1.compareTo(b.$1);
        });
      for (final (_, item) in created) {
        final amount = _int(item, 'amount_minor') ?? 0;
        final source = _text(item, 'source_type');
        final isIncome = _text(item, 'entry_type') == 'income';
        final linked = _text(item, 'transaction_id');
        final tx = transactionIds[linked];
        if (source != 'advance' && !isIncome && tx != null) {
          ids.add(tx);
          order.add(tx);
          // Draft sheets follow the expense unless the amount was typed by hand.
          if (amount > 0 && (status != 'draft' || _int(item, 'amount_manual_override') == 1)) amounts[tx] = amount;
        } else if (amount > 0) {
          final title = _text(item, 'description');
          final line = ClaimLine(
            id: newId(),
            title: title.isNotEmpty
                ? title
                : source == 'advance'
                ? '代收項目'
                : isIncome
                ? '收入項目'
                : '支出項目',
            amountMinor: amount,
            loanId: isIncome ? loanOfTransaction[linked] : null,
            isAdvance: source == 'advance' ? true : null,
            isIncome: isIncome && source != 'advance' ? true : null,
            categoryId: categoryIds[_text(item, 'category_id')],
            dayKey: smb.day(item, 'occurred_at'),
          );
          lines.add(line);
          order.add(line.id);
        } else {
          report.droppedClaimLines++;
        }
      }
      final paid = <ClaimPayment>[];
      for (final p in claimPayments[old] ?? const <_Row>[]) {
        final paymentId = links.claimPayments[_text(p, 'id')];
        final day = smb.day(p, 'paid_at');
        if (paymentId == null || day == null) continue;
        paid.add(
          ClaimPayment(
            id: paymentId,
            dayKey: day,
            accountId: accountIds[_text(p, 'account_id')] ?? '',
            amountMinor: (_int(p, 'amount_minor') ?? 0).abs(),
          ),
        );
      }
      final received = paid.toList();
      final spent = <String, int>{};
      for (final item in items[old] ?? const <_Row>[]) {
        for (final usage in usages[_text(item, 'transaction_id')] ?? const <_Row>[]) {
          final advance = links.advances[_text(usage, 'advance_id')];
          final amount = _int(usage, 'amount_minor');
          if (advance != null && amount != null) spent[advance] = (spent[advance] ?? 0) + amount;
        }
      }
      // The payment a generated entry belongs to, told by SMB's idempotency key; null when not this claim's.
      int? paymentFor(String key) {
        if (key.startsWith('reim_paid_$old')) return received.length - 1;
        if (!key.startsWith('reim_pay_${old}_')) return null;
        final match = (claimPayments[old] ?? const <_Row>[])
            .where((p) => key.startsWith('reim_pay_${old}_${_text(p, 'id')}'))
            .firstOrNull;
        final newPayment = match == null ? null : links.claimPayments[_text(match, 'id')];
        final i = received.indexWhere((p) => p.id == newPayment);
        return i >= 0 ? i : received.length - 1;
      }

      final repaid = <(int, String, String)>[];
      for (final p in smb.rows('loan_payments')) {
        final source = sources[_text(p, 'generated_tx_id')];
        final index = paymentFor(source == null ? '' : _text(source, 'idempotency_key'));
        final repayment = links.loanPayments[_text(p, 'id')];
        final loan = links.loans[_text(p, 'loan_id')];
        if (index != null && repayment != null && loan != null) repaid.add((index, repayment, loan));
      }
      final made = <(int, String)>[];
      for (final advance in smb.rows('reimbursement_advances')) {
        final source = sources[_text(advance, 'source_tx_id')];
        final advanceId = links.advances[_text(advance, 'id')];
        if (source == null ||
            advanceId == null ||
            _text(source, 'origin_type') != 'reimbursement' ||
            _text(source, 'external_ref_id') != old) {
          continue;
        }
        made.add((paymentFor(_text(source, 'idempotency_key')) ?? received.length - 1, advanceId));
      }
      if (received.isEmpty && !(spent.isEmpty && repaid.isEmpty && made.isEmpty)) {
        received.add(
          ClaimPayment(
            id: newId(),
            dayKey: smb.day(r, 'paid_at') ?? today,
            accountId: '',
            amountMinor: (items[old] ?? const <_Row>[]).fold(0, (a, i) => a + (_int(i, 'amount_minor') ?? 0)),
          ),
        );
      }
      if (received.isNotEmpty) {
        final last = received.length - 1;
        if (spent.isNotEmpty) received[last].advances = spent;
        for (final (index, repayment, loan) in repaid) {
          final p = received[index < 0 ? last : index];
          p.loanPayments = {repayment: loan, ...?p.loanPayments};
        }
        for (final (index, advance) in made) {
          final p = received[index < 0 ? last : index];
          p.createdAdvances = [...?p.createdAdvances, advance];
        }
      }

      final sheet = ClaimSheet(
        id: id,
        ledgerId: ledgerId,
        title: _text(r, 'title'),
        createdDay: smb.day(r, 'created_at') ?? today,
        transactionIds: ids,
        payments: received.isEmpty ? null : received,
        lines: lines.isEmpty ? null : lines,
        amounts: amounts.isEmpty ? null : amounts,
        counterparty: LedgerBook.cleanText(people[_text(r, 'counterparty_id')]),
        note: LedgerBook.cleanText(_text(r, 'note')),
        updatedDay: smb.day(r, 'updated_at'),
      );
      final natural = [...ids, for (final l in lines) l.id];
      if (order.join('\n') != natural.join('\n')) sheet.order = order;
      if (status == 'paid') {
        sheet.paidDay = smb.day(r, 'paid_at') ?? received.lastOrNull?.dayKey ?? sheet.createdDay;
        sheet.paidAccountId = paid.lastOrNull?.accountId ?? transaction('claim-$id')?.accountId;
      } else {
        sheet.status = status;
      }
      claims.add(sheet);
      report.claims++;
    }

    // Expenses reimbursed on their own: custom amounts, the money received and the advances spent.
    final records = <String, Reimbursement>{};
    final settlements = _groupBy(
      smb.rows('transactions').where((t) => _text(t, 'origin_type') == 'reimbursement').toList(),
      'external_ref_id',
    );
    for (final r in smb.rows('transactions')) {
      final old = _text(r, 'id');
      final id = transactionIds[old];
      if (id == null || (_int(r, 'is_reimbursable') ?? 0) == 0) continue;
      final record = Reimbursement(id: id, ledgerId: ledgerId, targetMinor: _int(r, 'reimburse_target_minor'));
      final used = <String, int>{};
      for (final usage in usages[old] ?? const <_Row>[]) {
        final advance = links.advances[_text(usage, 'advance_id')];
        final amount = _int(usage, 'amount_minor');
        if (advance != null && amount != null) used[advance] = (used[advance] ?? 0) + amount;
      }
      final income = settlements[old]?.firstOrNull;
      if (_text(r, 'reimbursement_state') == 'reimbursed' && !_claimPaidTransactionIds().contains(id)) {
        record.settledDay =
            (income == null ? null : smb.day(income, 'occurred_at')) ??
            smb.day(r, 'reimbursed_at') ??
            smb.day(r, 'occurred_at');
        record.advances = used.isEmpty ? null : used;
        final newIncome = income == null ? null : transactionIds[_text(income, 'id')];
        final i = transactions.indexWhere((t) => t.id == newIncome);
        if (i >= 0) {
          // The cash becomes a managed adjustment, like the ones made here.
          final cash = transactions.removeAt(i);
          transactions.add(
            Transaction(
              id: 'reim-$id',
              ledgerId: ledgerId,
              accountId: cash.accountId,
              kind: TransactionKind.adjust,
              amountMinor: cash.amountMinor.abs(),
              dayKey: cash.dayKey,
              note: cash.note,
            ),
          );
          record.accountId = cash.accountId;
          record.cashMinor = cash.amountMinor.abs();
        }
      }
      if (record.targetMinor != null || record.settled) records[id] = record;
    }
    reimbursements.addAll(records.values.toList()..sort((a, b) => a.id.compareTo(b.id)));
  }
}
