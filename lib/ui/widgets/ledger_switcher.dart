/// The open ledger, and the way to another.
library;

import 'package:material_ui/material_ui.dart';

import '../scope.dart';
import 'kit.dart';

class LedgerSwitcher extends StatelessWidget {
  const LedgerSwitcher({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return PopupMenuButton<String>(
      tooltip: T('帳本'),
      onSelected: store.selectLedger,
      itemBuilder: (_) => [for (final l in store.book.ledgers) PopupMenuItem(value: l.id, child: Text(l.name))],
      child: Chip(
        avatar: Fa('fa-book', size: 14, color: context.smb.primary),
        label: Text(store.activeLedgerName),
        deleteIcon: const Icon(Icons.expand_more, size: 16),
      ),
    );
  }
}
