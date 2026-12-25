import SwiftUI
import StrawCore

/// 報銷與請款單，依 SMB：勾選可報銷支出組成請款單，收款後記入帳戶。
struct ClaimsView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<String> = []
    @State private var title = ""
    @State private var paying: ClaimSheet?
    @State private var deleting: ClaimSheet?

    var body: some View {
        let open = store.book.unclaimedExpenses(ledgerId: store.activeLedgerId)
        NavigationView {
            List {
                Section("待請款支出") {
                    if open.isEmpty {
                        Text("記帳時在附加資訊開啟「可報銷」，就會出現在這裡").font(.footnote).foregroundColor(.secondary)
                    }
                    ForEach(open) { tx in expenseRow(tx) }
                    if !picked.isEmpty {
                        TextField("請款單名稱", text: $title)
                        Button("建立請款單（\(picked.count) 筆）") {
                            if store.createClaim(title: title, transactionIds: Array(picked)) { picked = []; title = "" }
                        }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                Section("請款單") {
                    if store.claims.isEmpty { Text("還沒有請款單").foregroundColor(.secondary) }
                    ForEach(store.claims) { sheet in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(sheet.title)
                                Spacer()
                                Text(MoneyFormat.text(store.book.claimTotal(sheet)))
                            }
                            Text(sheet.paidDay.map { "已收款 \($0)" } ?? "未收款 · \(sheet.transactionIds.count) 筆")
                                .font(.caption).foregroundColor(.secondary)
                            HStack {
                                if sheet.paidDay == nil { Button("收款") { paying = sheet } }
                                Spacer()
                                Button("刪除", role: .destructive) { deleting = sheet }
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
            .navigationTitle("報銷與請款單")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("關閉") { dismiss() } } }
            .sheet(item: $paying) { PayClaimForm(sheet: $0) }
            .confirmationDialog("刪除請款單？支出會回到待請款，收款紀錄一併刪除。",
                                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button("刪除", role: .destructive) { if let id = deleting?.id { store.deleteClaim(id: id) } }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func expenseRow(_ tx: StrawCore.Transaction) -> some View {
        let on = picked.contains(tx.id)
        let label: String = tx.dayKey + " " + store.title(of: tx)
        return Button {
            if on { picked.remove(tx.id) } else { picked.insert(tx.id) }
        } label: {
            HStack {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                Image(systemName: store.icon(ofCategory: tx.categoryId)).frame(width: 24)
                Text(label).foregroundColor(.primary)
                Spacer()
                Text(MoneyFormat.text(tx.amountMinor)).foregroundColor(.primary)
            }
        }
    }
}

struct PayClaimForm: View {
    let sheet: ClaimSheet

    @EnvironmentObject private var store: BookStore
    @State private var accountId = ""
    @State private var date = Date()

    var body: some View {
        SheetForm(title: "收款", save: {
            guard !accountId.isEmpty else { return "請選擇帳戶" }
            return store.formResult(store.payClaim(id: sheet.id, accountId: accountId, day: DayKeys.key(for: date)))
        }) {
            Text("\(sheet.title)　\(MoneyFormat.text(store.book.claimTotal(sheet)))")
            AccountPicker(title: "收款帳戶", selection: $accountId)
            DatePicker("日期", selection: $date, displayedComponents: .date)
        }
    }
}
