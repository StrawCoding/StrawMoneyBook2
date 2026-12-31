/// 借貸: lending and borrowing, grouped by person.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/ledger_book.dart';
import '../scope.dart';
import '../widgets/kit.dart';

class LoansScreen extends StatefulWidget {
  const LoansScreen({super.key, this.lend = true});
  final bool lend;

  @override
  State<LoansScreen> createState() => _LoansScreenState();
}

class _LoansScreenState extends State<LoansScreen> {
  late var _lend = widget.lend;
  var _finished = false;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final totals = store.book.loanTotals(store.activeLedgerId);
    final names = <String, List<Loan>>{};
    for (final loan in store.loans.where((l) => l.isLend == _lend && (l.status == LoanStatus.settled) == _finished)) {
      (names[loan.counterparty] ??= []).add(loan);
    }
    void add() => context.push(LoanForm(isLend: _lend), dialog: true);
    return SmbPage(
      title: T('借貸清單'),
      actions: [IconButton(tooltip: T('新增借貸'), onPressed: add, icon: const Icon(Icons.add))],
      children: [
        SmbSection(
          title: T('概覽'),
          children: [
            EntryRow(title: T('應收'), amount: MoneyFormat.text(totals.receivable)),
            EntryRow(title: T('應付'), amount: MoneyFormat.text(totals.payable)),
          ],
        ),
        SmbSection(
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Segments([(true, T('借出')), (false, T('借入'))], _lend, onChanged: (v) => setState(() => _lend = v)),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Segments(
                [(false, T('進行中')), (true, T('已結束'))],
                _finished,
                onChanged: (v) => setState(() => _finished = v),
              ),
            ),
          ],
        ),
        if (names.isEmpty)
          EmptyState(
            _finished ? T('目前沒有已結束借貸') : T('目前沒有進行中借貸'),
            icon: 'fa-hand-holding-dollar',
            action: _finished ? null : T('新增借貸'),
            onAction: add,
          )
        else
          SmbSection(
            children: [
              for (final MapEntry(key: name, value: mine) in names.entries)
                EntryRow(
                  title: name,
                  detail: T('{0} 筆', [mine.length]),
                  amount: MoneyFormat.text(mine.fold<int>(0, (s, l) => s + l.remainingMinor)),
                  chevron: true,
                  onTap: () => context.push(CounterpartyScreen(name: name, isLend: _lend)),
                ),
            ],
          ),
      ],
    );
  }
}

class CounterpartyScreen extends StatelessWidget {
  const CounterpartyScreen({super.key, required this.name, required this.isLend});
  final String name;
  final bool isLend;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final mine = store.loans.where((l) => l.counterparty == name && l.isLend == isLend).toList();
    final open = mine.where((l) => l.status != LoanStatus.settled).toList();
    final done = mine.where((l) => l.status == LoanStatus.settled).toList();
    final remaining = open.fold<int>(0, (s, l) => s + l.remainingMinor);

    Widget row(Loan loan) => EntryRow(
      title: loan.dayKey,
      detail: store.accountName(loan.accountId) + (loan.dueDay == null ? '' : T(' · 到期 {0}', [loan.dueDay])),
      amount: MoneyFormat.text(loan.principalMinor),
      caption: loan.status == LoanStatus.settled ? T('已結清') : T('剩餘 {0}', [MoneyFormat.text(loan.remainingMinor)]),
      chevron: true,
      onTap: () => context.push(LoanScreen(loan.id)),
    );

