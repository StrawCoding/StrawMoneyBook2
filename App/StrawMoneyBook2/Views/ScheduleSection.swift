import SwiftUI
import StrawCore

/// Editable repeat rule, shared by subscriptions and savings-jar auto save.
struct ScheduleDraft {
    var start = Date()
    var interval = 1
    var unit = "month"
    var chargeDay: Int?
    var paused = false

    init() {}

    init(_ rule: Recurrence) {
        start = DayKeys.date(dayKey: rule.startDay, time: nil) ?? Date()
        interval = rule.intervalValue
        unit = rule.unit
        chargeDay = rule.chargeDay
        paused = rule.paused
    }

    /// Keeps what was already recorded; resuming does not back-fill the paused time.
    func rule(previous: Recurrence?, today: CivilDate) -> Recurrence {
        var done = previous?.doneThrough
        if previous?.paused == true && !paused { done = today.adding(days: -1).description }
        return Recurrence(startDay: DayKeys.key(for: start), intervalValue: interval, unit: unit,
                          chargeDay: unit == "month" ? chargeDay : nil, paused: paused, doneThrough: done)
    }
}

struct ScheduleSection: View {
    @Binding var draft: ScheduleDraft

    var body: some View {
        Section("週期") {
            Stepper("每 \(draft.interval) \(draft.unit == "day" ? "天" : draft.unit == "year" ? "年" : "個月")",
                    value: $draft.interval, in: 1...365)
            Picker("單位", selection: $draft.unit) {
                Text("天").tag("day")
                Text("月").tag("month")
                Text("年").tag("year")
            }
            .pickerStyle(.segmented)
            DatePicker("開始日期", selection: $draft.start, displayedComponents: .date)
            if draft.unit == "month" {
                Picker("扣款日", selection: $draft.chargeDay) {
                    Text("同開始日").tag(Int?.none)
                    ForEach(1...31, id: \.self) { Text("\($0) 日").tag(Int?.some($0)) }
                }
            }
            Toggle("暫停", isOn: $draft.paused)
        }
    }
}

/// Parses a typed amount into minor units; nil when it is not a positive number.
func positiveMinor(_ text: String) -> MinorAmount? {
    guard let value = AmountExpression.evaluate(AmountExpression.normalizeSource(text)), value > 0 else { return nil }
    return try? MoneyScale.minor(fromMajor: value)
}

func editableAmount(_ minor: MinorAmount) -> String { String(format: "%.2f", Double(minor) / 100) }
