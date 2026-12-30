/// The repeat rule shared by subscriptions and a jar's automatic deposit.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/ledger_book.dart';
import 'kit.dart';

class ScheduleDraft {
  ScheduleDraft(this.start, [Recurrence? rule])
    : interval = rule?.intervalValue ?? 1,
      unit = rule?.unit ?? 'month',
      chargeDay = rule?.chargeDay,
      paused = rule?.paused ?? false {
    final saved = rule == null ? null : CivilDate.tryParse(rule.startDay);
    if (saved != null) start = saved;
  }
  CivilDate start;
  int interval;
  String unit;
  int? chargeDay;
  bool paused;

  /// Keeps what was already recorded; resuming does not back-fill the paused time.
  Recurrence rule({Recurrence? previous, required CivilDate today}) {
    var done = previous?.doneThrough;
    if (previous?.paused == true && !paused) done = '${today.addDays(-1)}';
    return Recurrence(
      startDay: '$start',
      intervalValue: interval,
      unit: unit,
      chargeDay: unit == 'month' ? chargeDay : null,
      paused: paused,
      doneThrough: done,
    );
  }
}

class ScheduleSection extends StatelessWidget {
  const ScheduleSection(this.draft, {super.key, required this.onChanged});
  final ScheduleDraft draft;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final unit = draft.unit == 'day' ? T('天') : (draft.unit == 'year' ? T('年') : T('個月'));
    void set(VoidCallback change) {
      change();
      onChanged();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SmbCard(
          child: Row(
            children: [
              Expanded(child: Text(T('每 {0} {1}', [draft.interval, unit]))),
              IconButton(
                tooltip: T('減'),
                onPressed: draft.interval > 1 ? () => set(() => draft.interval--) : null,
                icon: const Icon(Icons.remove),
              ),
              IconButton(
                tooltip: T('加'),
                onPressed: draft.interval < 365 ? () => set(() => draft.interval++) : null,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Segments(
          [('day', T('天')), ('month', T('月')), ('year', T('年'))],
          draft.unit,
          onChanged: (v) => set(() => draft.unit = v),
        ),
        const SizedBox(height: 10),
        SmbSection(
          children: [
            DayRow(T('開始日期'), draft.start, onChanged: (v) => set(() => draft.start = v)),
            if (draft.unit == 'month')
              PickerRow(
                T('扣款日'),
                draft.chargeDay?.toString() ?? '',
                [
                  PickGroup(T('扣款日'), [
                    for (var d = 1; d <= 31; d++) PickOption('$d', T('{0} 日', [d])),
                  ]),
                ],
                emptyLabel: T('同開始日'),
                onChanged: (v) => set(() => draft.chargeDay = int.tryParse(v)),
              ),
            SwitchRow(T('暫停'), draft.paused, onChanged: (v) => set(() => draft.paused = v)),
          ],
        ),
      ],
    );
  }
}
