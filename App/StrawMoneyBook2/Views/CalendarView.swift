import SwiftUI
import StrawCore

/// 交易日曆，依 SMB `CalendarPage.vue`：月格顯示每日收支，下方列出所選日期的交易。
struct CalendarView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var year = 0
    @State private var month = 0
    @State private var selected: CivilDate?
    @State private var editing: StrawCore.Transaction?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    var body: some View {
        let shownYear = year == 0 ? store.today.year : year
        let shownMonth = month == 0 ? store.today.month : month
        let monthRange = DayRange(period: PayCycle.calendarMonth(year: shownYear, month: shownMonth))!
        let days = Dictionary(HomeFeed.groups(store.transactions(in: monthRange), in: store.book, countingAll: true).map { ($0.dayKey, $0) },
                              uniquingKeysWith: { a, _ in a })
        let day = selected ?? store.today
        let group = days[day.description]

        NavigationView {
            ZStack {
                theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 12) {
                        Card {
                            VStack(spacing: 8) {
                                HStack {
                                    step("chevron.left", T("上個月"), shownYear, shownMonth, -1)
                                    Spacer()
                                    Text(T("\(String(shownYear)) 年 \(shownMonth) 月")).font(.headline).foregroundColor(theme.text)
                                    Spacer()
                                    step("chevron.right", T("下個月"), shownYear, shownMonth, 1)
                                }
                                LazyVGrid(columns: columns, spacing: 4) {
                                    ForEach(weekdayNames(sundayFirst: true), id: \.self) {
                                        Text($0).font(.caption).foregroundColor(theme.muted)
                                    }
                                }
                                LazyVGrid(columns: columns, spacing: 4) {
                                    let cells = CalendarGrid.cells(year: shownYear, month: shownMonth)
                                    ForEach(cells.indices, id: \.self) { index in
                                        if let date = cells[index] {
                                            cell(date, days[date.description], isSelected: date == day)
                                        } else {
                                            Color.clear.frame(height: 50)
                                        }
                                    }
                                }
                            }
                        }
                        HStack {
                            Text(T("\(day.description) 的交易")).font(.headline).foregroundColor(theme.text)
                            Spacer()
                            if let income = group?.incomeMinor, income > 0 {
                                Text("+\(MoneyFormat.text(income))").foregroundColor(theme.ok)
                            }
                            if let expense = group?.expenseMinor, expense > 0 {
                                Text("-\(MoneyFormat.text(expense))").foregroundColor(theme.danger)
                            }
                        }
                        if let group {
                            ForEach(group.items) { tx in
                                Button { editing = tx } label: { TransactionCard(tx: tx) }
                            }
                        } else {
                            Text(T("這一天沒有交易")).font(.footnote).foregroundColor(theme.muted)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle(T("交易日曆"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(T("關閉")) { dismiss() } } }
            .sheet(item: $editing) { EntryView(editing: $0) }
        }
        .navigationViewStyle(.stack)
    }

    private func step(_ icon: String, _ label: String, _ y: Int, _ m: Int, _ delta: Int) -> some View {
        Button {
            let total = y * 12 + (m - 1) + delta
            year = total / 12
            month = total % 12 + 1
            selected = CivilDate(year: total / 12, month: total % 12 + 1, day: 1)
        } label: {
            Image(systemName: icon).frame(width: 44, height: 32)
        }
        .accessibilityLabel(label)
    }

    private func cell(_ date: CivilDate, _ group: HomeDayGroup?, isSelected: Bool) -> some View {
        Button { selected = date } label: {
            VStack(spacing: 1) {
                Text("\(date.day)").font(.subheadline).foregroundColor(theme.text)
                if let income = group?.incomeMinor, income > 0 { small("+\(income / 100)", theme.ok) }
                if let expense = group?.expenseMinor, expense > 0 { small("-\(expense / 100)", theme.danger) }
            }
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .top)
            .background(RoundedRectangle(cornerRadius: 8).fill(isSelected ? theme.primary.opacity(0.25) : Color.clear))
        }
    }

    private func small(_ text: String, _ color: Color) -> some View {
        Text(text).font(.system(size: 10)).foregroundColor(color).lineLimit(1).minimumScaleFactor(0.6)
    }
}

/// One transaction as a card, shared by the calendar and search.
struct TransactionCard: View {
    let tx: StrawCore.Transaction
    @EnvironmentObject private var store: BookStore
    @Environment(\.theme) private var theme

    var body: some View {
        let transfer = tx.kind == .transfer
        Card {
            HStack {
                CategoryIcon(icon: transfer ? "arrow.left.arrow.right" : store.icon(ofCategory: tx.categoryId))
                    .foregroundColor(theme.primary).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.title(of: tx)).foregroundColor(theme.text)
                    Text([tx.dayKey, tx.time, tx.note.isEmpty ? nil : tx.note].compactMap { $0 }.joined(separator: "  "))
                        .font(.caption).foregroundColor(theme.muted).lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(store.money(tx.amountMinor, accountId: tx.accountId, signed: !transfer))
                        .foregroundColor(transfer ? theme.muted : (tx.amountMinor < 0 ? theme.danger : theme.ok))
                        .monospacedDigit()
                    Text(store.accountLabel(of: tx))
                        .font(.caption).foregroundColor(theme.muted).lineLimit(1)
                }
            }
        }
    }
}
