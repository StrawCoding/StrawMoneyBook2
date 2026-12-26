import WidgetKit
import StrawCore

extension BookStore {
    /// Hands today's figures to the home screen widget.
    func updateWidget() {
        guard loadFailure == nil, !needsSetup else { return }
        let metrics = dailyBudget(on: today)
        WidgetSnapshot(
            day: today.description,
            todayExpenseMinor: summary(in: HomeFeed.range(.day, anchor: today, payDay: activePayDay)).expenseMinor,
            periodExpenseMinor: summary(in: HomeFeed.range(.month, anchor: today, payDay: activePayDay)).expenseMinor,
            remainMinor: metrics.plannedMinor > 0 ? metrics.remainMinor : nil,
            todayLabel: T("今日支出"), periodLabel: T("本期支出"), remainLabel: T("今日可花"), addLabel: T("記一筆")
        ).save()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
