part of '../ledger_book.dart';

extension Loans on LedgerBook {
  ({int receivable, int payable}) loanTotals(String ledgerId) {
    var receivable = 0, payable = 0;
    for (final l in loans.where((l) => l.ledgerId == ledgerId)) {
      if (l.isLend) {
        receivable = satAdd(receivable, l.remainingMinor);
      } else {
        payable = satAdd(payable, l.remainingMinor);
      }
    }
    return (receivable: receivable, payable: payable);
  }

  void _requireLoanAccount(String accountId) {
    if (jars.any((j) => j.id == accountId)) throw CoreError('存錢罐不可直接作為借貸帳戶');
  }

  void _postOpening(Loan loan) => _upsertAdjust(
    'loan-${loan.id}',
    loan.ledgerId,
    loan.accountId,
    LoanPolicy.openPrincipal(loan.isLend, loan.principalMinor),
    loan.dayKey,
    '${loan.isLend ? '借出' : '借入'} ${loan.counterparty}',
  );

  void addLoan({
    String? id,
    required String ledgerId,
    required String counterparty,
    required bool isLend,
    required int principalMinor,
    int presetInterestMinor = 0,
    required String dayKey,
    String? dueDay,
    required String accountId,
    String note = '',
  }) {
    final name = LedgerBook.cleanName(counterparty);
    _checkAmount(principalMinor);
    if (presetInterestMinor < 0 || presetInterestMinor > LedgerBook.maxAmountMinor) throw CoreError('金額超過上限');
    _requireLoanAccount(accountId);
    final loan = Loan(
      id: id ?? newId(),
      ledgerId: ledgerId,
      counterparty: name,
      isLend: isLend,
      principalMinor: principalMinor,
      dayKey: dayKey,
      accountId: accountId,
      note: note,
      presetInterestMinor: presetInterestMinor > 0 ? presetInterestMinor : null,
      dueDay: dueDay,
    );
    _postOpening(loan);
    loans.add(loan);
  }

  Loan _loan(String id) => loans.where((l) => l.id == id).firstOrNull ?? (throw CoreError('找不到借貸'));

  void _addInterest(Loan loan, String id, String accountId, int interest, String dayKey) {
    if (interest <= 0) return;
    final kind = loan.isLend ? CategoryKind.income : CategoryKind.expense;
    final category = _ensureCategory(loan.ledgerId, '借貸利息', kind, 'fa-percent');
    transactions.add(
      Transaction(
        id: 'int-$id',
        ledgerId: loan.ledgerId,
        accountId: accountId,
        categoryId: category,
        kind: loan.isLend ? TransactionKind.income : TransactionKind.expense,
        amountMinor: loan.isLend ? interest : -interest,
        dayKey: dayKey,
        note: '借貸利息：${loan.counterparty}',
        includeInBudget: false,
        includeInAnalysis: false,
      ),
    );
  }

  /// Principal is paid first; anything above it counts as interest.
  void repayLoan(String loanId, int amountMinor, String dayKey, String accountId, {String? id}) {
    final paymentId = id ?? newId();
    final loan = _loan(loanId);
    _checkAmount(amountMinor);
    if (loan.status == LoanStatus.settled) throw CoreError('此借貸已結清');
    if (loan.presetInterest > 0 && amountMinor > loan.remainingMinor) {
      throw CoreError(LoanPolicy.overpaymentMessage);
    }
    _requireLoanAccount(accountId);
    final principal = min(amountMinor, loan.principalRemainingMinor);
    final interest = amountMinor - principal;
    _upsertAdjust(
      'pay-$paymentId',
      loan.ledgerId,
      accountId,
      LoanPolicy.repaymentPrincipal(loan.isLend, principal),
      dayKey,
      '${loan.isLend ? '收回' : '歸還'} ${loan.counterparty}',
    );
    _addInterest(loan, paymentId, accountId, interest, dayKey);
    loan.payments.add(
      LoanPayment(
        id: paymentId,
        dayKey: dayKey,
        accountId: accountId,
        principalMinor: principal,
        interestMinor: interest,
      ),
    );
  }

