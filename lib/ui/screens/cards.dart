/// 信用卡: debt, limit use, statements and repayment.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/ledger_book.dart';
import '../scope.dart';
import '../widgets/kit.dart';
import '../widgets/transaction_row.dart';
import 'accounts.dart';

class CardsScreen extends StatelessWidget {
  const CardsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final cards = store.activeAccounts.where((a) => a.accountKind == AccountKind.credit).toList();
    void add() => context.push(const AccountForm(initialKind: AccountKind.credit), dialog: true);
    return SmbPage(
      title: T('信用卡'),
      actions: [IconButton(tooltip: T('新增信用卡'), onPressed: add, icon: const Icon(Icons.add))],
      children: [
        if (cards.isEmpty) EmptyState(T('還沒有信用卡'), icon: 'fa-credit-card', action: T('新增信用卡'), onAction: add),
        for (final account in cards)
          if (store.book.cardStatus(account.id, store.today) case final status?)
            SmbCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InkWell(
                    onTap: () => context.push(AccountScreen(account.id)),
                    child: Row(
                      children: [
                        IconBadge(accountIcon(account), size: 32),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(account.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                        ),
                        Text(
                          accountMoney(context, status.debtMinor, account.id),
                          style: amountStyle(theme.danger, 17, FontWeight.w700),
                        ),
                        Icon(Icons.chevron_right, color: theme.muted),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  if ((status.utilization, status.availableMinor) case (final ratio?, final available?)) ...[
                    Meter(ratio, label: T('額度使用率')),
                    InfoRow(T('額度使用率'), '${(ratio * 100).round()}%'),
                    InfoRow(T('可用額度'), accountMoney(context, available, account.id)),
                  ],
                  if (status.statementCloseDay case final close?) ...[
                    InfoRow(T('帳單（{0} 結帳）', [close]), accountMoney(context, status.statementBalanceMinor, account.id)),
                    InfoRow(T('尚未繳清'), accountMoney(context, status.remainingMinor, account.id)),
                    if (status.dueDay case final due?)
                      InfoRow(
                        status.isOverdue ? T('已逾期，繳款日') : T('繳款日'),
                        '$due',
                        color: status.isOverdue ? theme.danger : null,
                      ),
                  ] else
                    Text(T('在帳戶詳情設定結帳日後顯示帳單'), style: TextStyle(color: theme.muted, fontSize: 12.5)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (status.statementCloseDay != null) ...[
                        Expanded(
                          child: WideButton(
                            T('帳單紀錄'),
                            secondary: true,
                            onPressed: () => context.push(StatementsScreen(account.id)),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: WideButton(
                          T('繳款'),
                          onPressed: () => context.push(
                            CardPayForm(accountId: account.id, suggestedMinor: status.remainingMinor),
                            dialog: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

/// Every billing period with what is still unpaid; repayments settle the oldest first.
class StatementsScreen extends StatelessWidget {
  const StatementsScreen(this.accountId, {super.key});
  final String accountId;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final statements = store.book.cardStatements(accountId, store.today);
    final history = store.book.history(accountId);
    return SmbPage(
      title: T('帳單紀錄'),
      children: [
        if (statements.isEmpty) EmptyState(T('還沒有帳單'), icon: 'fa-file-invoice-dollar'),
        for (final s in statements)
          SmbCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  T('{0} 至 {1}{2}', [s.start, s.closeDay, s.isOpen ? T('（未出帳）') : '']),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                InfoRow(T('本期消費'), accountMoney(context, s.chargedMinor, accountId)),
                InfoRow(T('尚未繳清'), accountMoney(context, s.remainingMinor, accountId)),
                if (s.dueDay case final due?)
                  InfoRow(
                    s.isOverdue(store.today) ? T('已逾期，繳款日') : T('繳款日'),
                    '$due',
                    color: s.isOverdue(store.today) ? theme.danger : null,
                  ),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  shape: const Border(),
                  title: Text(T('明細 {0} 筆', [s.transactionIds.length]), style: const TextStyle(fontSize: 14)),
                  children: [
                    for (final row in history.where((r) => s.transactionIds.contains(r.transaction.id)))
                      TransactionRow(row.transaction, history: row, historyAccountId: accountId),
                  ],
                ),
                if (s.remainingMinor > 0 && !s.isOpen)
                  WideButton(
                    T('繳這期帳單'),
                    onPressed: () => context.push(
                      CardPayForm(
                        accountId: accountId,
                        suggestedMinor: s.remainingMinor,
                        statementClose: '${s.closeDay}',
                      ),
                      dialog: true,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Pays a card from another account; with [statementClose] the payment settles that bill.
class CardPayForm extends StatefulWidget {
  const CardPayForm({super.key, required this.accountId, required this.suggestedMinor, this.statementClose});
  final String accountId;
  final int suggestedMinor;
  final String? statementClose;

  @override
  State<CardPayForm> createState() => _CardPayFormState();
}

class _CardPayFormState extends State<CardPayForm> {
  late final _amount = TextEditingController(
    text: widget.suggestedMinor > 0 ? MoneyFormat.editable(widget.suggestedMinor) : '',
  );

  /// What the form itself put in; a typed amount is left alone.
  late var _filled = _amount.text;
  var _source = '';
  CivilDate? _day;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final day = _day ?? store.today;
    return FormPage(
      title: T('繳款'),
      saveLabel: T('繳款'),
      onSave: () {
        final value = positiveMinor(_amount.text);
        if (value == null) return T('金額格式錯誤');
        if (_source.isEmpty) return T('請選擇帳戶');
        final close = widget.statementClose;
        final ok = close != null
            ? store.run((b) => b.repayCard(widget.accountId, _source, value, '$day', close))
            : store.saveTransaction(
                kind: TransactionKind.transfer,
                accountId: _source,
                peerAccountId: widget.accountId,
                amountMajor: value / 100,
                dayKey: '$day',
                extras: TransactionExtras(note: T('繳款')),
              );
        return ok ? null : store.takeError();
      },
      builder: (context) => [
        SmbSection(
          children: [
            PickerRow(
              T('轉出帳戶'),
              _source,
              accountGroups(store.activeAccounts.where((a) => a.id != widget.accountId)),
              onChanged: (id) {
                setState(() {
                  _source = id;
                  // The amount is in the currency of the account paying.
                  double? rate(String accountId) =>
                      store.book.rateOf(store.book.account(accountId)?.currencyCode ?? 'TWD');
                  final card = rate(widget.accountId), paying = rate(id);
                  if (card == null || paying == null || paying <= 0 || _amount.text != _filled) return;
                  if (widget.suggestedMinor <= 0) return;
                  _filled = MoneyFormat.editable((widget.suggestedMinor * card / paying).round());
                  _amount.text = _filled;
                });
              },
            ),
            DayRow(T('日期'), day, onChanged: (v) => setState(() => _day = v)),
          ],
        ),
        Field(T('金額'), _amount, number: true),
      ],
    );
  }
}
