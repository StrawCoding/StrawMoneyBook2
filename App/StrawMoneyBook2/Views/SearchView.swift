import SwiftUI
import StrawCore

/// 搜尋交易，依 SMB `TransactionSearchPage.vue`（批次操作尚未移植）。
struct SearchView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var keyword = ""
    @State private var useDates = false
    @State private var start = Date()
    @State private var end = Date()
    @State private var editing: StrawCore.Transaction?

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
                            Button { editing = tx } label: { TransactionCard(tx: tx) }
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("搜尋交易")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("關閉") { dismiss() } } }
            .sheet(item: $editing) { EntryView(editing: $0) }
        }
        .navigationViewStyle(.stack)
    }
}
