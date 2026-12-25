import SwiftUI
import StrawCore

/// 首頁：本月收支摘要、交易流，右下角浮動新增按鈕（SMB 規則：FAB 不可刪）。
struct HomeView: View {
    @EnvironmentObject private var store: BookStore
    @State private var showingAdd = false
    private var range: DayRange { store.currentPeriod() }

    var body: some View {
        NavigationView {
            let summary = store.summary(in: range)
            List {
                Section {
                    HStack {
                        stat("收入", summary.incomeMinor, color: .green)
                        Spacer()
                        stat("支出", -summary.expenseMinor, color: .red)
                        Spacer()
                        stat("結餘", summary.netMinor, color: .primary)
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text(DayKeys.title(for: range, payCycle: store.activePayDay != nil))
                }

                Section("交易") {
                    let rows = store.transactions(in: range)
                    if rows.isEmpty {
                        Text("本月尚無交易").foregroundStyle(.secondary)
                    }
                    ForEach(rows) { tx in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.name(ofCategory: tx.categoryId))
                                Text("\(tx.dayKey) · \(store.name(ofAccount: tx.accountId))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(MoneyFormat.text(tx.amountMinor, signed: true))
                                .foregroundStyle(tx.amountMinor < 0 ? .red : .green)
                                .monospacedDigit()
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                store.deleteTransaction(id: tx.id)
                            } label: {
                                Label("刪除", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .navigationTitle("StrawMoneyBook2")
            .overlay(alignment: .bottomTrailing) {
                Button {
                    showingAdd = true
                } label: {
                    Image(systemName: "plus")
                        .font(.title2.bold())
                        .foregroundColor(.white)
                        .frame(width: 56, height: 56)
                        .background(Circle().fill(Color.accentColor))
                        .shadow(radius: 4, y: 2)
                }
                .accessibilityLabel("新增交易")
                .padding(20)
            }
            .sheet(isPresented: $showingAdd) {
                AddTransactionView()
            }
            .alert("錯誤", isPresented: Binding(
                get: { store.lastError != nil },
                set: { if !$0 { store.clearError() } }
            )) {
                Button("好") { store.clearError() }
            } message: {
                Text(store.lastError ?? "")
            }
        }
        .navigationViewStyle(.stack)
    }

    private func stat(_ title: String, _ minor: MinorAmount, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(MoneyFormat.text(minor, signed: false))
                .font(.headline)
                .foregroundStyle(color)
                .monospacedDigit()
        }
    }
}
