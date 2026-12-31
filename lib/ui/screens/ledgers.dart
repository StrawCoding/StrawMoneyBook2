/// 帳本管理.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/ledger_book.dart';
import '../scope.dart';
import '../widgets/kit.dart';

class LedgersScreen extends StatelessWidget {
  const LedgersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return SmbPage(
      title: T('帳本'),
      large: true,
      actions: [
        IconButton(
          tooltip: T('新增帳本'),
          onPressed: () => context.push(const LedgerForm(), dialog: true),
          icon: const Icon(Icons.add),
        ),
      ],
      children: [
        SmbSection(
          children: [
            for (final ledger in store.book.ledgers)
              EntryRow(
                icon: 'fa-book',
                title: ledger.name,
                detail: ledger.id == store.activeLedgerId ? T('使用中') : '',
                chevron: true,
                onTap: () => context.push(LedgerForm(ledger: ledger), dialog: true),
              ),
          ],
        ),
        WideButton(T('新增帳本'), onPressed: () => context.push(const LedgerForm(), dialog: true)),
      ],
    );
  }
}

class LedgerForm extends StatefulWidget {
  const LedgerForm({super.key, this.ledger});
  final Ledger? ledger;

  @override
  State<LedgerForm> createState() => _LedgerFormState();
}

class _LedgerFormState extends State<LedgerForm> {
  late final _name = TextEditingController(text: widget.ledger?.name ?? '');

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final ledger = widget.ledger;
    return FormPage(
      title: ledger == null ? T('新增帳本') : T('編輯帳本'),
      onSave: () {
        final ok = ledger == null
            ? store.addLedger(_name.text)
            : store.run((b) => b.renameLedger(ledger.id, _name.text));
        return ok ? null : store.takeError();
      },
      builder: (context) => [
        Field(T('名稱'), _name),
        if (ledger != null && ledger.id != store.activeLedgerId)
          WideButton(
            T('切換到這本'),
            secondary: true,
            onPressed: () {
              store.selectLedger(ledger.id);
              Navigator.pop(context);
            },
          ),
        if (ledger != null && store.book.ledgers.length > 1)
          WideButton(
            T('刪除帳本'),
            destructive: true,
            onPressed: () async {
              if (!await confirm(context, T('刪除「{0}」和裡面的全部資料？無法復原。', [ledger.name]), action: T('刪除'))) return;
              if (!context.mounted) return;
              if (store.run((b) => b.deleteLedger(ledger.id))) Navigator.pop(context);
            },
          ),
      ],
    );
  }
}
