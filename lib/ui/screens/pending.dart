/// 待匯入清單 and 匯入紀錄.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/ledger_book.dart';
import '../scope.dart';
import '../widgets/kit.dart';

/// The guessed category and claim mark of one line in a confirmation list, both changeable.
List<Widget> choiceRows({
  required List<LedgerCategory> categories,
  required bool income,
  required ImportChoice choice,
  required ValueChanged<ImportChoice> onChanged,
}) => [
  PickerRow(
    T('分類'),
    choice.categoryId,
    categoryGroups(categories),
    emptyLabel: T('未分類'),
    onChanged: (v) => onChanged(ImportChoice(v, choice.reimbursable)),
  ),
  if (!income)
    SwitchRow(T('可報銷'), choice.reimbursable, onChanged: (v) => onChanged(ImportChoice(choice.categoryId, v))),
];

class PendingScreen extends StatefulWidget {
  const PendingScreen({super.key});

  @override
  State<PendingScreen> createState() => _PendingScreenState();
}

class _PendingScreenState extends State<PendingScreen> {
  final _picked = <String>{}, _seen = <String>{};
  var _maybe = <String>{};
  final _edited = <String, ImportChoice>{};
  var _suggested = <String, ImportChoice>{};
  var _invoiceAccount = '';
  String? _message;
  bool? _showInvoices;

  String _ledgerOf(String accountId) => context.store.book.account(accountId)?.ledgerId ?? context.store.activeLedgerId;

  Listenable? _inbox;

