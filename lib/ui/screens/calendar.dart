/// 交易日曆: a month grid with each day's totals, and the chosen day's entries below.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/ledger_book.dart';
import '../scope.dart';
import '../widgets/kit.dart';
import '../widgets/transaction_row.dart';
import 'entry.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  YearMonth? _month;
  CivilDate? _picked;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final month = _month ?? YearMonth(store.today.year, store.today.month);
    final range = DayRange(
      CivilDate(month.year, month.month, 1),
      CivilDate(month.year, month.month, CivilDate.daysIn(month.year, month.month)),
    );
    final days = {
      for (final g in HomeFeed.groups(
        store.book.transactionsIn(store.activeLedgerId, range),
        store.book,
        countingAll: true,
      ))
        g.dayKey: g,
    };
    final day = _picked ?? store.today;
    final group = days['$day'];
    final cells = calendarCells(month.year, month.month);
    // Cells grow with the text size so that nothing is clipped.
    final cellHeight = 54 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);

    void step(int delta) => setState(() {
      final next = month.shifted(delta);
      _month = next;
      _picked = CivilDate(next.year, next.month, 1);
    });

    Widget small(String text, Color color) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(text, style: TextStyle(color: color, fontSize: 10)),
    );

    Widget cell(CivilDate date) {
      final g = days['$date'];
      final selected = date == day;
      return Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _picked = date),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color: selected ? theme.primary.withValues(alpha: 0.25) : null,
              border: date == store.today ? Border.all(color: theme.primary) : null,
            ),
            child: Column(
              children: [
                Text('${date.day}', style: const TextStyle(fontSize: 14)),
                if (g != null && g.incomeMinor > 0) small('+${g.incomeMinor ~/ 100}', theme.ok),
                if (g != null && g.expenseMinor > 0) small('-${g.expenseMinor ~/ 100}', theme.danger),
              ],
            ),
          ),
        ),
      );
    }

    return SmbPage(
      title: T('交易日曆'),
      fab: FloatingActionButton(
        tooltip: T('快速新增'),
        onPressed: () => context.push(EntryScreen(day: day), dialog: true),
        child: const Icon(Icons.add),
      ),
      children: [
        SmbCard(
          padding: const EdgeInsets.all(8),
          child: Column(
            children: [
              Stepper2(
                T('{0} 年 {1} 月', [month.year, month.month]),
                onStep: step,
                onTitle: () async {
                  final picked = await pickDay(context, day);
                  if (picked != null) {
                    setState(() {
                      _month = YearMonth(picked.year, picked.month);
                      _picked = picked;
                    });
                  }
                },
              ),
              Row(
                children: [
                  for (final name in weekdayNames(sundayFirst: true))
                    Expanded(
                      child: Center(
                        child: Text(name, style: TextStyle(color: theme.muted, fontSize: 12)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisExtent: cellHeight,
                  crossAxisSpacing: 3,
                  mainAxisSpacing: 3,
                ),
                itemCount: cells.length,
                itemBuilder: (context, i) => cells[i] == null ? const SizedBox.shrink() : cell(cells[i]!),
              ),
            ],
          ),
        ),
        SmbSection(
          title: T('{0} 的交易', [day]),
          trailing: Text.rich(
            TextSpan(
              children: [
                if (group != null && group.incomeMinor > 0)
                  TextSpan(
                    text: '+${MoneyFormat.text(group.incomeMinor)}  ',
                    style: TextStyle(color: theme.ok),
                  ),
                if (group != null && group.expenseMinor > 0)
                  TextSpan(
                    text: '-${MoneyFormat.text(group.expenseMinor)}',
                    style: TextStyle(color: theme.danger),
                  ),
              ],
            ),
          ),
          children: [
            if (group == null) EntryRow(title: T('這一天沒有交易')),
            if (group != null)
              for (final tx in group.items) TransactionRow(tx, showsDay: false),
          ],
        ),
      ],
    );
  }
}
