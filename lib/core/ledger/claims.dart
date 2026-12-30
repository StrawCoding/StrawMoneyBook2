part of '../ledger_book.dart';

enum ClaimItemSource { manual, reimbursement, loan, advance }

/// One row of a claim sheet as the detail page and PDF show it.
class ClaimItem {
  ClaimItem(this.id, this.title, this.source, this.isIncome, this.categoryId, this.dayKey, this.amountMinor, this.note);
  final String id, title, note;
  final ClaimItemSource source;
  final bool isIncome;
  final String? categoryId, dayKey;
  final int amountMinor;

  /// How much of the money received has reached this item.
  int settledMinor = 0;
  int get remainingMinor => max(0, amountMinor - settledMinor);
}

extension Claims on LedgerBook {
  // ---- shared cash movements

  /// A signed cash movement that is neither income nor expense.
  void _upsertAdjust(String id, String ledgerId, String accountId, int signed, String dayKey, String note) {
    if (!accounts.any((a) => a.id == accountId && a.ledgerId == ledgerId)) throw CoreError('找不到帳戶');
    if (account(accountId)?.currencyCode != LedgerBook.baseCurrency) throw CoreError('借貸、請款與證券目前僅支援新台幣帳戶');
    if (CivilDate.tryParse(dayKey) == null) throw CoreError('日期格式錯誤：$dayKey');
    _removeTransaction(id);
    if (signed == 0) return;
    transactions.add(
      Transaction(
        id: id,
        ledgerId: ledgerId,
        accountId: accountId,
        kind: TransactionKind.adjust,
        amountMinor: signed,
        dayKey: dayKey,
        note: note,
      ),
    );
  }

  void _checkAmount(int amount) {
    if (amount <= 0) throw CoreError('金額必須大於 0');
    if (amount > LedgerBook.maxAmountMinor) throw CoreError('金額超過上限');
  }

  // ---- advances

  void addAdvance({
    String? id,
    required String ledgerId,
    required String accountId,
    required int amountMinor,
    required String day,
    String note = '',
    int? returnMinor,
  }) {
    final advanceId = id ?? newId();
    _checkAmount(amountMinor);
    _upsertAdjust('adv-$advanceId', ledgerId, accountId, amountMinor, day, note.isEmpty ? '代收' : '代收 $note');
    advances.add(
      Advance(
        id: advanceId,
        ledgerId: ledgerId,
        accountId: accountId,
        amountMinor: amountMinor,
        dayKey: day,
        note: note,
        returnMinor: returnMinor != null && returnMinor > 0 ? returnMinor : null,
      ),
    );
  }

  void deleteAdvance(String id) {
    final advance = advances.where((a) => a.id == id).firstOrNull;
    if (advance == null) return;
    if (advance.usedMinor != 0) throw CoreError('已沖銷過的代收款不能刪除，請先刪除使用它的請款單');
    _removeTransaction('adv-$id');
    advances.removeWhere((a) => a.id == id);
  }

  /// Spends advances in the given order; returns what each gave and what is left.
  ({Map<String, int> used, int rest}) _spendAdvances(List<String> ids, String ledgerId, int amount) {
    final used = <String, int>{};
    var rest = amount;
    for (final id in ids) {
      if (rest <= 0) break;
      final a = advances.where((a) => a.id == id && a.ledgerId == ledgerId).firstOrNull;
      if (a == null) continue;
      final part = min(a.availableMinor, rest);
      if (part <= 0) continue;
      a.usedMinor += part;
      used[id] = part;
      rest -= part;
    }
    return (used: used, rest: rest);
  }

  void _restoreAdvances(Map<String, int>? used) {
    used?.forEach((id, amount) {
      final a = advances.where((a) => a.id == id).firstOrNull;
      if (a != null) a.usedMinor = max(0, a.usedMinor - amount);
    });
  }

  // ---- reimbursements

  Reimbursement? reimbursement(String transactionId) => reimbursements.where((r) => r.id == transactionId).firstOrNull;

