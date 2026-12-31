/// 搜尋交易, with choosing several to delete or change at once.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/ledger_book.dart';
import '../scope.dart';
import '../widgets/kit.dart';
import '../widgets/transaction_row.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _keyword = TextEditingController();
  var _useDates = false, _selecting = false;
  CivilDate? _from, _to;
  final _selected = <String>{};

  @override
  void dispose() {
    _keyword.dispose();
    super.dispose();
  }

  Future<void> _finish(int? skipped) async {
    final store = context.store;
    setState(_selected.clear);
    if (skipped == null) {
      await alert(context, T('錯誤'), store.takeError());
    } else if (skipped > 0) {
      await alert(context, T('有 {0} 筆類型不符或由其他功能管理，未變更', [skipped]));
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final from = _from ?? store.today, to = _to ?? store.today;
    final results = store.book.search(
      store.activeLedgerId,
      _keyword.text,
      from: _useDates ? from : null,
      to: _useDates ? to : null,
    );
    _selected.retainAll({for (final t in results) t.id});

    void toggle(String id) => setState(() => _selected.contains(id) ? _selected.remove(id) : _selected.add(id));

    // Inside the card, whose padding is the inset.
    Widget row(String title, Widget control) => Row(
      children: [
        Expanded(child: Text(title)),
        control,
      ],
    );
    Widget date(String title, CivilDate day, ValueChanged<CivilDate> set) => row(
      title,
      DateChip(
        DateChip.day(context, day),
        onTap: () async {
          final picked = await pickDay(context, day);
          if (picked != null) setState(() => set(picked));
        },
      ),
    );
    final filters = SmbCard(
      child: Column(
        spacing: 8,
        children: [
          TextField(
            controller: _keyword,
            autocorrect: false,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration.collapsed(hintText: T('搜尋備註、分類、帳戶或金額')),
          ),
          MergeSemantics(
            child: row(
              T('限定日期範圍'),
              Switch.adaptive(
                value: _useDates,
                onChanged: (v) => setState(() => _useDates = v),
                activeTrackColor: const Color(0xff30d158),
              ),
            ),
          ),
          if (_useDates) ...[date(T('開始日期'), from, (v) => _from = v), date(T('結束日期'), to, (v) => _to = v)],
        ],
      ),
    );

    final groups = categoryGroups([
      ...store.categories(CategoryKind.expense),
      ...store.categories(CategoryKind.income),
    ]);
    Widget action(String title, VoidCallback run, {bool always = false, bool destructive = false}) => TextButton(
      style: destructive ? TextButton.styleFrom(foregroundColor: theme.danger) : null,
      onPressed: always || _selected.isNotEmpty ? run : null,
      child: Text(title),
    );

    return Scaffold(
      appBar: SmbNavBar(
        title: T('搜尋交易'),
        actions: [
          TextButton(
            onPressed: () => setState(() {
              _selecting = !_selecting;
              _selected.clear();
            }),
            child: Text(_selecting ? T('完成') : T('選取')),
          ),
        ],
      ),
      bottomNavigationBar: !_selecting
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: OverflowBar(
                  alignment: MainAxisAlignment.spaceBetween,
                  overflowAlignment: OverflowBarAlignment.center,
                  children: [
                    action(T('全選'), () => setState(() => _selected.addAll(results.map((t) => t.id))), always: true),
                    PopupMenuButton<String>(
                      enabled: _selected.isNotEmpty,
                      tooltip: T('改分類'),
                      constraints: const BoxConstraints(maxHeight: 420),
                      onSelected: (id) => _finish(store.recategorize({..._selected}, id)),
                      itemBuilder: (_) => [
                        for (final group in groups) ...[
                          PopupMenuItem(
                            enabled: false,
                            height: 32,
                            child: Text(group.title, style: TextStyle(color: theme.muted, fontSize: 13)),
                          ),
                          for (final c in group.options)
                            PopupMenuItem(
                              value: c.id,
                              child: Row(
                                spacing: 12,
                                children: [
                                  CategoryIcon(c.icon, color: theme.text),
                                  Flexible(child: Text(c.name)),
                                ],
                              ),
                            ),
                        ],
                      ],
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          T('改分類'),
                          style: TextStyle(
                            color: _selected.isEmpty ? theme.muted.withValues(alpha: 0.6) : theme.primary,
                          ),
                        ),
                      ),
                    ),
                    action(T('批次編輯'), () async {
                      int? skipped;
                      await context.push(BatchEditForm({..._selected}, (n) => skipped = n), dialog: true);
                      if (skipped != null && mounted) await _finish(skipped);
                    }),
                    action(T('刪除 {0}', [_selected.length]), () async {
                      if (!await confirm(context, T('刪除 {0} 筆交易？', [_selected.length]), action: T('刪除'))) return;
                      await _finish(store.deleteTransactions({..._selected}));
                    }, destructive: true),
                  ],
                ),
              ),
            ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: contentWidth),
            child: ListView.separated(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.paddingOf(context).bottom),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              itemCount: results.isEmpty ? 3 : results.length + 2,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                if (i == 0) return filters;
                if (i == 1) {
                  return Text(T('共 {0} 筆', [results.length]), style: TextStyle(color: theme.muted, fontSize: 13));
                }
                if (results.isEmpty) {
                  return Text(
                    T('找不到符合的交易'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: theme.muted),
                  );
                }
                final tx = results[i - 2];
                if (!_selecting) return TransactionCard(tx);
                final on = _selected.contains(tx.id);
                return Semantics(
                  selected: on,
                  child: Row(
                    spacing: 8,
                    children: [
                      GestureDetector(
                        onTap: () => toggle(tx.id),
                        child: Icon(
                          on ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                          color: theme.primary,
                        ),
                      ),
                      Expanded(child: TransactionCard(tx, onTap: () => toggle(tx.id))),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// 批次編輯: only the fields set here are changed. [done] gets the number skipped.
class BatchEditForm extends StatefulWidget {
  const BatchEditForm(this.ids, this.done, {super.key});
  final Set<String> ids;
  final ValueChanged<int> done;

  @override
  State<BatchEditForm> createState() => _BatchEditFormState();
}

class _BatchEditFormState extends State<BatchEditForm> {
  var _reimbursable = 0, _inBudget = 0, _inAnalysis = 0, _noteMode = 0;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Widget _choice(String title, int value, ValueChanged<int> set) =>
      MenuPicker(title, value, [(0, T('不變')), (1, T('是')), (2, T('否'))], onChanged: (v) => setState(() => set(v)));

  @override
  Widget build(BuildContext context) => FormPage(
    title: T('批次編輯 {0} 筆', [widget.ids.length]),
    onSave: () {
      bool? flag(int v) => v == 0 ? null : v == 1;
      final store = context.store;
      var skipped = 0;
      final ok = store.run(
        (b) => skipped = b.batchEdit(
          widget.ids,
          reimbursable: flag(_reimbursable),
          inBudget: flag(_inBudget),
          inAnalysis: flag(_inAnalysis),
          note: const [null, NoteEditKind.replace, NoteEditKind.append, NoteEditKind.clear][_noteMode],
          text: _note.text,
        ),
      );
      if (!ok) return store.takeError();
      widget.done(skipped);
      return null;
    },
    builder: (_) => [
      _choice(T('可報銷'), _reimbursable, (v) => _reimbursable = v),
      _choice(T('紀錄預算'), _inBudget, (v) => _inBudget = v),
      _choice(T('紀錄收支'), _inAnalysis, (v) => _inAnalysis = v),
      MenuPicker(T('備註'), _noteMode, [
        (0, T('不變')),
        (1, T('取代')),
        (2, T('附加在後')),
        (3, T('清除')),
      ], onChanged: (v) => setState(() => _noteMode = v)),
      if (_noteMode == 1 || _noteMode == 2) Field(T('備註內容'), _note),
    ],
  );
}