  /// Lines that arrive while the list is open get their guesses too.
  void _arrived() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) setState(_refresh);
  });

  @override
  void dispose() {
    _inbox?.removeListener(_arrived);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_showInvoices != null) return;
    final sync = context.services.sync;
    _showInvoices = sync.pending.items.bank.isEmpty;
    _inbox = sync.pending..addListener(_arrived);
    _invoiceAccount = sync.state.string('einvoice.account') ?? '';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      sync.pending.change((d) => d.prune(context.store.book));
      setState(_refresh);
    });
  }

  /// New lines start picked; the guesses are redone against the book as it is now.
  void _refresh() {
    final store = context.store;
    final book = store.book;
    final sync = context.services.sync;
    final items = sync.pending.items;
    final learn = sync.automation.learn;
    final accounts = {for (final b in items.bank) b.accountId};
    final guesses = <String, ImportChoice>{};
    for (final accountId in accounts) {
      book
          .bankChoices(items.rows(accountId), _ledgerOf(accountId), accountId, learn: learn)
          .forEach((rowId, choice) => guesses['$rowId-$accountId'] = choice);
    }
    guesses.addAll(book.invoiceChoices(items.invoices, store.activeLedgerId, _invoiceAccount, '', learn: learn));
    _suggested = guesses;
    final ids = {for (final b in items.bank) b.id, for (final i in items.invoices) i.number};
    // What the other source seems to have booked starts unpicked.
    final doubtful = <String>{
      for (final b in items.bank)
        if (b.row.maybeRepeat == true ||
            (b.row.amountMinor < 0 && book.mayBeBooked(b.row.amountMinor, b.row.dayKey, 'einvoice-')))
          b.id,
      for (final i in items.invoices)
        if (book.mayBeBooked(i.amount * 100, i.dayKey, 'bank-') || book.mayBeBooked(i.amount * 100, i.dayKey, 'card-'))
          i.number,
    };
    // The same purchase waiting from both sources: the invoice starts unpicked.
    for (final invoice in items.invoices) {
      final day = CivilDate.tryParse(invoice.dayKey)?.dayNumber;
      if (day == null) continue;
      final twin = items.bank.any((b) {
        final other = CivilDate.tryParse(b.row.dayKey)?.dayNumber;
        return b.row.amountMinor == -invoice.amount * 100 && other != null && (other - day).abs() <= 3;
      });
      if (twin) doubtful.add(invoice.number);
    }
    for (final accountId in accounts) {
      final unsure = book.doubtfulTopUps(items.rows(accountId), accountId);
      doubtful.addAll([
        for (final b in items.bank)
          if (b.accountId == accountId && unsure.contains(b.row.id)) b.id,
      ]);
    }
    // A line that only now looks doubtful stops being picked; a later tap by the user stays.
    _picked.removeAll(doubtful.difference(_maybe));
    _maybe = doubtful;
    _picked
      ..retainAll(ids)
      ..addAll(ids.difference(_seen).difference(doubtful));
    _seen
      ..clear()
      ..addAll(ids);
  }

  ImportChoice _choiceOf(String id) => _edited[id] ?? _suggested[id] ?? const ImportChoice('', false);

  void _discard({Set<String> bank = const {}, Set<String> invoices = const {}}) {
    context.services.sync.pending.change((d) => d.discard(bank, invoices));
    setState(_refresh);
  }

  void _write(Set<String> pickedHere) {
    final store = context.store;
    final sync = context.services.sync;
    final items = sync.pending.items;
    final chosen = {..._suggested, ..._edited};
    final invoices = [
      for (final i in items.invoices)
        if (pickedHere.contains(i.number)) i,
    ];
    if (invoices.isNotEmpty && _invoiceAccount.isEmpty) {
      setState(() => _message = T('請選擇帳戶'));
      return;
    }
    final ok = store.run((book) {
      for (final accountId in {for (final b in items.bank) b.accountId}) {
        final lines = [
          for (final b in items.bank)
            if (b.accountId == accountId) b,
        ];
        if (!lines.any((l) => pickedHere.contains(l.id))) continue;
        book.importBankRows(
          [for (final l in lines) l.row],
          _ledgerOf(accountId),
          accountId,
          learn: sync.automation.learn,
          choices: {
            for (final l in lines)
              if (chosen[l.id] case final c?) l.row.id: c,
          },
          skip: {
            for (final l in lines)
              if (!pickedHere.contains(l.id)) l.row.id,
          },
        );
      }
      if (invoices.isNotEmpty) {
        book.importInvoices(
          invoices,
          store.activeLedgerId,
          _invoiceAccount,
          '',
          learn: sync.automation.learn,
          choices: chosen,
        );
      }
    });
    if (!ok) {
      setState(() => _message = store.takeError());
      return;
    }
    if (invoices.isNotEmpty) sync.state.set('einvoice.account', _invoiceAccount);
    sync.pending.change((d) => d.prune(store.book));
    setState(() {
      _message = null;
      _refresh();
    });
  }

  /// Picked lines that can share one category are grouped by book and direction.
  Map<(String, bool), List<String>> _batchGroups(bool showInvoices) {
    final items = context.services.sync.pending.items;
    final lines = showInvoices
        ? [for (final i in items.invoices) (i.number, context.store.activeLedgerId, false)]
        : [for (final b in items.bank) (b.id, _ledgerOf(b.accountId), b.row.amountMinor >= 0)];
    final groups = <(String, bool), List<String>>{};
    for (final (id, ledgerId, income) in lines) {
      if (_picked.contains(id)) groups.putIfAbsent((ledgerId, income), () => []).add(id);
    }
    return groups;
  }

  /// Select all, discard the picked ones, and one category or claim mark for all of them.
  List<Widget> _batchActions(bool showInvoices, List<String> onScreen, Set<String> pickedHere) {
    final store = context.store;
    final all = pickedHere.length == onScreen.length;
    final groups = _batchGroups(showInvoices);
    final manyBooks = {for (final (ledgerId, _) in groups.keys) ledgerId}.length > 1;
    void change(List<String> ids, ImportChoice Function(ImportChoice) next) => setState(() {
      for (final id in ids) {
        _edited[id] = next(_choiceOf(id));
      }
    });
    // An id no category has, so that "uncategorised" can still be chosen when the lines differ.
    const mixed = 'mixed';
    return [
      SmbSection(
        children: [
          ButtonRow(
            all ? T('取消全選') : T('全選'),
            onPressed: () => setState(() => all ? _picked.removeAll(onScreen) : _picked.addAll(onScreen)),
          ),
          if (pickedHere.isNotEmpty)
            ConfirmButton(
              T('捨棄已選（{0}）', [pickedHere.length]),
              onConfirmed: () =>
                  _discard(bank: showInvoices ? const {} : pickedHere, invoices: showInvoices ? pickedHere : const {}),
            ),
        ],
      ),
      for (final MapEntry(key: (ledgerId, income), value: ids) in groups.entries)
        Builder(
          key: ValueKey('batch-$ledgerId-$income'),
          builder: (context) {
            final now = [for (final id in ids) _choiceOf(id)];
            final shared = {for (final c in now) c.categoryId};
            final book = manyBooks
                ? '${store.book.ledgers.where((l) => l.id == ledgerId).firstOrNull?.name ?? ''} · '
                : '';
            return SmbSection(
              title: book + T('批量修改{0}（{1} 筆）', [income ? T('收入') : T('支出'), ids.length]),
              children: [
                PickerRow(
                  T('分類'),
                  shared.length == 1 ? shared.first : mixed,
                  categoryGroups([
                    for (final c in store.book.categoriesOf(
                      ledgerId,
                      income ? CategoryKind.income : CategoryKind.expense,
                    ))
                      if (c.archived != true && c.deleted != true) c,
                  ]),
                  emptyLabel: T('未分類'),
                  placeholder: shared.length == 1 ? null : T('多種分類'),
                  onChanged: (v) => change(ids, (c) => ImportChoice(v, c.reimbursable)),
                ),
                if (!income)
                  SwitchRow(
                    T('可報銷'),
                    now.every((c) => c.reimbursable),
                    onChanged: (v) => change(ids, (c) => ImportChoice(c.categoryId, v)),
                  ),
              ],
            );
          },
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final pending = context.services.sync.pending;
    return ListenableBuilder(
      listenable: pending,
      builder: (context, _) {
        final items = pending.items;
        final showInvoices = _showInvoices ?? false;
        final onScreen = showInvoices ? [for (final i in items.invoices) i.number] : [for (final b in items.bank) b.id];
        final pickedHere = _picked.intersection(onScreen.toSet());

        Widget item(
          String id,
          String title,
          String day,
          String amount,
          String ledgerId,
          bool income,
          VoidCallback discard,
        ) {
          final choice = _choiceOf(id);
          return SmbSection(
            children: [
              EntryRow(
                leading: SelectMark(_picked.contains(id)),
                icon: store.categoryIcon(choice.categoryId),
                title: title,
                detail: day,
                notes: _maybe.contains(id)
                    ? [items.bank.any((b) => b.id == id && b.row.maybeRepeat == true) ? T('可能重複') : T('可能已記過')]
                    : const [],
                noteColor: context.smb.danger,
                amount: amount,
                amountColor: income ? context.smb.ok : context.smb.danger,
                onTap: () => setState(() => _picked.contains(id) ? _picked.remove(id) : _picked.add(id)),
              ),
              if (_picked.contains(id))
                ...choiceRows(
                  categories: [
                    for (final c in store.book.categoriesOf(
                      ledgerId,
                      income ? CategoryKind.income : CategoryKind.expense,
                    ))
                      if (c.archived != true && c.deleted != true) c,
                  ],
                  income: income,
                  choice: choice,
                  onChanged: (v) => setState(() => _edited[id] = v),
                ),
              ConfirmButton(T('捨棄'), onConfirmed: discard),
            ],
          );
        }

        return SmbPage(
          title: T('待匯入清單'),
          form: true,
          actions: [
            TextButton(
              onPressed: pickedHere.isEmpty ? null : () => _write(pickedHere),
              child: Text(T('寫入 {0} 筆', [pickedHere.length])),
            ),
          ],
          children: [
            SmbSection(
              children: [
                SegmentRow(
                  [
                    (false, T('銀行（{0}）', [items.bank.length])),
                    (true, T('電子發票（{0}）', [items.invoices.length])),
                  ],
                  showInvoices,
                  onChanged: (v) => setState(() {
                    _showInvoices = v;
                    _message = null;
                  }),
                ),
              ],
            ),
            if (onScreen.isEmpty) Text(T('沒有待匯入的明細'), style: TextStyle(color: context.smb.muted)),
            if (onScreen.isNotEmpty) ..._batchActions(showInvoices, onScreen, pickedHere),
            if (!showInvoices)
              for (final accountId in {for (final b in items.bank) b.accountId}.toList()..sort()) ...[
                SmbSection(
                  children: [Text(store.accountName(accountId), style: const TextStyle(fontWeight: FontWeight.w600))],
                ),
                for (final line in items.bank.where((b) => b.accountId == accountId))
                  item(
                    line.id,
                    line.row.summary,
                    line.row.dayKey,
                    MoneyFormat.text(line.row.amountMinor, signed: true),
                    _ledgerOf(accountId),
                    line.row.amountMinor >= 0,
                    () => _discard(bank: {line.id}),
                  ),
              ],
            if (showInvoices && items.invoices.isNotEmpty) ...[
              SmbSection(
                children: [
                  PickerRow(
                    T('帳戶'),
                    _invoiceAccount,
                    accountGroups(store.activeAccounts),
                    onChanged: (v) => setState(() {
                      _invoiceAccount = v;
                      _refresh();
                    }),
                  ),
                ],
              ),
              for (final invoice in items.invoices)
                item(
                  invoice.number,
                  invoice.merchant.isEmpty ? invoice.number : invoice.merchant,
                  invoice.dayKey,
                  '${invoice.amount}',
                  store.activeLedgerId,
                  false,
                  () => _discard(invoices: {invoice.number}),
                ),
            ],
            if (_message != null) Text(_message!, style: TextStyle(color: context.smb.danger)),
          ],
        );
      },
    );
  }
}

/// What sync has booked. Entries can be taken back one by one, several at once, by run or by day.
class ImportLogScreen extends StatefulWidget {
  const ImportLogScreen({super.key});

  @override
  State<ImportLogScreen> createState() => _ImportLogScreenState();
}

class _ImportLogScreenState extends State<ImportLogScreen> {
  var _byDay = false, _picking = false;
  final _picked = <String>{};

  void _revoke(Set<String> ids) {
    context.store.run((b) => b.revokeImports(ids));
    setState(_picked.clear);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final records = [
      for (final r in store.book.importLog)
        if (r.ledgerId == store.activeLedgerId) r,
    ];
    final groups = <String, List<ImportRecord>>{};
    for (final r in records) {
      groups.putIfAbsent(_byDay ? r.entry.dayKey : r.batch, () => []).add(r);
    }
    final keys = groups.keys.toList()..sort((a, b) => b.compareTo(a));

    Widget row(ImportRecord record) {
      final entry = record.entry;
      final category = store.book.category(entry.categoryId)?.name ?? T('未分類');
      final selectable = _picking && !record.revoked;
      return SwipeActions(
        key: ValueKey(record.id),
        actions: [
          if (record.pairedWith == null)
            record.revoked
                ? (T('重新匯入'), () => store.run((b) => b.restoreImports({record.id})), destructive: false)
                : (T('撤回'), () => _revoke({record.id}), destructive: true),
        ],
        child: Opacity(
          opacity: record.revoked ? 0.4 : 1,
          child: EntryRow(
            leading: selectable ? SelectMark(_picked.contains(record.id)) : null,
            icon: store.categoryIcon(entry.categoryId),
            title: entry.note.isEmpty ? category : entry.note,
            detail: '${entry.dayKey} $category${record.revoked ? ' · ${T('已撤回')}' : ''}',
            amount: MoneyFormat.text(entry.amountMinor, signed: true),
            amountColor: entry.amountMinor < 0 ? context.smb.danger : context.smb.ok,
            onTap: selectable
                ? () => setState(() => _picked.contains(record.id) ? _picked.remove(record.id) : _picked.add(record.id))
                : null,
          ),
        ),
      );
    }

    return SmbPage(
      title: T('匯入紀錄'),
      form: true,
      actions: [
        TextButton(
          onPressed: () => setState(() {
            _picking = !_picking;
            _picked.clear();
          }),
          child: Text(_picking ? T('取消') : T('選取')),
        ),
      ],
      bottom: !_picking
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Center(
                  heightFactor: 1,
                  child: TextLink(
                    T('撤回所選（{0}）', [_picked.length]),
                    onTap: _picked.isEmpty
                        ? null
                        : () {
                            _revoke({..._picked});
                            setState(() => _picking = false);
                          },
                  ),
                ),
              ),
            ),
      children: [
        SegmentRow([(false, T('按同步批次')), (true, T('按交易日期'))], _byDay, onChanged: (v) => setState(() => _byDay = v)),
        if (records.isEmpty) Text(T('還沒有同步匯入的紀錄'), style: TextStyle(color: context.smb.muted)),
        for (final key in keys)
          SmbSection(
            title: key,
            trailing: _picking || groups[key]!.every((r) => r.revoked)
                ? null
                : TextLink(
                    T('整批撤回'),
                    color: context.smb.danger,
                    onTap: () async {
                      if (!await confirm(context, T('確定嗎？'), action: T('整批撤回'))) return;
                      _revoke({
                        for (final r in groups[key]!)
                          if (!r.revoked) r.id,
                      });
                    },
                  ),
            children: [
              for (final record
                  in groups[key]!..sort((a, b) => '${b.entry.dayKey} ${b.id}'.compareTo('${a.entry.dayKey} ${a.id}')))
                row(record),
            ],
          ),
      ],
    );
  }
}