  int claimableMinor(Transaction t) {
    // Money already refunded by the shop is not owed to the user any more.
    final refund = transactions.where((x) => x.refundSourceId == t.id).firstOrNull;
    final back = refund == null ? 0 : satAbs(refund.baseMinor);
    final target = reimbursement(t.id)?.targetMinor;
    if (target != null) return back == 0 ? target : min(target, max(0, satAbs(t.baseMinor) - back));
    // Add-on fees in the note are not claimed back.
    final addon = (AddonNote.deltaMinor(t.note) * (t.rate ?? 1)).round();
    return max(0, satAbs(t.baseMinor) - addon - back);
  }

  Set<String> _claimPaidTransactionIds() {
    final ids = <String>{};
    for (final sheet in claims) {
      if (sheet.paidDay != null) {
        ids.addAll(sheet.transactionIds);
      } else if (claimPaid(sheet) > 0) {
        ids.addAll(
          claimItems(sheet)
              .where((i) => i.source == ClaimItemSource.reimbursement && i.settledMinor > 0)
              .map((i) => i.id),
        );
      }
    }
    return ids;
  }

  List<Transaction> _reimbursable(String ledgerId) =>
      transactions
          .where((t) => t.ledgerId == ledgerId && t.kind == TransactionKind.expense && t.isReimbursable == true)
          .toList()
        ..sort((a, b) => b.dayKey.compareTo(a.dayKey));

  /// 待報銷.
  List<Transaction> pendingReimbursements(String ledgerId) {
    final paid = _claimPaidTransactionIds();
    return _reimbursable(ledgerId)
        .where((t) => reimbursement(t.id)?.settled != true && !paid.contains(t.id) && claimableMinor(t) > 0)
        .toList();
  }

  /// 已報銷.
  List<Transaction> reimbursedExpenses(String ledgerId) {
    final paid = _claimPaidTransactionIds();
    return _reimbursable(ledgerId).where((t) => reimbursement(t.id)?.settled == true || paid.contains(t.id)).toList();
  }

  Transaction _requirePending(String transactionId) {
    final t = transaction(transactionId);
    if (t == null) throw CoreError('找不到交易');
    if (t.kind != TransactionKind.expense || t.isReimbursable != true) throw CoreError('此交易不是可報銷項目');
    if (reimbursement(t.id)?.settled == true || _claimPaidTransactionIds().contains(t.id)) {
      throw CoreError('這筆支出已報銷');
    }
    return t;
  }

  void _upsertReimbursement(Reimbursement record) {
    final i = reimbursements.indexWhere((r) => r.id == record.id);
    if (i >= 0) {
      reimbursements[i] = record;
    } else {
      reimbursements.add(record);
    }
  }

  /// Takes an expense off sheets that have no money recorded yet.
  void _dropFromUnpaidClaims(String transactionId) {
    for (final c in claims) {
      if (claimPaid(c) == 0) c.transactionIds.removeWhere((id) => id == transactionId);
    }
  }

  /// null goes back to the full expense; 0 means there is nothing to claim.
  void setReimbursementTarget(String transactionId, int? targetMinor) {
    final t = _requirePending(transactionId);
    if (targetMinor != null && (targetMinor < 0 || targetMinor > LedgerBook.maxAmountMinor)) {
      throw CoreError('報銷金額必須為大於或等於 0 的數字');
    }
    final record = reimbursement(t.id) ?? Reimbursement(id: t.id, ledgerId: t.ledgerId);
    record.targetMinor = targetMinor;
    _upsertReimbursement(record);
    if (targetMinor == 0) _dropFromUnpaidClaims(t.id);
  }

  /// Spends advances first; only what is left is new money in [accountId].
  void settleExpense(
    String transactionId,
    int amountMinor,
    String accountId,
    String day, {
    List<String> advanceIds = const [],
  }) {
    final t = _requirePending(transactionId);
    _checkAmount(amountMinor);
    if (claims.any((c) => c.transactionIds.contains(t.id) && claimPaid(c) > 0)) {
      throw CoreError('這筆支出在收款中的請款單上，請從請款單收款');
    }
    if (CivilDate.tryParse(day) == null) throw CoreError('日期格式錯誤：$day');
    atomic((b) {
      final spent = b._spendAdvances(advanceIds, t.ledgerId, amountMinor);
      if (spent.rest > 0) b._upsertAdjust('reim-${t.id}', t.ledgerId, accountId, spent.rest, day, '報銷入帳');
      final record = b.reimbursement(t.id) ?? Reimbursement(id: t.id, ledgerId: t.ledgerId);
      record
        ..settledDay = day
        ..accountId = spent.rest > 0 ? accountId : null
        ..cashMinor = spent.rest
        ..advances = spent.used.isEmpty ? null : spent.used;
      b._upsertReimbursement(record);
      b._dropFromUnpaidClaims(t.id);
    });
  }

