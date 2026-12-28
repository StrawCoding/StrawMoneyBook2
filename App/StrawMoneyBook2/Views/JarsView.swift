import SwiftUI
import StrawCore

/// 存錢筒，依 SMB `SavingsJarListPage.vue`：目標進度、存入、提領、自動存錢。
struct JarsView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false
    @State private var editing: SavingsJar?
    @State private var moving: Movement?

    struct Movement: Identifiable {
        let jarId: String
        let deposit: Bool
        var id: String { jarId + (deposit ? "+" : "-") }
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 12) {
                    if store.jars.isEmpty {
                        Text(T("還沒有存錢筒")).foregroundColor(theme.muted)
                    }
                    ForEach(store.jars) { jar in card(jar) }
                }
                .padding(16)
                .frame(maxWidth: .infinity)
            }
            .background(theme.bg.ignoresSafeArea())
            .navigationTitle(T("存錢筒"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("關閉")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel(T("新增存錢筒"))
                }
            }
            .sheet(isPresented: $adding) { JarForm(jar: nil) }
            .sheet(item: $editing) { JarForm(jar: $0) }
            .sheet(item: $moving) { MoveMoneyForm(title: $0.deposit ? T("存入") : T("提領"), fixedAccountId: $0.jarId, fixedIsDestination: $0.deposit) }
        }
        .navigationViewStyle(.stack)
    }

    private func card(_ jar: SavingsJar) -> some View {
        let balance = store.balance(ofAccountId: jar.id)
        return Card {
            VStack(spacing: 8) {
                HStack {
                    Text(store.name(ofAccount: jar.id)).font(.headline).foregroundColor(theme.text)
                    Spacer()
                    Text(store.money(balance, accountId: jar.id)).font(.headline).foregroundColor(theme.text).monospacedDigit()
                }
                if let target = jar.targetMinor, target > 0 {
                    let ratio = max(0, Double(balance) / Double(target))
                    BudgetBar(ratio: min(1, ratio))
                    Text(T("目標 \(store.money(target, accountId: jar.id)) · \(Int(ratio * 100))%"))
                        .font(.caption).foregroundColor(theme.muted)
                } else {
                    Text(T("不限目標")).font(.caption).foregroundColor(theme.muted)
                }
                if let rule = jar.autoRule {
                    Text(rule.paused ? T("自動存錢已暫停") : T("下次自動存 \(rule.next(after: store.today)?.description ?? "-")"))
                        .font(.caption).foregroundColor(theme.muted)
                }
                HStack {
                    Button(T("存入")) { moving = Movement(jarId: jar.id, deposit: true) }
                    Spacer()
                    Button(T("提領")) { moving = Movement(jarId: jar.id, deposit: false) }
                    Spacer()
                    Button(T("編輯")) { editing = jar }
                }
                .foregroundColor(theme.primary)
            }
        }
    }
}

/// A transfer with one side fixed: jar deposit/withdraw and card repayment.
struct MoveMoneyForm: View {
    let title: String
    let fixedAccountId: String
    let fixedIsDestination: Bool
    var suggestedMinor: MinorAmount = 0

    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var otherId = ""
    @State private var amount = ""
    @State private var date = Date()
    @State private var formError: String?
    @State private var loaded = false

    var body: some View {
        NavigationView {
            ThemedForm {
                GroupedPicker(title: fixedIsDestination ? T("轉出帳戶") : T("轉入帳戶"), selection: $otherId, groups: accountGroups(store.activeAccounts.filter { $0.id != fixedAccountId }))
                TextField(T("金額"), text: $amount).keyboardType(.decimalPad)
                DatePicker(T("日期"), selection: $date, displayedComponents: .date)
                if let formError { Text(formError).themeColor(\.danger) }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(T("確認"), action: save) }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                if suggestedMinor > 0 { amount = editableAmount(suggestedMinor) }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func save() {
        guard let minor = positiveMinor(amount) else { formError = T("請輸入大於 0 的金額"); return }
        guard !otherId.isEmpty else { formError = T("請選擇帳戶"); return }
        let ok = store.saveTransaction(
            id: nil, kind: .transfer,
            accountId: fixedIsDestination ? otherId : fixedAccountId,
            peerAccountId: fixedIsDestination ? fixedAccountId : otherId,
            categoryId: "", amountMajor: Double(minor) / 100, dayKey: DayKeys.key(for: date),
            extras: TransactionExtras(time: DayKeys.time(for: date), note: title))
        if ok {
            dismiss()
        } else {
            formError = store.lastError
            store.clearError()
        }
    }
}

struct JarForm: View {
    let jar: SavingsJar?

    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var target = ""
    @State private var auto = false
    @State private var inAssets = false
    @State private var sourceId = ""
    @State private var autoAmount = ""
    @State private var draft = ScheduleDraft()
    @State private var formError: String?
    @State private var loaded = false

    var body: some View {
        NavigationView {
            ThemedForm {
                Section {
                    TextField(T("名稱"), text: $name)
                    TextField(T("目標金額（選填）"), text: $target).keyboardType(.decimalPad)
                    Toggle(T("自動存錢"), isOn: $auto)
                    Toggle(T("列入總資產"), isOn: $inAssets)
                }
                if auto {
                    Section {
                        GroupedPicker(title: T("轉出帳戶"), selection: $sourceId, groups: accountGroups(store.activeAccounts.filter { $0.id != jar?.id }))
                        TextField(T("每次金額"), text: $autoAmount).keyboardType(.decimalPad)
                    }
                    ScheduleSection(draft: $draft)
                }
                if let jar {
                    Button(T("刪除存錢筒"), role: .destructive) {
                        if store.deleteJar(id: jar.id) {
                            dismiss()
                        } else {
                            formError = store.lastError
                            store.clearError()
                        }
                    }
                }
                if let formError { Text(formError).themeColor(\.danger) }
            }
            .navigationTitle(jar == nil ? T("新增存錢筒") : T("編輯存錢筒"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(T("儲存"), action: save) }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                guard let jar else { return }
                name = store.name(ofAccount: jar.id)
                inAssets = store.book.accounts.first { $0.id == jar.id }?.countsInAssets ?? false
                target = jar.targetMinor.map(editableAmount) ?? ""
                if let rule = jar.autoRule {
                    auto = true
                    draft = ScheduleDraft(rule)
                    sourceId = jar.autoSourceAccountId ?? ""
                    autoAmount = jar.autoAmountMinor.map(editableAmount) ?? ""
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func save() {
        var targetMinor: MinorAmount?
        if !target.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let value = positiveMinor(target) else { formError = T("目標金額格式錯誤"); return }
            targetMinor = value
        }
        var result = SavingsJar(id: jar?.id ?? UUID().uuidString, ledgerId: store.activeLedgerId, targetMinor: targetMinor)
        if auto {
            guard let value = positiveMinor(autoAmount) else { formError = T("請輸入每次金額"); return }
            result.autoSourceAccountId = sourceId
            result.autoAmountMinor = value
            result.autoRule = draft.rule(previous: jar?.autoRule, today: store.today)
        }
        if store.saveJar(result, name: name, includeInAssets: inAssets) {
            dismiss()
        } else {
            formError = store.lastError
            store.clearError()
        }
    }
}
