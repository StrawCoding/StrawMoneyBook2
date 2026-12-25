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
                                TextField("搜尋備註、分類、帳戶或金額", text: $keyword)
                                    .disableAutocorrection(true)
                                Toggle("限定日期範圍", isOn: $useDates)
                                if useDates {
                                    DatePicker("開始日期", selection: $start, displayedComponents: .date)
                                    DatePicker("結束日期", selection: $end, displayedComponents: .date)
                                }
                            }
                            .foregroundColor(theme.text)
                        }
                        Text("共 \(results.count) 筆").font(.footnote).foregroundColor(theme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if results.isEmpty {
                            Text("找不到符合的交易").foregroundColor(theme.muted)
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
            .navigationTitle("搜尋交易")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("關閉") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(selecting ? "完成" : "選取") { selecting.toggle(); selected = [] }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    if selecting {
                        Button("全選") { selected = Set(results.map(\.id)) }
                        Spacer()
                        Menu("改分類") {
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
                        Button("刪除 \(selected.count)", role: .destructive) { confirming = true }.disabled(selected.isEmpty)
                    }
                }
            }
            .confirmationDialog("刪除 \(selected.count) 筆交易？", isPresented: $confirming, titleVisibility: .visible) {
                Button("刪除", role: .destructive) { finish(store.deleteTransactions(selected)) }
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("好", role: .cancel) {}
            }
            .sheet(item: $editing) { EntryView(editing: $0) }
        }
        .navigationViewStyle(.stack)
    }

    private func finish(_ skipped: Int?) {
        if let skipped, skipped > 0 { message = "有 \(skipped) 筆類型不符或由其他功能管理，未變更" }
        selected = []
    }
}
