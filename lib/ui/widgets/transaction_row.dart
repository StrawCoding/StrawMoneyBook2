import 'package:material_ui/material_ui.dart';

import '../../core/ledger_book.dart';
import '../screens/entry.dart';
import '../scope.dart';
import 'kit.dart';

/// One transaction, the same everywhere it is listed.
class TransactionRow extends StatelessWidget {
  const TransactionRow(
    this.tx, {
    super.key,
    this.showsDay = true,
    this.history,
    this.historyAccountId,
    this.selected,
    this.onTap,
    this.onLongPress,
    this.inset = true,
  });

  /// Off inside a card, which has its own padding.
  final bool inset;
  final Transaction tx;
  final bool showsDay;

  /// On an account's page: the change to that account and its balance afterwards.
  final AccountHistoryRow? history;
  final String? historyAccountId;
  final bool? selected;

  /// Opens the editor when not given.
  final VoidCallback? onTap, onLongPress;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final transfer = tx.kind == TransactionKind.transfer;
    final shown = history?.changeMinor ?? tx.amountMinor;
    final account = historyAccountId ?? tx.accountId;
    final currency = store.book.account(account)?.currencyCode;
    final prefix = currency == null || currency == 'TWD' ? '' : '$currency ';
    final title = store.titleOf(tx);
    final detail = [if (showsDay) tx.dayKey, ?tx.time, if (tx.note.isNotEmpty) tx.note].join('  ');
    return EntryRow(
      icon: transfer ? 'fa-arrow-right-arrow-left' : store.categoryIcon(tx.categoryId),
      title: title,
      detail: detail,
      amount: '$prefix${MoneyFormat.text(shown, signed: history != null || !transfer)}',
      amountColor: transfer && history == null ? theme.muted : (shown < 0 ? theme.danger : theme.ok),
      caption: history != null
          ? T('餘額 {0}', ['$prefix${MoneyFormat.text(history!.balanceAfterMinor)}'])
          : store.accountLabel(tx),
      selected: selected,
      onTap: onTap ?? () => context.push(EntryScreen(editing: tx), dialog: true),
      onLongPress: onLongPress,
      inset: inset,
    );
  }
}

/// One transaction as a card, shared by the calendar, search and an account's history.
class TransactionCard extends StatelessWidget {
  const TransactionCard(this.tx, {super.key, this.history, this.historyAccountId, this.onTap});
  final Transaction tx;
  final AccountHistoryRow? history;
  final String? historyAccountId;

  /// Opens the editor when not given.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => SmbCard(
    onTap: onTap ?? () => context.push(EntryScreen(editing: tx), dialog: true),
    child: IgnorePointer(
      child: TransactionRow(tx, inset: false, history: history, historyAccountId: historyAccountId),
    ),
  );
}