    return SmbPage(
      title: name,
      actions: [
        IconButton(
          tooltip: T('新增借貸'),
          onPressed: () => context.push(LoanForm(isLend: isLend, name: name), dialog: true),
          icon: const Icon(Icons.add),
        ),
      ],
      children: [
        SmbCard(child: InfoRow(isLend ? T('該人欠你') : T('你欠該人'), MoneyFormat.text(remaining))),
        if (remaining > 0)
          WideButton(
            isLend ? T('批量收回') : T('批量歸還'),
            onPressed: () =>
                context.push(RepayForm.batch(name: name, isLend: isLend, remaining: remaining), dialog: true),
          ),
        if (open.isNotEmpty) SmbSection(title: T('進行中'), children: [for (final l in open) row(l)]),
        if (done.isNotEmpty) SmbSection(title: T('已結束'), children: [for (final l in done) row(l)]),
      ],
    );
  }
}

class LoanScreen extends StatelessWidget {
  const LoanScreen(this.loanId, {super.key});
  final String loanId;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final loan = store.loans.where((l) => l.id == loanId).firstOrNull;
    if (loan == null) return SmbPage(title: T('借貸明細'), children: [EmptyState(T('找不到借貸資料'))]);

    void run(void Function(LedgerBook) change) => store.run(change);

    return SmbPage(
      title: T('借貸明細'),
      children: [
        SmbCard(
          child: Column(
            children: [
              InfoRow(loan.isLend ? T('借出（應收）') : T('借入（應付）'), loan.counterparty),
              InfoRow(T('本金'), MoneyFormat.text(loan.principalMinor)),
              if (loan.presetInterest > 0) InfoRow(T('預設利息'), MoneyFormat.text(loan.presetInterest)),
              InfoRow(T('入帳帳戶'), store.accountName(loan.accountId)),
              InfoRow(T('開始日期'), loan.dayKey),
              if (loan.dueDay case final due?) InfoRow(T('到期日'), due),
              InfoRow(
                T('已還本金 / 利息'),
                '${MoneyFormat.text(loan.paidPrincipalMinor)} / ${MoneyFormat.text(loan.paidInterestMinor)}',
              ),
              InfoRow(T('剩餘'), MoneyFormat.text(loan.remainingMinor)),
              if (loan.voided == true) InfoRow(T('狀態'), T('已作廢')),
              if (loan.note.isNotEmpty) InfoRow(T('備註'), loan.note),
            ],
          ),
        ),
        SmbSection(
          title: loan.isLend ? T('收回紀錄（點一下修改）') : T('歸還紀錄（點一下修改）'),
          children: [
            if (loan.payments.isEmpty) EntryRow(title: T('無')),
            for (final p in loan.payments)
              EntryRow(
                title: p.dayKey,
                detail:
                    store.accountName(p.accountId) +
                    (p.interestMinor > 0 ? T(' · 利息 {0}', [MoneyFormat.text(p.interestMinor)]) : ''),
                amount: MoneyFormat.text(p.amountMinor),
                chevron: true,
                onTap: () => context.push(RepayForm(loan: loan, payment: p), dialog: true),
              ),
          ],
        ),
        if (loan.voided == true)
          WideButton(T('復原作廢'), secondary: true, onPressed: () => run((b) => b.setLoanVoided(loanId, false)))
        else ...[
          if (loan.status != LoanStatus.settled) ...[
            WideButton(
              loan.isLend ? T('收回') : T('歸還'),
              onPressed: () => context.push(RepayForm(loan: loan), dialog: true),
            ),
            WideButton(
              T('完成借貸'),
              secondary: true,
              onPressed: () async {
                if (await confirm(context, T('完成借貸'), message: T('剩餘金額不再追討。'), destructive: false)) {
                  run((b) => b.setLoanClosed(loanId, true));
                }
              },
            ),
          ] else if (loan.closed == true)
            WideButton(T('恢復借貸'), secondary: true, onPressed: () => run((b) => b.setLoanClosed(loanId, false))),
          WideButton(
            T('變更本金／入帳帳戶／到期日'),
            secondary: true,
            onPressed: () => context.push(LoanEditForm(loan), dialog: true),
          ),
          WideButton(
            T('作廢借貸'),
            destructive: true,
            onPressed: () async {
              if (await confirm(context, T('作廢借貸'))) run((b) => b.setLoanVoided(loanId, true));
            },
          ),
        ],
        WideButton(
          T('刪除借貸'),
          destructive: true,
          onPressed: () async {
            if (!await confirm(context, T('刪除這筆借貸？相關的金流紀錄會一併刪除。'), action: T('刪除'))) return;
            if (!context.mounted) return;
            final navigator = Navigator.of(context);
            if (store.run((b) => b.deleteLoan(loanId))) navigator.pop();
          },
        ),
      ],
    );
  }
}

