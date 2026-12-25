import SwiftUI
import StrawCore

/// 訂閱追蹤，依 SMB `SubscriptionListPage.vue`：到期自動記一筆支出。
struct SubscriptionsView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false
    @State private var editing: Subscription?

    var body: some View {
        NavigationView {
            List {
                if store.subscriptions.isEmpty {
                    Text("還沒有訂閱項目").foregroundColor(.secondary)
                }
                ForEach(store.subscriptions) { sub in
                    Button { editing = sub } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(sub.name).foregroundColor(.primary)
                                Text(sub.rule.paused ? "已暫停"
                                     : "下次扣款 \(sub.rule.next(after: store.today)?.description ?? "-")")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            Text(MoneyFormat.text(sub.amountMinor)).foregroundColor(.primary).monospacedDigit()
                        }
                    }
                }
            }
            .navigationTitle("訂閱追蹤")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("關閉") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("新增訂閱")
                }
            }
            .sheet(isPresented: $adding) { SubscriptionForm(subscription: nil) }
            .sheet(item: $editing) { SubscriptionForm(subscription: $0) }
        }
        .navigationViewStyle(.stack)
    }
}

struct SubscriptionForm: View {
    let subscription: Subscription?

    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var amount = ""
    @State private var accountId = ""
    @State private var categoryId = ""
    @State private var note = ""
    @State private var draft = ScheduleDraft()
    @State private var formError: String?
    @State private var loaded = false

    var body: some View {
        NavigationView {
            Form {
                Section {
                    TextField("名稱", text: $name)
                    TextField("金額", text: $amount).keyboardType(.decimalPad)
                    Picker("帳戶", selection: $accountId) {
                        Text("請選擇").tag("")
                        ForEach(store.activeAccounts) { Text($0.name).tag($0.id) }
                    }
                    Picker("分類", selection: $categoryId) {
                        Text("請選擇").tag("")
                        ForEach(store.categories(kind: .expense)) { Text($0.name).tag($0.id) }
                    }
                    TextField("備註（選填）", text: $note)
                }
                ScheduleSection(draft: $draft)
                if subscription == nil {
                    Text("開始日期若在過去，儲存後會補記到今天為止的每一期。").font(.footnote).foregroundColor(.secondary)
                }
                if let subscription {
                    Button("刪除訂閱", role: .destructive) {
                        if store.deleteSubscription(id: subscription.id) { dismiss() }
                    }
                }
                if let formError { Text(formError).foregroundColor(.red) }
            }
            .navigationTitle(subscription == nil ? "新增訂閱" : "編輯訂閱")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("儲存", action: save) }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                guard let sub = subscription else { return }
                name = sub.name
                amount = editableAmount(sub.amountMinor)
                accountId = sub.accountId
                categoryId = sub.categoryId
                note = sub.note
                draft = ScheduleDraft(sub.rule)
            }
        }
        .navigationViewStyle(.stack)
    }

    private func save() {
        guard let minor = positiveMinor(amount) else { formError = "請輸入大於 0 的金額"; return }
        guard !accountId.isEmpty, !categoryId.isEmpty else { formError = "請選擇帳戶與分類"; return }
        let sub = Subscription(id: subscription?.id ?? UUID().uuidString, ledgerId: store.activeLedgerId, name: name,
                               amountMinor: minor, accountId: accountId, categoryId: categoryId, note: note,
                               rule: draft.rule(previous: subscription?.rule, today: store.today))
        if store.saveSubscription(sub) {
            dismiss()
        } else {
            formError = store.lastError
            store.clearError()
        }
    }
}
