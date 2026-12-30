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
    final from = _from ?? CivilDate(store.today.year, store.today.month, 1), to = _to ?? store.today;
    final results = store.book.search(
      store.activeLedgerId,
      _keyword.text,
      from: _useDates ? from : null,
      to: _useDates ? to : null,
    );
    _selected.retainAll({for (final t in results) t.id});

    final filters = SmbCard(
      child: Column(
        children: [
          TextField(
            controller: _keyword,
            autocorrect: false,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: T('搜尋備註、分類、帳戶或金額')),
          ),
          SwitchRow(T('限定日期範圍'), _useDates, onChanged: (v) => setState(() => _useDates = v)),
          if (_useDates) ...[
            DayRow(T('開始日期'), from, onChanged: (v) => setState(() => _from = v)),
            DayRow(T('結束日期'), to, onChanged: (v) => setState(() => _to = v)),
          ],
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(T('搜尋交易')),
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
                padding: const EdgeInsets.all(8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    OutlinedButton(
                      onPressed: () => setState(() => _selected.addAll(results.map((t) => t.id))),
                      child: Text(T('全選')),
                    ),
                    OutlinedButton(
                      onPressed: _selected.isEmpty
                          ? null
                          : () async {
                              final id = await pickOption(
                                context,
                                T('改分類'),
                                categoryGroups([
                                  ...store.categories(CategoryKind.expense),
                                  ...store.categories(CategoryKind.income),
                                ]),
                              );
                              if (id != null) await _finish(store.recategorize({..._selected}, id));
                            },
                      child: Text(T('改分類')),
                    ),
                    OutlinedButton(
                      onPressed: _selected.isEmpty
                          ? null
                          : () async {
                              final skipped = await context.push<int>(BatchEditForm({..._selected}), dialog: true);
                              if (skipped != null) await _finish(skipped);
                            },
                      child: Text(T('批次編輯')),
                    ),
                    OutlinedButton(
                      onPressed: _selected.isEmpty
                          ? null
                          : () async {
                              if (!await confirm(context, T('刪除 {0} 筆交易？', [_selected.length]), action: T('刪除'))) {
                                return;
                              }
                              await _finish(store.deleteTransactions({..._selected}));
                            },
                      style: OutlinedButton.styleFrom(foregroundColor: theme.danger),
                      child: Text(T('刪除 {0}', [_selected.length])),
                    ),
                  ],
                ),
              ),
            ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: contentWidth),
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              itemCount: results.length + 2,
              itemBuilder: (context, i) {
                if (i == 0) return filters;
                if (i == 1) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      results.isEmpty ? T('找不到符合的交易') : T('共 {0} 筆', [results.length]),
                      style: TextStyle(color: theme.muted),
                    ),
                  );
                }
                final tx = results[i - 2];
                void toggle() =>
                    setState(() => _selected.contains(tx.id) ? _selected.remove(tx.id) : _selected.add(tx.id));
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: TransactionRow(
                    tx,
                    selected: _selecting ? _selected.contains(tx.id) : null,
                    onTap: _selecting ? toggle : null,
                    onLongPress: () {
                      setState(() => _selecting = true);
                      toggle();
                    },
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

/// 批次編輯: only the fields set here are changed. Pops the number skipped.
class BatchEditForm extends StatefulWidget {
  const BatchEditForm(this.ids, {super.key});
  final Set<String> ids;

  @override
  State<BatchEditForm> createState() => _BatchEditFormState();
}

class _BatchEditFormState extends State<BatchEditForm> {
  var _reimbursable = 0, _inBudget = 0, _inAnalysis = 0, _noteMode = 0;
  final _note = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Widget _choice(String title, int value, ValueChanged<int> set) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title),
      const SizedBox(height: 4),
      Segments([(0, T('不變')), (1, T('是')), (2, T('否'))], value, onChanged: (v) => setState(() => set(v))),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    bool? flag(int v) => v == 0 ? null : v == 1;
    return Scaffold(
      appBar: AppBar(title: Text(T('批次編輯 {0} 筆', [widget.ids.length]))),
      body: SafeArea(
        child: SmbList(
          children: [
            _choice(T('可報銷'), _reimbursable, (v) => _reimbursable = v),
            _choice(T('紀錄預算'), _inBudget, (v) => _inBudget = v),
            _choice(T('紀錄收支'), _inAnalysis, (v) => _inAnalysis = v),
            Text(T('備註')),
            Segments(
              [(0, T('不變')), (1, T('取代')), (2, T('附加在後')), (3, T('清除'))],
              _noteMode,
              onChanged: (v) => setState(() => _noteMode = v),
            ),
            if (_noteMode == 1 || _noteMode == 2) Field(T('備註內容'), _note),
            if (_error != null) Text(_error!, style: TextStyle(color: context.smb.danger)),
            WideButton(
              T('儲存'),
              onPressed: () {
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
                if (ok) {
                  Navigator.pop(context, skipped);
                } else {
                  setState(() => _error = store.takeError());
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}
