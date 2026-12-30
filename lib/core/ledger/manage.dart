part of '../ledger_book.dart';

extension Manage on LedgerBook {
  /// Moves expenses or incomes of the matching kind to [categoryId]; returns how many were skipped.
  int recategorize(Set<String> ids, String categoryId) {
    final target = category(categoryId);
    if (target == null) throw CoreError('找不到分類');
    final wanted = target.kind == CategoryKind.income ? TransactionKind.income : TransactionKind.expense;
    var moved = 0;
    for (final t in transactions) {
      if (!ids.contains(t.id) || t.ledgerId != target.ledgerId || t.kind != wanted || isManaged(t.id)) continue;
      t.categoryId = categoryId;
      moved++;
    }
    return ids.length - moved;
  }

  /// Puts the listed accounts in the given order, in the positions they already occupy.
  void reorderAccounts(List<String> ids) {
    final wanted = ids.toSet();
    final byId = {for (final a in accounts) a.id: a};
    final queue = [for (final id in ids) ?byId[id]].iterator;
    for (var i = 0; i < accounts.length; i++) {
      if (wanted.contains(accounts[i].id) && queue.moveNext()) accounts[i] = queue.current;
    }
  }

  /// Removes a ledger and everything in it. The last ledger cannot be removed.
  void deleteLedger(String id) {
    _requireLedger(id);
    if (ledgers.length <= 1) throw CoreError('至少要保留一個帳本');
    // Its invoices may be imported again elsewhere.
    final numbers = {
      for (final entryId in [
        ...transactions.where((t) => t.ledgerId == id).map((t) => t.id),
        ...importLog.where((r) => r.ledgerId == id).map((r) => r.id),
      ])
        if (entryId.startsWith('einvoice-')) entryId.substring(9),
    };
    importedInvoices.removeWhere(numbers.contains);
    ledgers.removeWhere((v) => v.id == id);
    accounts.removeWhere((v) => v.ledgerId == id);
    categories.removeWhere((v) => v.ledgerId == id);
    transactions.removeWhere((v) => v.ledgerId == id);
    budgetItems.removeWhere((v) => v.ledgerId == id);
    subscriptions.removeWhere((v) => v.ledgerId == id);
    jars.removeWhere((v) => v.ledgerId == id);
    loans.removeWhere((v) => v.ledgerId == id);
    claims.removeWhere((v) => v.ledgerId == id);
    holdings.removeWhere((v) => v.ledgerId == id);
    budgetPools.removeWhere((v) => v.ledgerId == id);
    addons.removeWhere((v) => v.ledgerId == id);
    autoRules.removeWhere((v) => v.ledgerId == id);
    importRules.removeWhere((v) => v.ledgerId == id);
    importLog.removeWhere((v) => v.ledgerId == id);
    advances.removeWhere((v) => v.ledgerId == id);
    reimbursements.removeWhere((v) => v.ledgerId == id);
    budgetSaveRules.removeWhere((v) => v.ledgerId == id);
  }
}
