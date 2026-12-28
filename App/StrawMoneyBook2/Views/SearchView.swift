import SwiftUI
import StrawCore

/// 搜尋交易，依 SMB `TransactionSearchPage.vue`含批次刪除與改分類。
struct SearchView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var keyword = ""
    @State private var useDates = false
    @State private var start = Date()
    @State private var end = Date()
    @State private var editing: StrawCore.Transaction?
    @State private var selecting = false
    @State private var selected: Set<String> = []
    @State private var confirming = false
    @State private var message: String?
    @State private var batchEditing = false

    var body: some View {
        let results = store.search(keyword,
                                   from: useDates ? CivilDate(dayKey: DayKeys.key(for: start)) : nil,
                                   to: useDates ? CivilDate(dayKey: DayKeys.key(for: end)) : nil)
        NavigationView {
            ZStack {
                theme.bg.ignoresSafeArea()
                ScrollView {
                    LazyVStack(spacing: 10) {
                        Card {
                            VStack(spacing: 8) {
                                TextField(T("搜尋備註、分類、帳戶或金額"), text: $keyword)
                                    .disableAutocorrection(true)
                                Toggle(T("限定日期範圍"), isOn: $useDates)
                                if useDates {
                                    DatePicker(T("開始日期"), selection: $start, displayedComponents: .date)
                                    DatePicker(T("結束日期"), selection: $end, displayedComponents: .date)
                                }
                            }
                            .foregroundColor(theme.text)
                        }
                        Text(T("共 \(results.count) 筆")).font(.footnote).foregroundColor(theme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if results.isEmpty {
                            Text(T("找不到符合的交易")).foregroundColor(theme.muted)
                        }
                        ForEach(results) { tx in
                            Button {
                                if !selecting { editing = tx }
                                else if selected.contains(tx.id) { selected.remove(tx.id) }
                                else { selected.insert(tx.id) }
                            } label: {
                                HStack {
                                    if selecting { Image(systemName: selected.contains(tx.id) ? "checkmark.circle.fill" : "circle") }
                                    TransactionCard(tx: tx)
                                }
                            }
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle(T("搜尋交易"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("關閉")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(selecting ? T("完成") : T("選取")) { selecting.toggle(); selected = [] }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    if selecting {
                        Button(T("全選")) { selected = Set(results.map(\.id)) }
                        Spacer()
                        Menu(T("改分類")) {
                            ForEach(categoryGroups(store.categories(kind: .expense) + store.categories(kind: .income))) { group in
                                Section(group.title) {
                                    ForEach(group.options) { category in
                                        Button { finish(store.recategorize(selected, to: category.id)) } label: {
                                            Label { Text(category.name) } icon: { CategoryIcon(icon: category.icon) }
                                        }
                                    }
                                }
                            }
                        }
                        .disabled(selected.isEmpty)
                        Spacer()
                        Button(T("批次編輯")) { batchEditing = true }
                            .disabled(selected.isEmpty)
                            .sheet(isPresented: $batchEditing) {
                                BatchEditForm(ids: selected) { finish($0) }
                            }
                        Spacer()
                        Button(T("刪除 \(selected.count)"), role: .destructive) { confirming = true }.disabled(selected.isEmpty)
                    }
                }
            }
            .onChange(of: results.map(\.id)) { selected.formIntersection($0) }
            .confirmationDialog(T("刪除 \(selected.count) 筆交易？"), isPresented: $confirming, titleVisibility: .visible) {
                Button(T("刪除"), role: .destructive) { finish(store.deleteTransactions(selected)) }
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button(T("好"), role: .cancel) {}
            }
            .sheet(item: $editing) { EntryView(editing: $0) }
        }
        .navigationViewStyle(.stack)
    }

    private func finish(_ skipped: Int?) {
        if let skipped, skipped > 0 { message = T("有 \(skipped) 筆類型不符或由其他功能管理，未變更") }
        selected = []
    }
}

/// 批次編輯: only the fields set here are changed.
struct BatchEditForm: View {
    let ids: Set<String>
    let done: (Int) -> Void

    @EnvironmentObject private var store: BookStore
    @State private var reimbursable = 0
    @State private var inBudget = 0
    @State private var inAnalysis = 0
    @State private var noteMode = 0
    @State private var note = ""

    var body: some View {
        SheetForm(title: T("批次編輯 \(ids.count) 筆"), save: {
            func flag(_ value: Int) -> Bool? { value == 0 ? nil : value == 1 }
            let edit: NoteEdit? = noteMode == 1 ? .replace(note) : noteMode == 2 ? .append(note)
                : noteMode == 3 ? .clear : nil
            var skipped = 0
            guard store.run({
                skipped = $0.batchEdit(ids: ids, reimbursable: flag(reimbursable), inBudget: flag(inBudget),
                                       inAnalysis: flag(inAnalysis), note: edit)
            }) else { return store.takeError() }
            done(skipped)
            return nil
        }) {
            choice(T("可報銷"), $reimbursable)
            choice(T("紀錄預算"), $inBudget)
            choice(T("紀錄收支"), $inAnalysis)
            Picker(T("備註"), selection: $noteMode) {
                Text(T("不變")).tag(0)
                Text(T("取代")).tag(1)
                Text(T("附加在後")).tag(2)
                Text(T("清除")).tag(3)
            }
            if noteMode == 1 || noteMode == 2 { TextField(T("備註內容"), text: $note) }
        }
    }

    private func choice(_ title: String, _ value: Binding<Int>) -> some View {
        Picker(title, selection: value) {
            Text(T("不變")).tag(0)
            Text(T("是")).tag(1)
            Text(T("否")).tag(2)
        }
    }
}