  static String _nameKey(String name) => name.toLowerCase().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).join(' ');

  static bool sameName(String a, String b) => _nameKey(a) == _nameKey(b);

  /// One amount spread over a counterparty's open loans, earliest first.
  void repayLoans(String ledgerId, String counterparty, bool isLend, int amountMinor, String dayKey, String accountId) {
    final open =
        loans
            .where(
              (l) =>
                  l.ledgerId == ledgerId &&
                  sameName(l.counterparty, counterparty) &&
                  l.isLend == isLend &&
                  l.status != LoanStatus.settled,
            )
            .toList()
          ..sort((a, b) => a.dayKey.compareTo(b.dayKey));
    _checkAmount(amountMinor);
    if (open.isEmpty) throw CoreError('找不到可批量處理的借貸');
    if (amountMinor > open.fold<int>(0, (a, l) => satAdd(a, l.remainingMinor))) throw CoreError('批量金額不可大於對象剩餘總額');
    atomic((b) {
      var left = amountMinor;
      for (final loan in open) {
        if (left <= 0) break;
        final part = min(left, loan.remainingMinor);
        b.repayLoan(loan.id, part, dayKey, accountId);
        left -= part;
      }
    });
  }

  void setLoanVoided(String id, bool voided) => _loan(id).voided = voided ? true : null;
  void setLoanClosed(String id, bool closed) => _loan(id).closed = closed ? true : null;

  void updateLoanPayment(String loanId, String paymentId, int amountMinor, String dayKey, String accountId) {
    final loan = _loan(loanId);
    if (loan.voided == true) throw CoreError('已作廢借貸不可修改還款');
    if (!loan.payments.any((p) => p.id == paymentId)) throw CoreError('找不到還款紀錄');
    final closed = loan.closed;
    atomic((b) {
      b.deleteLoanPayment(loanId, paymentId);
      b._loan(loanId).closed = null;
      b.repayLoan(loanId, amountMinor, dayKey, accountId, id: paymentId);
      b._resplit(b._loan(loanId));
      b._loan(loanId).closed = closed;
    });
  }

  void deleteLoanPayment(String loanId, String paymentId) {
    final loan = _loan(loanId);
    _removeTransaction('pay-$paymentId');
    _removeTransaction('int-$paymentId');
    loan.payments.removeWhere((p) => p.id == paymentId);
    _resplit(loan);
  }

  /// SMB derives the remaining debt from the total repaid, so principal is refilled first.
  void _resplit(Loan loan) {
    var principalLeft = loan.principalMinor;
    final ordered = [for (var i = 0; i < loan.payments.length; i++) (i, loan.payments[i])]
      ..sort((a, b) {
        final c = a.$2.dayKey.compareTo(b.$2.dayKey);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
    for (final (_, p) in ordered) {
      final principal = min(p.amountMinor, principalLeft);
      principalLeft -= principal;
      final interest = p.amountMinor - principal;
      if (principal == p.principalMinor) continue;
      p.principalMinor = principal;
      p.interestMinor = interest;
      _upsertAdjust(
        'pay-${p.id}',
        loan.ledgerId,
        p.accountId,
        LoanPolicy.repaymentPrincipal(loan.isLend, principal),
        p.dayKey,
        '${loan.isLend ? '收回' : '歸還'} ${loan.counterparty}',
      );
      _removeTransaction('int-${p.id}');
      _addInterest(loan, p.id, p.accountId, interest, p.dayKey);
    }
  }

  /// Changes the principal and/or the account the loan was booked into.
  void updateLoan(String id, int principalMinor, String accountId, String? dueDay) {
    final loan = _loan(id);
    _checkAmount(principalMinor);
    if (principalMinor < loan.paidPrincipalMinor) throw CoreError('本金不可小於已還本金');
    _requireLoanAccount(accountId);
    atomic((b) {
      final l = b._loan(id)
        ..principalMinor = principalMinor
        ..accountId = accountId
        ..dueDay = dueDay;
      b._postOpening(l);
      // Earlier repayments may now count as principal rather than interest.
      b._resplit(l);
    });
  }

  /// Removes the loan with every cash movement it created.
  void deleteLoan(String id) {
    final loan = loans.where((l) => l.id == id).firstOrNull;
    if (loan == null) return;
    _removeTransaction('loan-$id');
    for (final p in loan.payments) {
      _removeTransaction('pay-${p.id}');
      _removeTransaction('int-${p.id}');
    }
    loans.removeWhere((l) => l.id == id);
  }
}