  void cancelSettlement(String transactionId) {
    final record = reimbursement(transactionId);
    if (record == null || !record.settled) return;
    _removeTransaction('reim-$transactionId');
    _restoreAdvances(record.advances);
    record
      ..settledDay = null
      ..accountId = null
      ..cashMinor = null
      ..advances = null;
  }

  // ---- claim sheets

  /// Pending reimbursable expenses not on any claim sheet yet.
  List<Transaction> unclaimedExpenses(String ledgerId) {
    final claimed = {for (final c in claims) ...c.transactionIds};
    return pendingReimbursements(ledgerId).where((t) => !claimed.contains(t.id)).toList();
  }

  /// What this sheet asks for one of its expenses.
  int claimAmount(ClaimSheet sheet, Transaction t) => sheet.amounts?[t.id] ?? claimableMinor(t);

  int claimTotal(ClaimSheet sheet) {
    final ids = sheet.transactionIds.toSet();
    final manual = (sheet.lines ?? const <ClaimLine>[]).fold(0, (a, l) => satAdd(a, l.amountMinor));
    return transactions.where((t) => ids.contains(t.id)).fold(manual, (a, t) => satAdd(a, claimAmount(sheet, t)));
  }

  int claimPaid(ClaimSheet sheet) => sheet.paidDay != null && sheet.payments == null
      ? claimTotal(sheet)
      : (sheet.payments ?? const <ClaimPayment>[]).fold(0, (a, p) => satAdd(a, p.amountMinor));

  int claimRemaining(ClaimSheet sheet) => max(0, claimTotal(sheet) - claimPaid(sheet));

  /// Items in the order money is applied to them: imported expenses first, then lines.
  List<ClaimItem> claimItems(ClaimSheet sheet) {
    final ids = sheet.transactionIds.toSet();
    final byId = {
      for (final t in transactions)
        if (ids.contains(t.id)) t.id: t,
    };
    var items = <ClaimItem>[];
    for (final id in sheet.transactionIds) {
      final t = byId[id];
      if (t == null) continue;
      items.add(
        ClaimItem(
          id,
          category(t.categoryId)?.name ?? '',
          ClaimItemSource.reimbursement,
          false,
          t.categoryId,
          t.dayKey,
          claimAmount(sheet, t),
          t.note,
        ),
      );
    }
    for (final l in sheet.lines ?? const <ClaimLine>[]) {
      final source = l.loanId != null
          ? ClaimItemSource.loan
          : l.isAdvance == true
          ? ClaimItemSource.advance
          : ClaimItemSource.manual;
      items.add(
        ClaimItem(
          l.id,
          l.title,
          source,
          source == ClaimItemSource.loan || l.isIncome == true,
          l.categoryId,
          l.dayKey ?? sheet.createdDay,
          l.amountMinor,
          '',
        ),
      );
    }
    if (sheet.order case final order?) {
      final rank = <String, int>{};
      for (var i = 0; i < order.length; i++) {
        rank.putIfAbsent(order[i], () => i);
      }
      final indexed = [for (var i = 0; i < items.length; i++) (i, items[i])]
        ..sort((a, b) {
          final c = (rank[a.$2.id] ?? order.length).compareTo(rank[b.$2.id] ?? order.length);
          return c != 0 ? c : a.$1.compareTo(b.$1);
        });
      items = [for (final e in indexed) e.$2];
    }
    var paid = claimPaid(sheet);
    for (final item in items) {
      item.settledMinor = max(0, min(paid, item.amountMinor));
      paid -= item.settledMinor;
    }
    return items;
  }

