/// AI 記帳 (on-device rules): type, check what was recognised, then create.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/ledger_book.dart';
import '../../core/membership.dart';
import '../scope.dart';
import '../widgets/kit.dart';
import 'root.dart';

/// Pops true when everything recognised was saved.
class TextEntryScreen extends StatefulWidget {
  const TextEntryScreen({super.key});

  @override
  State<TextEntryScreen> createState() => _TextEntryScreenState();
}

class _TextEntryScreenState extends State<TextEntryScreen> {
  final _text = TextEditingController();
  var _drafts = <TextDraft>[];
  String? _message;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _recognise() {
    FocusScope.of(context).unfocus();
    final store = context.store;
    final membership = context.services.membership;
    final today = '${store.today}';
    setState(() {
      if (!membership.canUseAI(today)) {
        _message = L(MembershipFeature.aiBookkeeping.limitMessage) + T('。可到「設定 → 會員權益」升級。');
        return;
      }
      _drafts = store.book.parseEntries(_text.text, store.activeLedgerId, store.today);
      // Text with nothing in it costs no use.
      if (_drafts.isNotEmpty) membership.countAI(today);
      _message = _drafts.isEmpty ? T('沒有辨識到金額') : null;
    });
  }

  void _create() {
    final store = context.store;
    final left = <TextDraft>[];
    String? error;
    for (final d in _drafts) {
      final ok = store.saveTransaction(
        kind: d.kind,
        accountId: d.accountId,
        peerAccountId: d.peerAccountId,
        categoryId: d.categoryId,
        amountMajor: d.amountMinor / 100,
        dayKey: d.dayKey,
        extras: TransactionExtras(
          note: d.note,
          includeInBudget: d.includeInBudget,
          includeInAnalysis: d.includeInAnalysis,
          isReimbursable: d.isReimbursable,
        ),
      );
      if (!ok) {
        left.add(d);
        error = store.takeError();
      }
    }
    if (left.isEmpty) {
      homeRequests.value++;
      Navigator.pop(context, true);
    } else {
      setState(() {
        _drafts = left;
        _message = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    return SmbPage(
      title: T('AI 記帳'),
      children: [
        Field(T('輸入內容'), _text, lines: 6),
        Text(T('例：昨天午餐120 現金。一行一筆。在本機依規則辨識，內容不會傳出手機。'), style: TextStyle(color: theme.muted, fontSize: 12.5)),
        WideButton(T('辨識'), onPressed: _recognise),
        if (_message != null) Text(_message!, style: TextStyle(color: theme.muted)),
        if (_drafts.isNotEmpty) ...[
          SmbSection(
            title: T('辨識結果（按叉號移除）'),
            children: [
              for (final d in _drafts)
                Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: EntryRow(
                            icon: d.kind == TransactionKind.transfer
                                ? 'fa-arrow-right-arrow-left'
                                : store.categoryIcon(d.categoryId),
                            title: switch (d.kind) {
                              TransactionKind.transfer => T('轉帳 → {0}', [store.accountName(d.peerAccountId)]),
                              TransactionKind.income => T('收入 · {0}', [store.categoryName(d.categoryId)]),
                              _ => T('支出 · {0}', [store.categoryName(d.categoryId)]),
                            },
                            detail: '${d.dayKey} · ${store.accountName(d.accountId)}',
                            amount: MoneyFormat.text(d.amountMinor),
                            amountColor: d.kind == TransactionKind.transfer
                                ? theme.muted
                                : (d.kind == TransactionKind.expense ? theme.danger : theme.ok),
                          ),
                        ),
                        IconButton(
                          tooltip: T('移除'),
                          onPressed: () => setState(() => _drafts.remove(d)),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    if (d.kind == TransactionKind.expense)
                      SwitchRow(
                        T('可報銷'),
                        d.isReimbursable,
                        onChanged: (on) {
                          setState(() {
                            final category = store.book.category(d.categoryId);
                            final profile = category == null ? null : CategoryProfile.of(category);
                            d.isReimbursable = on;
                            d.includeInBudget = !on && (profile?.defaultInBudget ?? true);
                            d.includeInAnalysis = !on && (profile?.defaultInAnalysis ?? true);
                          });
                        },
                      ),
                  ],
                ),
            ],
          ),
          WideButton(T('建立 {0} 筆', [_drafts.length]), onPressed: _create),
        ],
      ],
    );
  }
}
