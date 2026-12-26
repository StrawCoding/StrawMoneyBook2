import SwiftUI
import StrawCore

/// 首頁預算卡，依 SMB `HomeModernOverview.vue`：本期／當日可用、剩餘、已用比例、進度條。
struct BudgetSummaryCard: View {
    let day: CivilDate

    @EnvironmentObject private var store: BookStore
    @Environment(\.theme) private var theme
    @AppStorage("home.budgetDaily") private var daily = false
    @State private var showing = false

    var body: some View {
        let overview = store.budgetOverview(containing: day)
        let period = store.budgetPeriod(containing: day)
        let today = store.dailyBudget(on: day)
        let pools = store.book.budgetPools(ledgerId: store.activeLedgerId, periodKey: period.key)
            .map { store.book.poolStats($0, range: period.range, day: day) }
        let budget = daily ? pools.reduce(today.plannedMinor) { $0 + $1.todayAllowanceMinor } : overview.budgetMinor
        let spent = daily ? pools.reduce(today.spentOnDayMinor) { $0 + $1.spentOnDayMinor } : overview.spentMinor
        let remain = daily ? pools.reduce(today.remainMinor) { $0 + $1.todayRemainMinor } : overview.remainMinor
        let ratio = budget > 0 ? Double(spent) / Double(budget) : 0
        let reserved = store.book.reservedMinor(ledgerId: store.activeLedgerId, periodKey: period.key, range: period.range,
                                                day: day, includeDay: !daily)

        Card {
            VStack(spacing: 8) {
                HStack {
                    Picker(T("預算範圍"), selection: $daily) {
                        Text(T("本期")).tag(false)
                        Text(T("當日可用")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 180)
                    Spacer()
                    Button(T("查看")) { showing = true }.foregroundColor(theme.primary)
                }
                Text(MoneyFormat.text(remain))
                    .font(.system(size: 30, weight: .bold))
                    .foregroundColor(remain < 0 ? theme.danger : theme.text)
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                Text(T("剩餘 · 已用 \(Int((ratio * 100).rounded()))%")).font(.footnote).foregroundColor(theme.muted)
                if daily && day != store.today {
                    Text(day.description).font(.footnote).foregroundColor(theme.muted)
                }
                BudgetBar(ratio: ratio)
                if reserved > 0 {
                    Text(T("保留 \(MoneyFormat.text(reserved))")).font(.footnote).foregroundColor(theme.muted)
                }
                HStack {
                    Text(T("預算 \(MoneyFormat.text(budget))"))
                    Spacer()
                    Text(T("已用 \(MoneyFormat.text(spent))"))
                }
                .font(.footnote).foregroundColor(theme.muted).monospacedDigit()
            }
        }
        .sheet(isPresented: $showing) { BudgetView(day: day) }
    }
}

struct BudgetBar: View {
    let ratio: Double
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(theme.muted.opacity(0.25))
                Capsule().fill(ratio > 1 ? theme.danger : theme.primary)
                    .frame(width: geo.size.width * CGFloat(min(1, max(0, ratio))))
            }
        }
        .frame(height: 8)
    }
}

