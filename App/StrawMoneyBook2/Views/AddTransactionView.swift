import SwiftUI
import StrawCore

/// 快速新增：金額支援四則運算（例如 `120+35*2`），由 StrawCore 的 AmountExpression 計算。
struct AddTransactionView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss

    @State private var kind: CategoryKind = .expense
    @State private var amountText = ""
    @State private var accountId = ""
    @State private var categoryId = ""
    @State private var date = Date()
    @State private var note = ""
    @State private var formError: String?

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Picker("類型", selection: $kind) {
                        Text("支出").tag(CategoryKind.expense)
                        Text("收入").tag(CategoryKind.income)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: kind) { _ in categoryId = "" }
                }

                Section("金額") {
                    TextField("例如 120 或 120+35*2", text: $amountText)
                        .keyboardType(.numbersAndPunctuation)
                    if let value = parsedAmount {
                        Text("= \(MoneyFormat.text((try? MoneyScale.minor(fromMajor: value)) ?? 0))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("分類與帳戶") {
                    Picker("分類", selection: $categoryId) {
                        Text("請選擇").tag("")
                        ForEach(store.categories(kind: kind)) { c in
                            Text(c.name).tag(c.id)
                        }
                    }
                    Picker("帳戶", selection: $accountId) {
                        Text("請選擇").tag("")
                        ForEach(store.activeAccounts) { a in
                            Text(a.name).tag(a.id)
                        }
                    }
                }

                Section("日期與備註") {
                    DatePicker("日期", selection: $date, displayedComponents: .date)
                    TextField("備註（選填）", text: $note)
                }

                if let formError {
                    Section {
                        Text(formError).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("新增交易")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存", action: save)
                }
            }
            .onAppear {
                if accountId.isEmpty { accountId = store.activeAccounts.first?.id ?? "" }
            }
        }
        .navigationViewStyle(.stack)
    }

    private var parsedAmount: Double? {
        AmountExpression.evaluate(AmountExpression.normalizeSource(amountText))
    }

    private func save() {
        guard let major = parsedAmount, major > 0 else {
            formError = "請輸入大於 0 的金額"
            return
        }
        guard !categoryId.isEmpty else { formError = "請選擇分類"; return }
        guard !accountId.isEmpty else { formError = "請選擇帳戶"; return }

        let ok = store.addTransaction(
            accountId: accountId,
            categoryId: categoryId,
            kind: kind,
            amountMajor: major,
            dayKey: DayKeys.key(for: date),
            note: note
        )
        if ok {
            dismiss()
        } else {
            formError = store.lastError
            store.clearError()   // shown inline; don't also raise the root alert
        }
    }
}