class LoanForm extends StatefulWidget {
  const LoanForm({super.key, required this.isLend, this.name = ''});
  final bool isLend;
  final String name;

  @override
  State<LoanForm> createState() => _LoanFormState();
}

class _LoanFormState extends State<LoanForm> {
  late var _lend = widget.isLend;
  late final _person = TextEditingController(text: widget.name);
  final _amount = TextEditingController(), _interest = TextEditingController(), _note = TextEditingController();
  var _account = '';
  CivilDate? _day, _due;

  @override
  void dispose() {
    for (final c in [_person, _amount, _interest, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final day = _day ?? store.today;
    return FormPage(
      title: T('新增借貸'),
      onSave: () {
        final value = positiveMinor(_amount.text);
        if (value == null) return T('請輸入大於 0 的本金');
        final extra = _interest.text.trim().isEmpty ? 0 : positiveMinor(_interest.text);
        if (extra == null) return T('利息格式錯誤');
        if (_account.isEmpty) return T('請選擇帳戶');
        final ok = store.run(
          (b) => b.addLoan(
            ledgerId: store.activeLedgerId,
            counterparty: _person.text,
            isLend: _lend,
            principalMinor: value,
            presetInterestMinor: extra,
            dayKey: '$day',
            dueDay: _due?.toString(),
            accountId: _account,
            note: _note.text,
          ),
        );
        return ok ? null : store.takeError();
      },
      builder: (context) => [
        Segments([(true, T('借出')), (false, T('借入'))], _lend, onChanged: (v) => setState(() => _lend = v)),
        Field(T('對象名稱'), _person),
        Field(T('本金（元）'), _amount, number: true),
        Field(T('預設利息（元，可選）'), _interest, number: true),
        SmbSection(
          children: [
            PickerRow(
              T('入帳帳戶'),
              _account,
              accountGroups(store.activeAccounts),
              onChanged: (v) => setState(() => _account = v),
            ),
            DayRow(T('開始日期'), day, onChanged: (v) => setState(() => _day = v)),
            SwitchRow(T('到期日'), _due != null, onChanged: (on) => setState(() => _due = on ? day : null)),
            if (_due case final due?) DayRow(T('到期日（可選）'), due, onChanged: (v) => setState(() => _due = v)),
          ],
        ),
        Field(T('備註'), _note),
      ],
    );
  }
}

/// Records money coming back: on one loan, on a person's loans at once, or correcting an earlier record.
class RepayForm extends StatefulWidget {
  const RepayForm({super.key, required Loan this.loan, this.payment}) : name = '', isLend = true, remaining = 0;
  const RepayForm.batch({super.key, required this.name, required this.isLend, required this.remaining})
    : loan = null,
      payment = null;

  final Loan? loan;
  final LoanPayment? payment;
  final String name;
  final bool isLend;
  final int remaining;

  @override
  State<RepayForm> createState() => _RepayFormState();
}

class _RepayFormState extends State<RepayForm> {
  late final _amount = TextEditingController(
    text: widget.payment == null ? '' : MoneyFormat.editable(widget.payment!.amountMinor),
  );
  late var _account = widget.payment?.accountId ?? widget.loan?.accountId ?? '';
  late var _day = CivilDate.tryParse(widget.payment?.dayKey ?? '');

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final loan = widget.loan, payment = widget.payment;
    final lend = loan?.isLend ?? widget.isLend;
    final day = _day ?? store.today;
    final value = positiveMinor(_amount.text);
    final title = payment != null
        ? T('修改紀錄')
        : loan == null
        ? (lend ? T('批量收回') : T('批量歸還'))
        : (lend ? T('收回') : T('歸還'));
    return FormPage(
      title: title,
      onSave: () {
        if (value == null) return T('請輸入大於 0 的金額');
        if (_account.isEmpty) return T('請選擇帳戶');
        final ok = store.run((b) {
          if (loan == null) {
            b.repayLoans(store.activeLedgerId, widget.name, widget.isLend, value, '$day', _account);
          } else if (payment == null) {
            b.repayLoan(loan.id, value, '$day', _account);
          } else {
            b.updateLoanPayment(loan.id, payment.id, value, '$day', _account);
          }
        });
        return ok ? null : store.takeError();
      },
      builder: (context) => [
        Field(
          loan != null && payment == null
              ? T('金額（剩餘 {0}）', [MoneyFormat.text(loan.remainingMinor)])
              : loan == null
              ? T('金額（最多 {0}）', [MoneyFormat.text(widget.remaining)])
              : T('金額'),
          _amount,
          number: true,
          onChanged: (_) => setState(() {}),
        ),
        if (loan != null && payment == null && value != null && value > loan.principalRemainingMinor)
          Text(
            T('超過剩餘本金的 {0} 將計為利息', [MoneyFormat.text(value - loan.principalRemainingMinor)]),
            style: TextStyle(color: context.smb.muted, fontSize: 12.5),
          ),
        if (loan == null) Text(T('由較早的借貸先抵扣'), style: TextStyle(color: context.smb.muted, fontSize: 12.5)),
        SmbSection(
          children: [
            PickerRow(
              T('帳戶'),
              _account,
              accountGroups(store.activeAccounts),
              onChanged: (v) => setState(() => _account = v),
            ),
            DayRow(T('日期'), day, onChanged: (v) => setState(() => _day = v)),
          ],
        ),
        if (loan != null && payment != null)
          WideButton(
            T('刪除這筆紀錄'),
            destructive: true,
            onPressed: () async {
              if (!await confirm(context, T('刪除這筆紀錄'), action: T('刪除')) || !context.mounted) return;
              final navigator = Navigator.of(context);
              if (store.run((b) => b.deleteLoanPayment(loan.id, payment.id))) {
                navigator.pop();
              } else {
                await alert(context, T('錯誤'), store.takeError());
              }
            },
          ),
      ],
    );
  }
}

class LoanEditForm extends StatefulWidget {
  const LoanEditForm(this.loan, {super.key});
  final Loan loan;

  @override
  State<LoanEditForm> createState() => _LoanEditFormState();
}

class _LoanEditFormState extends State<LoanEditForm> {
  late final _amount = TextEditingController(text: MoneyFormat.editable(widget.loan.principalMinor));
  late var _account = widget.loan.accountId;
  late var _due = CivilDate.tryParse(widget.loan.dueDay ?? '');

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return FormPage(
      title: T('變更借貸'),
      onSave: () {
        final value = positiveMinor(_amount.text);
        if (value == null) return T('請輸入大於 0 的本金');
        final ok = store.run((b) => b.updateLoan(widget.loan.id, value, _account, _due?.toString()));
        return ok ? null : store.takeError();
      },
      builder: (context) => [
        Field(T('本金（元）'), _amount, number: true),
        SmbSection(
          children: [
            PickerRow(
              T('入帳帳戶'),
              _account,
              accountGroups(store.activeAccounts),
              onChanged: (v) => setState(() => _account = v),
            ),
            SwitchRow(T('到期日'), _due != null, onChanged: (on) => setState(() => _due = on ? store.today : null)),
            if (_due case final due?) DayRow(T('到期日'), due, onChanged: (v) => setState(() => _due = v)),
          ],
        ),
      ],
    );
  }
}