  /// Money still to come on open sheets that nothing else in the total already counts.
  int openClaimExtraMinor(String ledgerId) {
    final pending = {for (final t in pendingReimbursements(ledgerId)) t.id};
    var total = 0;
    for (final sheet in claims) {
      if (sheet.ledgerId != ledgerId || sheet.paidDay != null || sheet.status == 'rejected') continue;
      for (final item in claimItems(sheet)) {
        if (item.source == ClaimItemSource.manual ||
            (item.source == ClaimItemSource.reimbursement && !pending.contains(item.id))) {
          total = satAdd(total, item.remainingMinor);
        }
      }
    }
    return total;
  }

  /// How much of a receipt could be covered by advances: the imported expenses it reaches.
  int claimOffsettable(ClaimSheet sheet, int receiving) {
    var left = receiving, result = 0;
    for (final item in claimItems(sheet)) {
      final part = max(0, min(left, item.remainingMinor));
      left -= part;
      if (item.source == ClaimItemSource.reimbursement) result += part;
    }
    return result;
  }

  /// Keeps only overrides that are on the sheet, positive and below the claimable amount.
  Map<String, int>? _cleanAmounts(Map<String, int> amounts, List<String> transactionIds) {
    final ids = transactionIds.toSet();
    final result = <String, int>{};
    for (final t in transactions.where((t) => ids.contains(t.id))) {
      final v = amounts[t.id];
      if (v != null && v > 0 && v < claimableMinor(t)) result[t.id] = v;
    }
    return result.isEmpty ? null : result;
  }

  void _checkLines(List<ClaimLine> lines, String ledgerId, {List<ClaimLine> existing = const []}) {
    for (final line in lines) {
      _checkAmount(line.amountMinor);
      final loanId = line.loanId;
      if (loanId == null) continue;
      final loan = loans.where((l) => l.id == loanId && l.ledgerId == ledgerId && l.isLend).firstOrNull;
      final kept = existing.any((e) => e.id == line.id && e.amountMinor == line.amountMinor && e.loanId == loanId);
      if (loan == null || (line.amountMinor > loan.remainingMinor && !kept)) throw CoreError('借出明細金額不可超過剩餘未收');
    }
  }

  void createClaim({
    String? id,
    required String ledgerId,
    required String title,
    required List<String> transactionIds,
    List<ClaimLine> lines = const [],
    required String day,
    String? counterparty,
    String? note,
    Map<String, int> amounts = const {},
  }) {
    final name = LedgerBook.cleanName(title);
    final available = {for (final t in unclaimedExpenses(ledgerId)) t.id};
    if ((transactionIds.isEmpty && lines.isEmpty) || !transactionIds.every(available.contains)) {
      throw CoreError('請選擇尚未請款的支出或新增明細');
    }
    _checkLines(lines, ledgerId);
    claims.add(
      ClaimSheet(
        id: id ?? newId(),
        ledgerId: ledgerId,
        title: name,
        createdDay: day,
        transactionIds: transactionIds.toList(),
        lines: lines.isEmpty ? null : lines.toList(),
        counterparty: LedgerBook.cleanText(counterparty),
        note: LedgerBook.cleanText(note),
        updatedDay: day,
        amounts: _cleanAmounts(amounts, transactionIds),
      ),
    );
  }

  ClaimSheet _claim(String id) => claims.where((c) => c.id == id).firstOrNull ?? (throw CoreError('找不到請款單'));

  /// Anything not rejected or fully paid may change, never below what was received.
  void updateClaim({
    required String id,
    required String title,
    required List<String> transactionIds,
    required List<ClaimLine> lines,
    String? counterparty,
    String? note,
    Map<String, int> amounts = const {},
    String? day,
  }) {
    atomic((b) {
      final sheet = b._claim(id);
      if (sheet.status == 'rejected' || sheet.paidDay != null) throw CoreError('已退回或已收款的請款單不能修改');
      final paid = b.claimPaid(sheet);
      final name = LedgerBook.cleanName(title);
      final available = {...b.unclaimedExpenses(sheet.ledgerId).map((t) => t.id), ...sheet.transactionIds};
      if ((transactionIds.isEmpty && lines.isEmpty) || !transactionIds.every(available.contains)) {
        throw CoreError('請選擇尚未請款的支出或新增明細');
      }
      b._checkLines(lines, sheet.ledgerId, existing: sheet.lines ?? const []);
      sheet
        ..title = name
        ..transactionIds = transactionIds.toList()
        ..lines = lines.isEmpty ? null : lines.toList()
        ..counterparty = LedgerBook.cleanText(counterparty)
        ..note = LedgerBook.cleanText(note)
        ..amounts = b._cleanAmounts(amounts, transactionIds);
      if (day != null) sheet.updatedDay = day;
      if (b.claimTotal(sheet) < paid) throw CoreError('請款淨額不可低於已入帳金額');
    });
  }

