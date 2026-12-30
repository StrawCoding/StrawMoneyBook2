/// 訂閱追蹤: each due date records an expense by itself.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/ledger_book.dart';
import '../scope.dart';
import '../widgets/kit.dart';
import '../widgets/schedule.dart';

class SubscriptionsScreen extends StatelessWidget {
  const SubscriptionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    void add() => context.push(const SubscriptionForm(), dialog: true);
    return SmbPage(
      title: T('訂閱追蹤'),
      actions: [IconButton(tooltip: T('新增訂閱'), onPressed: add, icon: const Icon(Icons.add))],
      children: [
        if (store.subscriptions.isEmpty)
          EmptyState(T('還沒有訂閱項目'), icon: 'fa-clock-rotate-left', action: T('新增訂閱'), onAction: add)
        else
          SmbSection(
            children: [
              for (final sub in store.subscriptions)
                EntryRow(
                  icon: store.categoryIcon(sub.categoryId),
                  title: sub.name,
                  detail: sub.rule.paused ? T('已暫停') : T('下次扣款 {0}', [sub.rule.next(store.today) ?? '-']),
                  notes: [if (sub.accountId.isEmpty || sub.categoryId.isEmpty) T('缺少帳戶或分類，請點開補上')],
                  noteColor: context.smb.danger,
                  amount: MoneyFormat.text(sub.amountMinor),
                  onTap: () => context.push(SubscriptionForm(subscription: sub), dialog: true),
                ),
            ],
          ),
      ],
    );
  }
}

class SubscriptionForm extends StatefulWidget {
  const SubscriptionForm({super.key, this.subscription});
  final Subscription? subscription;

  @override
  State<SubscriptionForm> createState() => _SubscriptionFormState();
}

class _SubscriptionFormState extends State<SubscriptionForm> {
  late final _sub = widget.subscription;
  late final _name = TextEditingController(text: _sub?.name ?? '');
  late final _amount = TextEditingController(text: _sub == null ? '' : MoneyFormat.editable(_sub.amountMinor));
  late final _note = TextEditingController(text: _sub?.note ?? '');
  late var _account = _sub?.accountId ?? '';
  late var _category = _sub?.categoryId ?? '';
  ScheduleDraft? _draft;

  @override
  void dispose() {
    for (final c in [_name, _amount, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final draft = _draft ??= ScheduleDraft(store.today, _sub?.rule);
    return FormPage(
      title: _sub == null ? T('新增訂閱') : T('編輯訂閱'),
      onSave: () {
        final minor = positiveMinor(_amount.text);
        if (minor == null) return T('請輸入大於 0 的金額');
        if (_account.isEmpty || _category.isEmpty) return T('請選擇帳戶與分類');
        final saved = Subscription(
          id: _sub?.id ?? newId(),
          ledgerId: store.activeLedgerId,
          name: _name.text,
          amountMinor: minor,
          accountId: _account,
          categoryId: _category,
          note: _note.text,
          rule: draft.rule(previous: _sub?.rule, today: store.today),
        );
        final ok = store.run((b) => b.saveSubscription(saved));
        return ok ? null : store.takeError();
      },
      builder: (context) => [
        Field(T('名稱'), _name),
        Field(T('金額'), _amount, number: true),
        SmbSection(
          children: [
            PickerRow(
              T('帳戶'),
              _account,
              accountGroups(store.activeAccounts),
              onChanged: (v) => setState(() => _account = v),
            ),
            PickerRow(
              T('分類'),
              _category,
              categoryGroups(store.categories(CategoryKind.expense)),
              onChanged: (v) => setState(() => _category = v),
            ),
          ],
        ),
        Field(T('備註（選填）'), _note),
        ScheduleSection(draft, onChanged: () => setState(() {})),
        if (_sub == null)
          Text(T('開始日期若在過去，儲存後會補記到今天為止的每一期。'), style: TextStyle(color: context.smb.muted, fontSize: 12.5))
        else
          WideButton(
            T('刪除訂閱'),
            destructive: true,
            onPressed: () async {
              if (!await confirm(context, T('刪除訂閱'), action: T('刪除')) || !context.mounted) return;
              if (store.run((b) => b.deleteSubscription(_sub.id))) Navigator.pop(context);
            },
          ),
      ],
    );
  }
}
