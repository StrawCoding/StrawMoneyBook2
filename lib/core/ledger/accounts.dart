part of '../ledger_book.dart';

class AssetSummary {
  const AssetSummary(this.totalMinor, this.disposableMinor, this.liabilityMinor);
  final int totalMinor, disposableMinor, liabilityMinor;
}

class AccountHistoryRow {
  const AccountHistoryRow(this.transaction, this.changeMinor, this.balanceAfterMinor);
  final Transaction transaction;

  /// Signed effect on this account.
  final int changeMinor, balanceAfterMinor;
}

/// A deleted account or category whose records are still in the ledger.
class DeletedLeftover {
  const DeletedLeftover(this.id, this.name, this.isAccount, this.removable, this.kept);
  final String id, name;
  final bool isAccount;

  /// [removable] can still be removed; [kept] are shared or managed elsewhere.
  final int removable, kept;
}

enum NoteEditKind { replace, append, clear }

extension Accounts on LedgerBook {
  /// SMB `calculateAssetSummary`: total = disposable + receivable - payable + unreimbursed + securities,
  /// plus what open claim sheets still expect. Liabilities are shown separately.
  AssetSummary assetSummary(String ledgerId) {
    var disposable = 0, liability = 0;
    final all = balances();
    for (final a in accounts.where((a) => a.ledgerId == ledgerId && a.countsInAssets && !a.isArchived)) {
      final value = toBase(all[a.id] ?? 0, a.id);
      if (a.accountKind == AccountKind.credit || value < 0) {
        liability = satAdd(liability, satAbs(value));
      } else {
        // Money held for others is not disposable.
        final held = advances.where((x) => x.accountId == a.id).fold(0, (s, x) => satAdd(s, x.availableMinor));
        disposable = satAdd(disposable, max(0, value - toBase(held, a.id)));
      }
    }
    final loan = loanTotals(ledgerId);
    var total = satAdd(disposable, loan.receivable);
    total = satAdd(total, -loan.payable);
    total = satAdd(total, unreimbursedMinor(ledgerId));
    total = satAdd(total, openClaimExtraMinor(ledgerId));
    total = satAdd(total, includedSecuritiesMinor(ledgerId));
    return AssetSummary(total, disposable, liability);
  }

  /// Newest first, each with the account balance right after it.
  List<AccountHistoryRow> history(String accountId) {
    final a = account(accountId);
    if (a == null) return [];
    final ordered = <(int, Transaction)>[
      for (var i = 0; i < transactions.length; i++)
        if (transactions[i].accountId == accountId || transactions[i].peerAccountId == accountId) (i, transactions[i]),
    ]..sort(LedgerBook._order);
    var running = a.openingMinor;
    final rows = <AccountHistoryRow>[];
    for (final (_, tx) in ordered) {
      var change = tx.amountMinor;
      if (tx.kind == TransactionKind.transfer && tx.accountId == accountId) change = satNeg(tx.amountMinor);
      if (tx.kind == TransactionKind.transfer && tx.peerAccountId == accountId) {
        change = tx.peerAmountMinor ?? tx.amountMinor;
      }
      running = satAdd(running, change);
      rows.add(AccountHistoryRow(tx, change, running));
    }
    return rows.reversed.toList();
  }

  bool accountHasHistory(String id) =>
      transactions.any((t) => t.accountId == id || t.peerAccountId == id) ||
      loans.any((l) => l.accountId == id || l.payments.any((p) => p.accountId == id)) ||
      advances.any((a) => a.accountId == id) ||
      holdings.any((h) => h.settlementAccountId == id || h.trades.any((t) => t.accountId == id)) ||
      claims.any((c) => c.paidAccountId == id || (c.payments ?? const []).any((p) => p.accountId == id)) ||
      reimbursements.any((r) => r.accountId == id);

