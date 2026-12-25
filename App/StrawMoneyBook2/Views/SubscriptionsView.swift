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
                    Text(T("還沒有訂閱項目")).foregroundColor(.secondary)
                }
                ForEach(store.subscriptions) { sub in
                    Button { editing = sub } label: {
                        HStack {
                            CategoryIcon(icon: store.icon(ofCategory: sub.categoryId)).frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(sub.name).foregroundColor(.primary)
                                Text(sub.rule.paused ? T("已暫停")
                                     : T("下次扣款 \(sub.rule.next(after: store.today)?.description ?? "-")"))
                                    .font(.caption).foregroundColor(.secondary)
                                if sub.accountId.isEmpty || sub.categoryId.isEmpty {
                                    Text(T("缺少帳戶或分類，請點開補上")).font(.caption).foregroundColor(.red)
                                }
                            }
                            Spacer()
                            Text(MoneyFormat.text(sub.amountMinor)).foregroundColor(.primary).monospacedDigit()
                        }
                    }
                }
            }
            .navigationTitle(T("訂閱追蹤"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("關閉")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel(T("新增訂閱"))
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
                    TextField(T("名稱"), text: $name)
                    TextField(T("金額"), text: $amount).keyboardType(.decimalPad)
                    GroupedPicker(title: T("帳戶"), selection: $accountId, groups: accountGroups(store.activeAccounts))
                    GroupedPicker(title: T("分類"), selection: $categoryId, groups: categoryGroups(store.categories(kind: .expense)))
                    TextField(T("備註（選填）"), text: $note)
                }
                ScheduleSection(draft: $draft)
                if subscription == nil {
                    Text(T("開始日期若在過去，儲存後會補記到今天為止的每一期。")).font(.footnote).foregroundColor(.secondary)
                }
                if let subscription {
                    Button(T("刪除訂閱"), role: .destructive) {
                        if store.deleteSubscription(id: subscription.id) { dismiss() }
                    }
                }
                if let formError { Text(formError).foregroundColor(.red) }
            }
            .navigationTitle(subscription == nil ? T("新增訂閱") : T("編輯訂閱"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(T("儲存"), action: save) }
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
        guard let minor = positiveMinor(amount) else { formError = T("請輸入大於 0 的金額"); return }
        guard !accountId.isEmpty, !categoryId.isEmpty else { formError = T("請選擇帳戶與分類"); return }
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