/// 預算，依 SMB `budgeting.vue` 的分類預算（共享額度池尚未移植）。
struct BudgetView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var picked: CivilDate?

    init(day: CivilDate? = nil) {
        _picked = State(initialValue: day)
    }

    @State private var adding = false
    @State private var editing: BudgetItem?
    @State private var addingPool = false
    @State private var viewingPool: BudgetPool?
    @State private var movingSurplus = false
    @State private var autoSaving = false

    var body: some View {
        let day = picked ?? store.today
        let period = store.budgetPeriod(containing: day)
        let overview = store.budgetOverview(containing: day)
        let previous = store.budgetPeriod(containing: period.range.start.adding(days: -1))

        NavigationView {
            ZStack {
                theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 12) {
                        HStack {
                            step("chevron.left", T("上一期"), period.range.start.adding(days: -1))
                            Spacer()
                            Text(L(HomeFeed.title(.month, anchor: day, payDay: store.activePayDay)))
                                .fontWeight(.semibold).foregroundColor(theme.text)
                            Spacer()
                            step("chevron.right", T("下一期"), period.range.end.adding(days: 1))
                        }
                        Card {
                            VStack(spacing: 6) {
                                Text(MoneyFormat.text(overview.remainMinor))
                                    .font(.system(size: 30, weight: .bold))
                                    .foregroundColor(overview.isOver ? theme.danger : theme.text)
                                Text(T("剩餘")).font(.footnote).foregroundColor(theme.muted)
                                BudgetBar(ratio: overview.usedRatio)
                                HStack {
                                    Text(T("預算 \(MoneyFormat.text(overview.budgetMinor))"))
                                    Spacer()
                                    Text(T("已用 \(MoneyFormat.text(overview.spentMinor))"))
                                }
                                .font(.footnote).foregroundColor(theme.muted)
                            }
                        }
                        ForEach(overview.rows) { row in
                            Button { editing = row.item } label: { itemCard(row) }
                        }
                        let pools = store.book.budgetPools(ledgerId: store.activeLedgerId, periodKey: period.key)
                        ForEach(pools) { pool in
                            Button { viewingPool = pool } label: {
                                poolCard(pool, store.book.poolStats(pool, range: period.range, day: store.today))
                            }
                        }
                        let empty = overview.rows.isEmpty && pools.isEmpty
                        if empty {
                            Text(T("這一期還沒有預算")).foregroundColor(theme.muted).padding(.top, 8)
                        }
                        if empty && store.book.hasBudget(ledgerId: store.activeLedgerId, periodKey: previous.key) {
                            action(T("沿用上期預算"), "arrow.uturn.forward") {
                                store.copyBudget(from: previous.key, to: period.key)
                            }
                        }
                        action(T("新增分類預算"), "plus") { adding = true }
                        action(T("新增共享額度池"), "square.stack.3d.up") { addingPool = true }
                        if !empty {
                            let rules = (store.book.budgetSaveRules ?? []).filter {
                                $0.ledgerId == store.activeLedgerId && $0.periodKey == period.key
                            }.count
                            action(T("結餘自動轉帳"), "arrow.left.arrow.right",
                                   value: rules > 0 ? T("已啟用 \(rules) 項") : T("關閉")) { autoSaving = true }
                                .sheet(isPresented: $autoSaving) { AutoSaveList(periodKey: period.key) }
                        }
                        if period.range.end < store.today && overview.remainMinor > 0 {
                            action(T("結餘存入帳戶"), "tray.and.arrow.down") { movingSurplus = true }
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle(T("預算"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("關閉")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel(T("新增預算"))
                }
            }
            .sheet(isPresented: $adding) { BudgetForm(periodKey: period.key, item: nil) }
            .sheet(item: $editing) { BudgetForm(periodKey: $0.periodKey, item: $0) }
            .sheet(isPresented: $addingPool) { PoolForm(periodKey: period.key, pool: nil) }
            .sheet(item: $viewingPool) { PoolDetailView(poolId: $0.id, range: period.range) }
            .sheet(isPresented: $movingSurplus) { SurplusForm(remaining: overview.remainMinor) }
        }
        .navigationViewStyle(.stack)
    }

    private func poolCard(_ pool: BudgetPool, _ stats: PoolStats) -> some View {
        Card {
            VStack(spacing: 6) {
                HStack {
                    Label(pool.name, systemImage: "square.stack.3d.up.fill").foregroundColor(theme.text)
                    Spacer()
                    Text(T("剩 \(MoneyFormat.text(stats.periodRemainMinor))"))
                        .foregroundColor(stats.isPeriodOver ? theme.danger : theme.text).monospacedDigit()
                }
                BudgetBar(ratio: stats.periodBudgetMinor > 0
                          ? Double(stats.spentPeriodMinor) / Double(stats.periodBudgetMinor) : 0)
                HStack {
                    Text(T("今日可用 \(MoneyFormat.text(stats.todayRemainMinor))"))
                    Spacer()
                    Text(T("預算 \(MoneyFormat.text(stats.periodBudgetMinor))"))
                }
                .font(.caption).foregroundColor(theme.muted)
            }
        }
    }

    /// One full-width row per thing that can be done here, with its current setting.
    private func action(_ title: String, _ icon: String, value: String? = nil, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Card {
                HStack(spacing: 12) {
                    Image(systemName: icon).font(.title3).foregroundColor(theme.primary).frame(width: 28)
                    Text(title).foregroundColor(theme.text)
                    Spacer()
                    if let value { Text(value).foregroundColor(theme.muted) }
                    Image(systemName: "chevron.right").foregroundColor(theme.muted)
                }
                .frame(minHeight: 32)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        // The icons would otherwise be read out with the title.
        .accessibilityLabel(value.map { "\(title) \($0)" } ?? title)
    }

    private func step(_ icon: String, _ label: String, _ target: CivilDate) -> some View {
        Button { picked = target } label: { Image(systemName: icon).frame(width: 44, height: 32) }
            .accessibilityLabel(label)
    }

    private func itemCard(_ row: BudgetRow) -> some View {
        Card {
            VStack(spacing: 6) {
                HStack {
                    Label { Text(store.name(ofCategory: row.item.categoryId)) } icon: { CategoryIcon(icon: store.icon(ofCategory: row.item.categoryId)) }
                        .foregroundColor(theme.text)
                    if row.item.isDaily { Text(T("日均")).font(.caption2).foregroundColor(theme.primary) }
                    Spacer()
                    Text(T("剩 \(MoneyFormat.text(row.remainMinor))"))
                        .foregroundColor(row.remainMinor < 0 ? theme.danger : theme.text).monospacedDigit()
                }
                BudgetBar(ratio: row.usedRatio)
                HStack {
                    Text(T("預算 \(MoneyFormat.text(row.budgetMinor))"))
                    Spacer()
                    Text(T("已用 \(MoneyFormat.text(row.spentMinor))"))
                }
                .font(.caption).foregroundColor(theme.muted)
            }
        }
    }
}

/// 額度池詳情：本期用量、子項目與交易。
struct PoolDetailView: View {
    let poolId: String
    let range: DayRange

    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false

    var body: some View {
        NavigationView {
            List {
                if let pool = (store.book.budgetPools ?? []).first(where: { $0.id == poolId }) {
                    let stats = store.book.poolStats(pool, range: range, day: store.today)
                    let detail = store.book.poolDetail(pool, range: range)
                    Section(pool.name) {
                        line(pool.isDaily ? T("每日金額") : T("本期總額"), pool.amountMinor)
                        if pool.isDaily { line(T("本期總額"), stats.periodBudgetMinor) }
                        line(T("已用"), stats.spentPeriodMinor)
                        line(T("剩餘"), stats.periodRemainMinor)
                        line(T("今日可用"), stats.todayRemainMinor)
                    }
                    Section(T("子項目")) {
                        ForEach(detail.categories, id: \.id) { item in
                            HStack {
                                CategoryIcon(icon: store.icon(ofCategory: item.id)).frame(width: 24)
                                Text(store.name(ofCategory: item.id))
                                Spacer()
                                let own = pool.children?.first { $0.categoryId == item.id }
                                    .map { $0.item(of: pool).resolvedMinor(in: range) }
                                Text(MoneyFormat.text(item.spentMinor) + (own.map { " / " + MoneyFormat.text($0) } ?? ""))
                                    .monospacedDigit()
                            }
                        }
                    }
                    Section(T("本期交易")) {
                        if detail.entries.isEmpty { Text(T("這一期還沒有交易")).foregroundColor(.secondary) }
                        ForEach(detail.entries) { tx in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(store.name(ofCategory: tx.categoryId))
                                    Text(tx.note.isEmpty ? tx.dayKey : "\(tx.dayKey) · \(tx.note)")
                                        .font(.caption).foregroundColor(.secondary).lineLimit(1)
                                }
                                Spacer()
                                Text(MoneyFormat.text(tx.amountMinor)).monospacedDigit()
                            }
                        }
                    }
                }
            }
            .navigationTitle(T("額度池詳情"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("關閉")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(T("編輯")) { editing = true } }
            }
            .sheet(isPresented: $editing) {
                if let pool = (store.book.budgetPools ?? []).first(where: { $0.id == poolId }) {
                    PoolForm(periodKey: pool.periodKey, pool: pool)
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func line(_ title: String, _ amount: MinorAmount) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(MoneyFormat.text(amount)).monospacedDigit()
        }
    }
}

struct BudgetForm: View {
    let periodKey: String
    let item: BudgetItem?

    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var categoryId: String
    @State private var amount: String
    @State private var isDaily: Bool
    @State private var unit: DayRuleUnit
    @State private var values: Set<Int>
    @State private var formError: String?
    @State private var months = 1

    init(periodKey: String, item: BudgetItem?) {
        self.periodKey = periodKey
        self.item = item
        _categoryId = State(initialValue: item?.categoryId ?? "")
        _amount = State(initialValue: item.map { editableAmount($0.amountMinor) } ?? "")
        _isDaily = State(initialValue: item?.isDaily ?? false)
        _unit = State(initialValue: item?.ruleUnit ?? .weekday)
        _values = State(initialValue: Set(item?.ruleValues ?? []))
    }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    GroupedPicker(title: T("分類"), selection: $categoryId, groups: categoryGroups(store.categories(kind: .expense)))
                    Picker(T("金額方式"), selection: $isDaily) {
                        Text(T("固定金額")).tag(false)
                        Text(T("日均")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    TextField(isDaily ? T("每日金額") : T("本期金額"), text: $amount).keyboardType(.decimalPad)
                }
                if item == nil {
                    Section { Stepper(T("套用期數：\(months)"), value: $months, in: 1...12) }
                }
                if isDaily {
                    Section(T("適用日期")) {
                        Picker(T("規則"), selection: $unit) {
                            Text(T("依星期")).tag(DayRuleUnit.weekday)
                            Text(T("依日期")).tag(DayRuleUnit.monthday)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: unit) { _ in values = [] }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 6) {
                            ForEach(1...(unit == .weekday ? 7 : 31), id: \.self) { value in
                                Text(unit == .weekday ? weekdayNames(sundayFirst: false)[value - 1] : "\(value)")
                                    .frame(maxWidth: .infinity, minHeight: 32)
                                    .background(Circle().fill(values.contains(value) ? Color.accentColor.opacity(0.35) : Color.clear))
                                    .onTapGesture {
                                        if values.contains(value) { values.remove(value) } else { values.insert(value) }
                                    }
                            }
                        }
                    }
                }
                if let item {
                    Button(T("刪除預算"), role: .destructive) {
                        if store.deleteBudgetItem(id: item.id) { dismiss() }
                    }
                }
                if let formError { Text(formError).foregroundColor(.red) }
            }
            .navigationTitle(item == nil ? T("新增預算") : T("編輯預算"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(T("儲存"), action: save) }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func save() {
        guard !categoryId.isEmpty else { formError = T("請選擇分類"); return }
        guard let major = Double(amount.trimmingCharacters(in: .whitespaces)),
              let minor = try? MoneyScale.minor(fromMajor: major) else { formError = T("金額格式錯誤"); return }
        let saved = BudgetItem(id: item?.id ?? UUID().uuidString, ledgerId: store.activeLedgerId, periodKey: periodKey,
                               categoryId: categoryId, amountMinor: minor, isDaily: isDaily,
                               ruleUnit: isDaily ? unit : nil, ruleValues: isDaily ? values.sorted() : [])
        // The key's first day anchors the following periods.
        let later = item != nil ? [] : store.periodKeys(after: periodKey, count: months - 1)
        if store.saveBudgetItem(saved, alsoIn: later) {
            dismiss()
        } else {
            formError = store.lastError
            store.clearError()
        }
    }
}

/// 結餘自動轉帳: the whole period, each category budget and each pool can move what is left.
struct AutoSaveList: View {
    let periodKey: String
    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                Section(T("整期結餘")) {
                    row(T("全部結餘"), .total, "") { Image(systemName: "sum") }
                }
                let items = store.book.budgetItems(ledgerId: store.activeLedgerId, periodKey: periodKey)
                let pools = store.book.budgetPools(ledgerId: store.activeLedgerId, periodKey: periodKey)
                Section {
                    ForEach(items) { item in
                        row(store.name(ofCategory: item.categoryId), .item, item.id) {
                            CategoryIcon(icon: store.icon(ofCategory: item.categoryId))
                        }
                    }
                    ForEach(pools) { pool in
                        row(pool.name, .pool, pool.id) { Image(systemName: "square.stack.3d.up") }
                    }
                } header: {
                    if !items.isEmpty || !pools.isEmpty { Text(T("其他池")) }
                } footer: {
                    Text(T("固定預算在期間結束後轉帳；日均預算每天結算前一天。轉出帳戶餘額不足時，下次開啟 App 再試。"))
                }
            }
            .navigationTitle(T("結餘自動轉帳"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(T("關閉")) { dismiss() } } }
        }
        .navigationViewStyle(.stack)
    }

    private func row<Icon: View>(_ title: String, _ scope: BudgetSaveRule.Scope, _ refId: String,
                                 @ViewBuilder icon: () -> Icon) -> some View {
        let draft = BudgetSaveRule(ledgerId: store.activeLedgerId, periodKey: periodKey, scope: scope, refId: refId,
                                   sourceAccountId: "", targetAccountId: "")
        let current = store.book.budgetSaveRules?.first { $0.id == draft.id }
        return NavigationLink(destination: AutoSaveForm(draft: draft, current: current)) {
            HStack(spacing: 12) {
                icon().frame(width: 28)
                Text(title)
                Spacer()
                Text(current.map { T("存到 \(store.name(ofAccount: $0.targetAccountId))") } ?? T("關閉"))
                    .foregroundColor(.secondary)
            }
        }
    }
}