  /// An unused account is removed; one with history is hidden so its entries keep the name.
  void deleteAccount(String id) {
    final i = accounts.indexWhere((a) => a.id == id);
    if (i < 0) throw CoreError('找不到帳戶');
    if (jars.any((j) => j.id == id)) throw CoreError('存錢罐請到存錢筒頁面刪除');
    // Anything that would post into the account later has to be changed first.
    if (subscriptions.any((s) => s.accountId == id)) throw CoreError('有訂閱使用這個帳戶，請先修改或刪除訂閱');
    if (jars.any((j) => j.autoSourceAccountId == id)) throw CoreError('有自動存錢從這個帳戶扣款，請先修改');
    if (budgetSaveRules.any((r) => r.sourceAccountId == id)) throw CoreError('有結餘自動轉帳使用這個帳戶，請先修改');
    if (holdings.any((h) => h.trades.any((t) => t.accountId == id && t.status == TradeStatus.scheduled))) {
      throw CoreError('這個帳戶還有排程中的交割，請先處理');
    }
    for (final r in autoRules) {
      if (r.accountId == id) r.accountId = null;
      if (r.peerAccountId == id) r.peerAccountId = null;
    }
    if (accountHasHistory(id)) {
      accounts[i].archived = true;
      accounts[i].deleted = true;
    } else {
      accounts.removeAt(i);
    }
  }

  /// Removes an emptied savings jar.
  void deleteJar(String id) {
    if (!jars.any((j) => j.id == id)) throw CoreError('找不到存錢筒');
    if (balance(id) != 0) throw CoreError('請先把存錢筒裡的錢提領完');
    atomic((b) {
      b.jars.removeWhere((j) => j.id == id);
      b.deleteAccount(id);
    });
  }

