/// The open ledger, and the way to another.
library;

import 'package:material_ui/material_ui.dart';

import '../scope.dart';
import 'kit.dart';

class LedgerSwitcher extends StatelessWidget {
  const LedgerSwitcher({super.key, this.iconOnly = false});

  /// In a navigation bar, just the book.
  final bool iconOnly;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return PopupMenuButton<String>(
      tooltip: T('帳本'),
      onSelected: store.selectLedger,
      itemBuilder: (_) => [for (final l in store.book.ledgers) PopupMenuItem(value: l.id, child: Text(l.name))],
      child: iconOnly
          ? SizedBox.square(
              dimension: 42,
              child: Center(child: Fa('fa-book', size: 20, color: context.smb.text)),
            )
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: ShapeDecoration(color: context.smb.button, shape: const StadiumBorder()),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Fa('fa-book', size: 14, color: context.smb.text),
                  const SizedBox(width: 6),
                  Text(
                    store.activeLedgerName,
                    style: TextStyle(color: context.smb.text, fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
    );
  }
}