struct AutoSaveForm: View {
    let draft: BudgetSaveRule
    let current: BudgetSaveRule?

    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var source = ""
    @State private var target = ""
    @State private var formError: String?

    var body: some View {
        Form {
            AccountPicker(title: T("轉出帳戶"), selection: $source)
            GroupedPicker(title: T("轉入存錢筒"), selection: $target, groups: accountGroups(store.activeAccounts.filter { account in
                (store.book.jars ?? []).contains { $0.id == account.id }
            }))
            Toggle(T("事後修改時自動補轉差額"), isOn: Binding(
                get: { store.book.budgetSaveFollowsChanges == true },
                set: { on in store.run { $0.setBudgetSaveFollowsChanges(on) } }))
            Button(T("啟用")) {
                var rule = draft
                rule.sourceAccountId = source
                rule.targetAccountId = target
                if store.run({ try $0.saveBudgetSaveRule(rule) }) {
                    store.refreshDue()
                    dismiss()
                } else {
                    formError = store.takeError()
                }
            }
            if current != nil {
                Button(T("關閉自動轉帳"), role: .destructive) {
                    store.run { $0.deleteBudgetSaveRule(id: draft.id) }
                    dismiss()
                }
            }
            if let formError { Text(formError).foregroundColor(.red) }
        }
        .navigationTitle(T("自動轉帳"))
        .onAppear {
            if source.isEmpty { source = current?.sourceAccountId ?? "" }
            if target.isEmpty { target = current?.targetAccountId ?? "" }
        }
    }
}
