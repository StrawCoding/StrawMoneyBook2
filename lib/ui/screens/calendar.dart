/// 交易日曆: a month grid with each day's totals, and the chosen day's entries below.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/ledger_book.dart';
import '../scope.dart';
import '../widgets/kit.dart';
import '../widgets/transaction_row.dart';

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
    final cellHeight = 50 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);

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
            ),
            child: Column(
              children: [
                Text('${date.day}', style: const TextStyle(fontSize: 15)),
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
      children: [
        SmbCard(
          child: Column(
            children: [
              Stepper2(T('{0} 年 {1} 月', [month.year, month.month]), onStep: step, labels: (T('上個月'), T('下個月'))),
              const SizedBox(height: 8),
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
              const SizedBox(height: 8),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisExtent: cellHeight,
                  crossAxisSpacing: 4,
                  mainAxisSpacing: 4,
                ),
                itemCount: cells.length,
                itemBuilder: (context, i) => cells[i] == null ? const SizedBox.shrink() : cell(cells[i]!),
              ),
            ],
          ),
        ),
        Row(
          children: [
            Expanded(
              child: Text(T('{0} 的交易', [day]), style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            if (group != null && group.incomeMinor > 0)
              Text('+${MoneyFormat.text(group.incomeMinor)}', style: TextStyle(color: theme.ok)),
            if (group != null && group.expenseMinor > 0) ...[
              const SizedBox(width: 8),
              Text('-${MoneyFormat.text(group.expenseMinor)}', style: TextStyle(color: theme.danger)),
            ],
          ],
        ),
        if (group != null)
          for (final tx in group.items) TransactionCard(tx)
        else
          Text(
            T('這一天沒有交易'),
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.muted, fontSize: 13),
          ),
      ],
    );
  }
}