  /// The ledger's accounts with their groups in the chosen order.
  List<Account> orderedAccounts(String ledgerId) {
    final order = ledger(ledgerId)?.accountGroupOrder ?? const <String>[];
    final own = accountsOf(ledgerId);
    int rank(Account a) {
      final i = order.indexOf(a.group ?? '');
      return i < 0 ? order.length : i;
    }

    final indexed = [for (var i = 0; i < own.length; i++) (i, own[i])];
    indexed.sort((a, b) {
      final c = rank(a.$2).compareTo(rank(b.$2));
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
    return [for (final e in indexed) e.$2];
  }

  void setAccountGroupOrder(String ledgerId, List<String> names) =>
      ledger(ledgerId)?.accountGroupOrder = names.toList();

  void renameAccountGroup(String ledgerId, String from, String to) {
    final name = LedgerBook.cleanName(to);
    for (final a in accounts.where((a) => a.ledgerId == ledgerId && a.group == from)) {
      a.group = name;
    }
    final l = ledger(ledgerId);
    if (l != null) l.accountGroupOrder = l.accountGroupOrder?.map((g) => g == from ? name : g).toList();
  }

  // ---- categories

  /// Puts the listed categories in this order and group; categories not listed keep their places.
  void arrangeCategories(String ledgerId, List<({String id, String group})> order) {
    final byId = {for (final c in categories.where((c) => c.ledgerId == ledgerId)) c.id: c};
    final moved = <LedgerCategory>[];
    for (final item in order) {
      final c = byId.remove(item.id);
      if (c == null) continue;
      c.group = item.group.isEmpty ? null : item.group;
      moved.add(c);
    }
    final ids = {for (final c in moved) c.id};
    var next = 0;
    categories = [for (final c in categories) ids.contains(c.id) && c.ledgerId == ledgerId ? moved[next++] : c];
  }

  /// Renames a group of one kind; an existing name merges the two.
  void renameCategoryGroup(String ledgerId, CategoryKind kind, String from, String to) {
    final name = to.trim();
    for (final c in categories.where((c) => c.ledgerId == ledgerId && c.kind == kind && (c.group ?? '') == from)) {
      c.group = name.isEmpty ? null : name;
    }
  }

  // ---- refunds, copies, batch edit

  Transaction? refundOfEntry(String id) => transactions.where((t) => t.refundSourceId == id).firstOrNull;

  /// Money returned for an income or expense. It is not income and stays out of budget and analysis.
  void addRefund(String sourceId, {int? amountMinor, String? accountId, required String dayKey}) {
    final source = transaction(sourceId);
    if (source == null) throw CoreError('找不到原始交易');
    if (!source.kind.isFlow) throw CoreError('只有收入或支出可以建立退款');
    if (isManaged(sourceId)) throw CoreError('此交易不可建立退款');
    if (refundOfEntry(sourceId) != null) throw CoreError('此交易已建立退款');
    final full = satAbs(source.amountMinor);
    final value = amountMinor ?? full;
    if (value <= 0) throw CoreError('退款扣除金額必須大於 0');
    if (value > full) throw CoreError('退款扣除金額不可超過原始交易金額');
    final target = accountId ?? source.accountId;
    String? currency(String id) =>
        accounts.where((a) => a.id == id && a.ledgerId == source.ledgerId).firstOrNull?.currencyCode;
    final from = currency(source.accountId), to = currency(target);
    if (from == null || to == null) throw CoreError('找不到退款帳戶');
    if (jars.any((j) => j.id == target)) throw CoreError('退款帳戶不可為存錢罐');
    if (from != to) throw CoreError('退款帳戶幣別必須與原交易帳戶一致');
    if (CivilDate.tryParse(dayKey) == null) throw CoreError('日期格式錯誤：$dayKey');
    transactions.add(
      Transaction(
        id: 'refund-$sourceId',
        ledgerId: source.ledgerId,
        accountId: target,
        kind: TransactionKind.adjust,
        amountMinor: source.amountMinor < 0 ? value : -value,
        dayKey: dayKey,
        note: '退款${source.note.isEmpty ? '' : '：${source.note}'}',
        includeInBudget: false,
        includeInAnalysis: false,
        rate: source.rate,
        refundOf: sourceId,
      ),
    );
  }

  /// The same expense in another ledger, once per source entry. False when already copied.
  bool copyExpense(String transactionId, String toLedger, {int? amountMinor, String? day}) {
    final source = transaction(transactionId);
    if (source == null || source.kind != TransactionKind.expense) throw CoreError('找不到交易');
    final id = 'copy-$transactionId-$toLedger';
    if (transaction(id) != null) return false;
    final usable = accounts.where((a) => a.ledgerId == toLedger && !a.isArchived).toList();
    final name = account(source.accountId)?.name;
    final target = usable.where((a) => a.name == name).firstOrNull ?? usable.firstOrNull;
    if (target == null) throw CoreError('目標帳本沒有可用帳戶');
    final c = category(source.categoryId);
    final categoryId = _ensureCategory(toLedger, c?.name ?? '其他', CategoryKind.expense, c?.icon ?? '');
    final date = day ?? source.dayKey;
    final note = AddonNote.strip(source.note);
    final amount = amountMinor != null && amountMinor > 0 ? amountMinor : satAbs(source.amountMinor);
    saveTransaction(
      id: id,
      ledgerId: toLedger,
      kind: TransactionKind.expense,
      accountId: target.id,
      categoryId: categoryId,
      amountMajor: amount / 100,
      dayKey: date,
      extras: TransactionExtras(
        note: note.isEmpty
            ? date
            : note.startsWith(date)
            ? note
            : '$date $note',
      ),
    );
    return true;
  }

  /// A card entry on a closed statement is history.
  bool isInClosedStatement(String transactionId, CivilDate today) {
    final tx = transaction(transactionId);
    if (tx == null || tx.kind != TransactionKind.expense) return false;
    final a = account(tx.accountId);
    final day = CivilDate.tryParse(tx.dayKey);
    final close = a?.closeDay;
    if (a == null || a.accountKind != AccountKind.credit || close == null || day == null) return false;
    return day < CreditPeriod.period(today, close).start;
  }

  /// Changes flags and notes of several entries. Returns how many were skipped as managed elsewhere.
  int batchEdit(
    Set<String> ids, {
    bool? reimbursable,
    bool? inBudget,
    bool? inAnalysis,
    NoteEditKind? note,
    String text = '',
  }) {
    var changed = 0;
    for (final tx in transactions) {
      if (!ids.contains(tx.id) || isManaged(tx.id) || tx.refundSourceId != null) continue;
      if (reimbursable != null && tx.kind == TransactionKind.expense) tx.isReimbursable = reimbursable;
      if (inBudget != null) tx.includeInBudget = inBudget;
      if (inAnalysis != null) tx.includeInAnalysis = inAnalysis;
      switch (note) {
        case NoteEditKind.replace:
          tx.note = text;
        case NoteEditKind.append:
          tx.note = tx.note.isEmpty ? text : '${tx.note} $text';
        case NoteEditKind.clear:
          tx.note = '';
        case null:
          break;
      }
      changed++;
    }
    return ids.length - changed;
  }

  /// Returns how many could not be deleted.
  int deleteTransactions(Set<String> ids) {
    var failed = 0;
    for (final id in ids) {
      // A refund goes together with its source, so it may already be gone.
      if (transaction(id) == null) continue;
      try {
        deleteTransaction(id);
      } on CoreError {
        failed++;
      }
    }
    return failed;
  }

  // ---- deleting with data

  bool _uses(Transaction t, String id) => t.accountId == id || t.peerAccountId == id;
  bool _liveAccount(String? accountId, String except) =>
      accounts.any((a) => a.id == accountId && a.id != except && a.deleted != true);

  /// What deleting the account's data removes. Anything that would change another balance stays.
  List<String> removableAccountEntries(String id) => [
    for (final tx in transactions)
      if (_uses(tx, id) && (tx.refundSourceId != null || !isManaged(tx.id)) && _removableFor(tx, id)) tx.id,
  ];

  bool _removableFor(Transaction tx, String id) {
    if (tx.kind == TransactionKind.transfer) {
      return !_liveAccount(tx.accountId, id) && !_liveAccount(tx.peerAccountId, id);
    }
    // A refund and its source on two accounts: removing one would change the other.
    final sourceId = tx.refundSourceId;
    final other = sourceId == null ? null : transaction(sourceId);
    if (other != null && _liveAccount(other.accountId, id)) return false;
    final refunded = refundOfEntry(tx.id);
    return !(refunded != null && _liveAccount(refunded.accountId, id));
  }

  /// What deleting the category's data removes. Closed card statements stay as billed.
  List<String> removableCategoryEntries(String id, CivilDate today) => [
    for (final tx in transactions)
      if (tx.categoryId == id &&
          !isManaged(tx.id) &&
          (accounts.any((a) => a.id == tx.accountId && a.deleted == true) || !isInClosedStatement(tx.id, today)))
        tx.id,
  ];

  bool categoryHasRecords(String id) =>
      transactions.any((t) => t.categoryId == id) ||
      claims.any((c) => (c.lines ?? const []).any((l) => l.categoryId == id));

  void deleteAccountWithData(String id) => atomic((b) {
    b.deleteAccount(id);
    b.removeAccountData(id);
  });

  void removeAccountData(String id) {
    if (accounts.any((a) => a.id == id && a.deleted != true)) throw CoreError('請先刪除帳戶');
    atomic((b) {
      b._removeEntries(b.removableAccountEntries(id));
      b._dropEmptyDeleted();
    });
  }

  /// Hides the category for good. Its records keep the name unless [removingData].
  void deleteCategory(String id, {required bool removingData, required CivilDate today}) {
    final c = category(id);
    if (c == null) throw CoreError('找不到分類');
    if (subscriptions.any((s) => s.categoryId == id)) throw CoreError('有訂閱使用這個分類，請先修改或刪除訂閱');
    atomic((b) {
      final target = b.category(id)!;
      target.archived = true;
      target.deleted = true;
      b._dropSettings(id, target.ledgerId, today, removingData);
      if (removingData) b._removeEntries(b.removableCategoryEntries(id, today));
      b._dropEmptyDeleted();
    });
  }

  void removeCategoryData(String id, CivilDate today) {
    final c = category(id);
    if (c == null || c.deleted != true) throw CoreError('請先刪除分類');
    atomic((b) {
      b._dropSettings(id, c.ledgerId, today, true);
      b._removeEntries(b.removableCategoryEntries(id, today));
      b._dropEmptyDeleted();
    });
  }

  List<DeletedLeftover> deletedLeftovers(String ledgerId, CivilDate today) {
    final out = <DeletedLeftover>[];
    for (final a in accountsOf(ledgerId).where((a) => a.deleted == true)) {
      final removable = removableAccountEntries(a.id).length;
      final total = transactions.where((t) => _uses(t, a.id)).length;
      out.add(DeletedLeftover(a.id, a.name, true, removable, total - removable));
    }
    for (final c in categoriesOf(ledgerId).where((c) => c.deleted == true)) {
      final removable = removableCategoryEntries(c.id, today).length;
      final total = transactions.where((t) => t.categoryId == c.id).length;
      out.add(DeletedLeftover(c.id, c.name, false, removable, total - removable));
    }
    return out.where((l) => l.removable + l.kept > 0).toList();
  }

  void _removeEntries(List<String> ids) {
    for (final id in ids) {
      if (transaction(id) != null) deleteTransaction(id);
    }
  }

  void _dropEmptyDeleted() {
    final goneAccounts = {
      for (final a in accounts)
        if (a.deleted == true && !accountHasHistory(a.id)) a.id,
    };
    accounts.removeWhere((a) => goneAccounts.contains(a.id));
    final goneCategories = {
      for (final c in categories)
        if (c.deleted == true && !categoryHasRecords(c.id)) c.id,
    };
    categories.removeWhere((c) => goneCategories.contains(c.id));
  }

  /// Rules and budgets that would keep using a deleted category.
  void _dropSettings(String id, String ledgerId, CivilDate today, bool allPeriods) {
    final current = LedgerBook.periodKeyFor(today, ledger(ledgerId)?.payDay);
    bool affected(String key) {
      if (allPeriods) return true;
      final range = rangeOfPeriodKey(key), now = rangeOfPeriodKey(current);
      return range == null || now == null ? key == current : range.start >= now.start;
    }

    importRules.removeWhere((r) => r.categoryId == id);
    for (final r in autoRules.where((r) => r.categoryId == id)) {
      r.categoryId = '';
    }
    autoRules.removeWhere(
      (r) => r.ledgerId == ledgerId && r.categoryId.isEmpty && r.accountId == null && r.peerAccountId == null,
    );

    final removed = {
      for (final i in budgetItems)
        if (i.categoryId == id && affected(i.periodKey)) i.id,
    };
    budgetItems.removeWhere((i) => removed.contains(i.id));
    for (final p in budgetPools.where((p) => affected(p.periodKey))) {
      p.categoryIds.removeWhere((c) => c == id);
      p.children?.removeWhere((c) => c.categoryId == id);
    }
    final emptied = {
      for (final p in budgetPools)
        if (p.ledgerId == ledgerId && p.categoryIds.isEmpty) p.id,
    };
    budgetPools.removeWhere((p) => emptied.contains(p.id));
    removed.addAll(emptied);
    budgetSaveRules.removeWhere(
      (r) => removed.contains(r.refId) || (r.refId.endsWith('/$id') && affected(r.periodKey)),
    );
  }

  // ---- foreign currency

  /// TWD for one unit of [currency]; null when not set.
  double? rateOf(String currency) => currency == LedgerBook.baseCurrency ? 1 : rates[currency];

  /// Sets the manual rate and fills entries recorded without one.
  void setRate(String currency, double rate) {
    final code = currency.toUpperCase();
    if (code.length != 3 || code == LedgerBook.baseCurrency || !rate.isFinite || rate <= 0 || rate >= 1000000) {
      throw CoreError('匯率或幣別格式錯誤');
    }
    rates[code] = rate;
    final ids = {
      for (final a in accounts)
        if (a.currencyCode == code) a.id,
    };
    for (final t in transactions) {
      if (ids.contains(t.accountId)) t.rate ??= rate;
    }
  }

  /// TWD per unit of each currency, from a table of units per US dollar.
  static Map<String, double> twdRates(Map<String, double> unitsPerUsd, List<String> codes) {
    final twd = unitsPerUsd[LedgerBook.baseCurrency];
    if (twd == null || !twd.isFinite || twd <= 0) return {};
    return {
      for (final code in codes)
        if (code != LedgerBook.baseCurrency && (unitsPerUsd[code] ?? 0) > 0 && unitsPerUsd[code]!.isFinite)
          code: twd / unitsPerUsd[code]!,
    };
  }

  int toBase(int minor, String accountId) {
    final a = account(accountId);
    if (a == null || a.currencyCode == LedgerBook.baseCurrency) return minor;
    final r = rateOf(a.currencyCode);
    if (r == null) return minor;
    final v = minor * r;
    return v.isFinite && v.abs() < 9.0e18 ? jsRound(v).toInt() : minor;
  }
}