  static const claimTransitions = <String, List<String>>{
    'draft': ['submitted'],
    'submitted': ['in_review', 'approved', 'rejected'],
    'in_review': ['approved', 'rejected'],
    'approved': ['rejected'],
    'rejected': ['draft'],
  };

  /// Going back to draft takes back any money recorded.
  void setClaimStatus(String id, String to) => atomic((b) {
    final sheet = b._claim(id);
    if (to == 'draft' && b.claimPaid(sheet) > 0) {
      b._revertClaimPayments(sheet);
    } else {
      if (b.claimPaid(sheet) != 0) throw CoreError('已有入帳紀錄，無法變更狀態');
      final current = sheet.status ?? 'draft';
      if (claimTransitions[current]?.contains(to) != true) throw CoreError('狀態不可由 $current 轉為 $to');
    }
    sheet.status = to;
  });

  /// Receives all or part of what is left, filling items in order.
  void payClaim({
    required String id,
    required String accountId,
    required String day,
    int? amountMinor,
    List<String> advanceIds = const [],
    String? paymentId,
    String? note,
  }) {
    final payId = paymentId ?? newId();
    atomic((b) {
      final sheet =
          b.claims.where((c) => c.id == id && c.paidDay == null).firstOrNull ?? (throw CoreError('找不到未收款的請款單'));
      if (sheet.status == 'rejected') throw CoreError('已退回的請款單不能入帳');
      final remaining = b.claimRemaining(sheet);
      final value = amountMinor ?? remaining;
      if (value <= 0) throw CoreError('入帳金額必須大於 0');
      if (value > remaining) throw CoreError('入帳金額不可超過剩餘未收');

      // The window [paid, paid + value) laid over the items.
      final paid = b.claimPaid(sheet);
      var start = 0;
      var expense = 0, manual = 0;
      final lines = {for (final l in sheet.lines ?? const <ClaimLine>[]) l.id: l};
      final loanPayments = <String, String>{};
      final created = <String>[];
      for (final item in b.claimItems(sheet)) {
        final int overlap = min(start + item.amountMinor, paid + value) - max(start, paid);
        final int part = max(0, overlap);
        start = satAdd(start, item.amountMinor);
        if (part <= 0) continue;
        final loanId = lines[item.id]?.loanId;
        if (item.source == ClaimItemSource.reimbursement) {
          expense += part;
        } else if (loanId != null) {
          final payment = 'claim-$payId-${item.id}';
          b.repayLoan(loanId, part, day, accountId, id: payment);
          loanPayments[payment] = loanId;
        } else if (item.source == ClaimItemSource.advance) {
          final advance = '$payId-${item.id}';
          b.addAdvance(
            id: advance,
            ledgerId: sheet.ledgerId,
            accountId: accountId,
            amountMinor: part,
            day: day,
            note: item.title,
          );
          created.add(advance);
        } else {
          manual += part;
        }
      }
      // Advances offset imported expenses only; manual lines are always cash.
      final spent = b._spendAdvances(advanceIds.where((a) => !created.contains(a)).toList(), sheet.ledgerId, expense);
      // Fully covered by advances: no money moves, so no account is needed.
      if (spent.rest + manual != 0) {
        b._upsertAdjust(
          'claim-$id-$payId',
          sheet.ledgerId,
          accountId,
          spent.rest + manual,
          day,
          LedgerBook.cleanText(note) ?? '請款入帳：${sheet.title}',
        );
      }
      (sheet.payments ??= []).add(
        ClaimPayment(
          id: payId,
          dayKey: day,
          accountId: accountId,
          amountMinor: value,
          advances: spent.used.isEmpty ? null : spent.used,
          loanPayments: loanPayments.isEmpty ? null : loanPayments,
          createdAdvances: created.isEmpty ? null : created,
        ),
      );
      sheet
        ..status = 'approved'
        ..updatedDay = day;
      if (value == remaining) {
        sheet
          ..paidDay = day
          ..paidAccountId = accountId;
      }
    });
  }

