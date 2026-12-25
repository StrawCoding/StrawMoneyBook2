import SwiftUI
import StrawCore

/// 借貸，依 SMB：借出／借入、分次還款（本金與利息）。
struct LoansView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false
    @State private var repaying: Loan?
    @State private var deleting: Loan?

    var body: some View {
        NavigationView {
            List {
                if store.loans.isEmpty { Text("還沒有借貸紀錄").foregroundColor(.secondary) }
                ForEach(store.loans) { loan in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("\(loan.isLend ? "借出" : "借入")　\(loan.counterparty)")
                            Spacer()
                            Text(MoneyFormat.text(loan.outstandingMinor)).monospacedDigit()
                        }
                        Text("本金 \(MoneyFormat.text(loan.principalMinor)) · \(loan.dayKey)\(loan.outstandingMinor == 0 ? " · 已結清" : "")")
                            .font(.caption).foregroundColor(.secondary)
                        ForEach(loan.payments) { p in
                            Text("\(p.dayKey) 本金 \(MoneyFormat.text(p.principalMinor))，利息 \(MoneyFormat.text(p.interestMinor))")
                                .font(.caption).foregroundColor(.secondary)
                        }
                        HStack {
                            if loan.outstandingMinor > 0 {
                                Button(loan.isLend ? "收款" : "還款") { repaying = loan }
                            }
                            Spacer()
                            Button("刪除", role: .destructive) { deleting = loan }
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            .navigationTitle("借貸")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("關閉") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("新增借貸")
                }
            }
            .sheet(isPresented: $adding) { LoanForm() }
            .sheet(item: $repaying) { RepayForm(loan: $0) }
            .confirmationDialog("刪除這筆借貸？相關的金流紀錄會一併刪除。",
                                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button("刪除", role: .destructive) { if let id = deleting?.id { store.deleteLoan(id: id) } }
            }
        }
        .navigationViewStyle(.stack)
    }
}

struct AccountPicker: View {
    let title: String
    @Binding var selection: String
    @EnvironmentObject private var store: BookStore

    var body: some View {
        Picker(title, selection: $selection) {
            Text("請選擇").tag("")
            ForEach(store.activeAccounts) { Text($0.name).tag($0.id) }
        }
    }
}

/// Shared frame for the small input forms.
struct SheetForm<Content: View>: View {
    let title: String
    /// Returns an error message, or nil when saved.
    let save: () -> String?
    @ViewBuilder let content: () -> Content

    @Environment(\.dismiss) private var dismiss
    @State private var formError: String?

    var body: some View {
        NavigationView {
            Form {
                content()
                if let formError { Text(formError).foregroundColor(.red) }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") {
                        if let message = save() { formError = message } else { dismiss() }
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}

extension BookStore {
    /// Turns a command result into the form's error message.
    func formResult(_ ok: Bool) -> String? {
        guard !ok else { return nil }
        defer { clearError() }
        return lastError ?? "儲存失敗"
    }
}

struct LoanForm: View {
    @EnvironmentObject private var store: BookStore
    @State private var isLend = true
    @State private var name = ""
    @State private var amount = ""
    @State private var accountId = ""
    @State private var date = Date()
    @State private var note = ""

    var body: some View {
        SheetForm(title: "新增借貸", save: save) {
            Picker("類型", selection: $isLend) {
                Text("借出").tag(true)
                Text("借入").tag(false)
            }
            .pickerStyle(.segmented)
            TextField("對象", text: $name)
            TextField("金額", text: $amount).keyboardType(.decimalPad)
            AccountPicker(title: "帳戶", selection: $accountId)
            DatePicker("日期", selection: $date, displayedComponents: .date)
            TextField("備註（選填）", text: $note)
        }
    }

    private func save() -> String? {
        guard let value = positiveMinor(amount) else { return "請輸入大於 0 的金額" }
        guard !accountId.isEmpty else { return "請選擇帳戶" }
        return store.formResult(store.addLoan(counterparty: name, isLend: isLend, amount: value,
                                              day: DayKeys.key(for: date), accountId: accountId, note: note))
    }
}

struct RepayForm: View {
    let loan: Loan

    @EnvironmentObject private var store: BookStore
    @State private var principal = ""
    @State private var interest = ""
    @State private var accountId = ""
    @State private var date = Date()

    var body: some View {
        SheetForm(title: loan.isLend ? "收款" : "還款", save: save) {
            TextField("本金（剩 \(MoneyFormat.text(loan.outstandingMinor))）", text: $principal).keyboardType(.decimalPad)
            TextField("利息（選填）", text: $interest).keyboardType(.decimalPad)
            AccountPicker(title: "帳戶", selection: $accountId)
            DatePicker("日期", selection: $date, displayedComponents: .date)
        }
    }

    private func save() -> String? {
        let principalMinor = principal.isEmpty ? 0 : positiveMinor(principal)
        let interestMinor = interest.isEmpty ? 0 : positiveMinor(interest)
        guard let p = principalMinor, let i = interestMinor else { return "金額格式錯誤" }
        guard !accountId.isEmpty else { return "請選擇帳戶" }
        return store.formResult(store.repayLoan(id: loan.id, principal: p, interest: i,
                                                day: DayKeys.key(for: date), accountId: accountId))
    }
}
