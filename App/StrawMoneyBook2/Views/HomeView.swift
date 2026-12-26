import SwiftUI
import StrawCore

/// 首頁，版面依 SMB `views/home.vue`：標題列、帳本切換、期間列、預算卡、收支卡、交易紀錄、浮動快速新增。
struct HomeView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.theme) private var theme

    @State private var mode: HomeFilterMode = .month
    /// nil follows today, so the period rolls over at midnight.
    @State private var picked: CivilDate?
    @State private var typeFilter: TransactionKind?
    @State private var showingPeriod = false
    @State private var showingAdd = false
    @State private var editing: StrawCore.Transaction?

    private var anchor: CivilDate { picked ?? store.today }
    /// The day the budget card describes. A picked day is shown as is; browsing months or years keeps
    /// today's day number (SMB `useHomeBudgetSummaryMetrics`).
    private var budgetDay: CivilDate {
        if mode == .all { return store.today }
        if mode == .day { return anchor }
        let period = store.budgetPeriod(containing: anchor).range
        if period.contains(store.today.description) { return store.today }
        let same = CivilDate(year: anchor.year, month: anchor.month,
                             day: min(store.today.day, CivilDate.daysIn(year: anchor.year, month: anchor.month)))
        return period.contains(same.description) ? same : anchor
    }

    private var range: DayRange { HomeFeed.range(mode, anchor: anchor, payDay: store.activePayDay) }

    var body: some View {
        let rows = store.transactions(in: range)
        let summary = store.summary(in: range)
        let visible = rows.filter { typeFilter == nil || $0.kind == typeFilter }

        ZStack(alignment: .bottomTrailing) {
            theme.bg.ignoresSafeArea()
            ScrollView {
                LazyVStack(spacing: 12) {
                    header
                    periodChrome
                    budgetCard
                    flowCard(summary)
                    feed(visible)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 90)
            }
            Button(T("+ 快速新增")) { showingAdd = true }
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(theme.onPrimary)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(Capsule().fill(theme.primary))
                .padding(20)
                .accessibilityIdentifier("home-fab")
        }
        .sheet(isPresented: $showingAdd) { EntryView() }
        .sheet(item: $editing) { EntryView(editing: $0) }
        .sheet(isPresented: $showingPeriod) {
            PeriodSheet(mode: $mode, picked: $picked, today: store.today)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(T("首頁")).font(.system(size: 28, weight: .bold)).foregroundColor(theme.text)
                Spacer()
                Menu {
                    ForEach(store.book.ledgers) { ledger in
                        Button(ledger.name) { store.activeLedgerId = ledger.id }
                    }
                } label: {
                    Label(store.activeLedgerName, systemImage: "book.closed")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(theme.button))
                        .foregroundColor(theme.text)
                }
            }
            Text(T("今天過得怎樣")).font(.system(size: 13)).foregroundColor(theme.muted)
        }
        .padding(.top, 8)
    }

    private var periodChrome: some View {
        HStack {
            stepButton("chevron.left", T("上一期"), -1)
            Spacer()
            Button {
                showingPeriod = true
            } label: {
                HStack(spacing: 6) {
                    Text(L(HomeFeed.title(mode, anchor: anchor, payDay: store.activePayDay))).fontWeight(.semibold)
                    Image(systemName: "chevron.down").font(.caption)
                }
                .foregroundColor(theme.text)
            }
            .accessibilityIdentifier("home-period-title")
            Spacer()
            stepButton("chevron.right", T("下一期"), 1)
        }
        .padding(.vertical, 2)
    }

    private func stepButton(_ icon: String, _ label: String, _ direction: Int) -> some View {
        Button {
            picked = HomeFeed.step(mode, anchor: anchor, payDay: store.activePayDay, by: direction)
        } label: {
            Image(systemName: icon).frame(width: 44, height: 36).foregroundColor(theme.primary)
        }
        .disabled(mode == .all)
        .opacity(mode == .all ? 0.3 : 1)
        .accessibilityLabel(label)
    }

    private var budgetCard: some View {
        BudgetSummaryCard(day: budgetDay)
    }

    private func flowCard(_ summary: PeriodSummary) -> some View {
        Card {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    flowChip(.income, T("收入"), summary.incomeMinor, theme.ok)
                    flowChip(.expense, T("支出"), summary.expenseMinor, theme.danger)
                }
                HStack {
                    Text(T("資產")).foregroundColor(theme.muted)
                    Spacer()
                    Text(MoneyFormat.text(summary.netMinor)).foregroundColor(theme.text).monospacedDigit()
                }
                .font(.subheadline)
            }
        }
    }

    private func flowChip(_ kind: TransactionKind, _ title: String, _ minor: MinorAmount, _ color: Color) -> some View {
        Button {
            typeFilter = typeFilter == kind ? nil : kind
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.caption).foregroundColor(theme.muted)
                Text(MoneyFormat.text(minor)).font(.title3.weight(.bold)).foregroundColor(color)
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(color.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(color, lineWidth: typeFilter == kind ? 2 : 0))
        }
        .accessibilityAddTraits(typeFilter == kind ? .isSelected : [])
    }

    @ViewBuilder
    private func feed(_ rows: [StrawCore.Transaction]) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(T("交易紀錄")).font(.title3.weight(.bold)).foregroundColor(theme.text)
                Text(T("\(L(HomeFeed.title(mode, anchor: anchor, payDay: store.activePayDay))) 共 \(rows.count) 筆"))
                    .font(.footnote).foregroundColor(theme.muted)
            }
            Spacer()
            HomeTools()
        }
        .padding(.top, 4)

        if rows.isEmpty {
            Card {
                VStack(spacing: 10) {
                    Text(T("目前還沒有符合範圍的交易，先快速新增第一筆紀錄。"))
                        .font(.footnote).foregroundColor(theme.muted).multilineTextAlignment(.center)
                    Button(T("立即記帳")) { showingAdd = true }.foregroundColor(theme.primary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        ForEach(HomeFeed.groups(rows, in: store.book)) { group in
            Card {
                VStack(spacing: 10) {
                    HStack {
                        Text(group.dayKey).font(.subheadline.weight(.semibold)).foregroundColor(theme.text)
                        Spacer()
                        Text(T("收 \(MoneyFormat.text(group.incomeMinor))")).foregroundColor(theme.ok)
                        Text(T("支 \(MoneyFormat.text(group.expenseMinor))")).foregroundColor(theme.danger)
                    }
                    .font(.caption)
                    ForEach(group.items) { tx in
                        Button { editing = tx } label: { row(tx) }
                    }
                }
            }
        }
    }

    private func row(_ tx: StrawCore.Transaction) -> some View {
        let isTransfer = tx.kind == .transfer
        let title = store.title(of: tx)
        return HStack(spacing: 12) {
            CategoryIcon(icon: isTransfer ? "arrow.left.arrow.right" : store.icon(ofCategory: tx.categoryId))
                .foregroundColor(theme.primary)
                .frame(width: 36, height: 36)
                .background(Circle().fill(theme.primary.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundColor(theme.text)
                Text([tx.time, tx.note.isEmpty ? nil : tx.note].compactMap { $0 }.joined(separator: "  "))
                    .font(.caption).foregroundColor(theme.muted).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(store.money(tx.amountMinor, accountId: tx.accountId, signed: !isTransfer))
                    .foregroundColor(isTransfer ? theme.muted : (tx.amountMinor < 0 ? theme.danger : theme.ok))
                    .monospacedDigit()
                Text(store.accountLabel(of: tx))
                    .font(.caption).foregroundColor(theme.muted).lineLimit(1)
            }
        }
        .contentShape(Rectangle())
    }
}

/// 交易紀錄右上角：搜尋與日曆（SMB `HomeTransactionFeed.vue`）。
private struct HomeTools: View {
    @State private var searching = false
    @State private var calendar = false

    var body: some View {
        HStack(spacing: 4) {
            Button { searching = true } label: { Image(systemName: "magnifyingglass").frame(width: 40, height: 36) }
                .accessibilityLabel(T("搜尋交易"))
                .sheet(isPresented: $searching) { SearchView() }
            Button { calendar = true } label: { Image(systemName: "calendar").frame(width: 40, height: 36) }
                .accessibilityLabel(T("交易日曆"))
                .sheet(isPresented: $calendar) { CalendarView() }
        }
    }
}

/// 期間選擇：全部／年／月／日 加上「回到本期」。
private struct PeriodSheet: View {
    @Binding var mode: HomeFilterMode
    @Binding var picked: CivilDate?
    let today: CivilDate
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            Form {
                Picker(T("查看範圍"), selection: $mode) {
                    Text(T("全部")).tag(HomeFilterMode.all)
                    Text(T("年")).tag(HomeFilterMode.year)
                    Text(T("月")).tag(HomeFilterMode.month)
                    Text(T("日")).tag(HomeFilterMode.day)
                }
                .pickerStyle(.segmented)
                if mode != .all {
                    DatePicker(T("日期"), selection: Binding(
                        get: { DayKeys.date(for: picked ?? today) },
                        set: { picked = CivilDate(dayKey: DayKeys.key(for: $0)) }
                    ), displayedComponents: .date)
                    Button(mode == .year ? T("今年") : mode == .month ? T("本月") : T("今天")) {
                        picked = nil
                        dismiss()
                    }
                }
            }
            .navigationTitle(T("調整期間"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(T("完成")) { dismiss() } } }
        }
        .navigationViewStyle(.stack)
    }
}