  void _revertClaimPayments(ClaimSheet sheet) {
    final payments = sheet.payments ?? const <ClaimPayment>[];
    final created = {for (final p in payments) ...?p.createdAdvances};
    // Give offsets back first, so an advance used only by this sheet counts as unused.
    for (final p in payments) {
      _restoreAdvances(p.advances);
    }
    if (advances.any((a) => created.contains(a.id) && a.usedMinor > 0)) {
      throw CoreError('這張請款單產生的代收款已被使用，請先取消使用它的報銷');
    }
    _removeTransaction('claim-${sheet.id}');
    for (final p in payments) {
      _removeTransaction('claim-${sheet.id}-${p.id}');
      p.loanPayments?.forEach((repayment, loanId) {
        if (loans.any((l) => l.id == loanId)) deleteLoanPayment(loanId, repayment);
      });
      for (final a in p.createdAdvances ?? const <String>[]) {
        deleteAdvance(a);
      }
    }
    sheet
      ..payments = null
      ..paidDay = null
      ..paidAccountId = null;
  }

  /// Corrects one receipt: all are taken back and applied again in the same order.
  void updateClaimPayment(
    String claimId,
    String paymentId,
    String accountId,
    String day,
    int amountMinor, {
    String? note,
  }) {
    _checkAmount(amountMinor);
    _replayClaimPayments(claimId, paymentId, note, (p) {
      p
        ..accountId = accountId
        ..dayKey = day
        ..amountMinor = amountMinor;
      return true;
    });
  }

  void deleteClaimPayment(String claimId, String paymentId) =>
      _replayClaimPayments(claimId, paymentId, null, (_) => false);

  /// The note on the cash entry of a receipt.
  String claimPaymentNote(String claimId, String paymentId) => transaction('claim-$claimId-$paymentId')?.note ?? '';

  void _replayClaimPayments(String claimId, String paymentId, String? note, bool Function(ClaimPayment) change) {
    atomic((b) {
      final sheet = b.claims.where((c) => c.id == claimId).firstOrNull;
      if (sheet == null || !(sheet.payments ?? const []).any((p) => p.id == paymentId)) {
        throw CoreError('找不到入帳紀錄');
      }
      final notes = <String, String>{};
      final payments = <ClaimPayment>[];
      for (final p in sheet.payments!) {
        notes[p.id] = b.claimPaymentNote(claimId, p.id);
        if (p.id == paymentId) {
          if (!change(p)) continue;
          if (note != null) notes[p.id] = note;
        }
        payments.add(p);
      }
      if (payments.fold(0, (a, p) => satAdd(a, p.amountMinor)) > b.claimTotal(sheet)) {
        throw CoreError('入帳金額不可超過剩餘未收');
      }
      b._revertClaimPayments(sheet);
      for (final p in payments) {
        b.payClaim(
          id: claimId,
          accountId: p.accountId,
          day: p.dayKey,
          amountMinor: p.amountMinor,
          advanceIds: (p.advances ?? const <String, int>{}).keys.toList()..sort(),
          paymentId: p.id,
          note: notes[p.id],
        );
      }
    });
  }

  void deleteClaim(String id) => atomic((b) {
    final sheet = b.claims.where((c) => c.id == id).firstOrNull;
    if (sheet == null) return;
    b._revertClaimPayments(sheet);
    b.claims.removeWhere((c) => c.id == id);
  });

  /// SMB counts every expense still waiting to be reimbursed, on a sheet or not.
  int unreimbursedMinor(String ledgerId) =>
      pendingReimbursements(ledgerId).fold(0, (a, t) => satAdd(a, claimableMinor(t)));
}
