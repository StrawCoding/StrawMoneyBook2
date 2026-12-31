/// The open ledger, and the way to another.
library;

import 'package:material_ui/material_ui.dart';

import '../scope.dart';
import 'kit.dart';

class LedgerSwitcher extends StatelessWidget {
  const LedgerSwitcher({super.key, this.bar = false});

  /// In a navigation bar, whose capsule is the background.
  final bool bar;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final label = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(CupertinoIcons.book, size: bar ? 19 : 17, color: theme.text),
        const SizedBox(width: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 120),
          child: Text(
            store.activeLedgerName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: theme.text, fontSize: bar ? 17 : 15, fontWeight: bar ? null : FontWeight.w600),
          ),
        ),
      ],
    );
    return PopupMenuButton<String>(
      tooltip: T('帳本'),
      onSelected: store.selectLedger,
      itemBuilder: (_) => [for (final l in store.book.ledgers) PopupMenuItem(value: l.id, child: Text(l.name))],
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: bar ? 14 : 12, vertical: bar ? 0 : 6),
        decoration: bar ? null : ShapeDecoration(color: theme.button, shape: const StadiumBorder()),
        child: bar ? Center(widthFactor: 1, child: label) : label,
      ),
    );
  }
}
