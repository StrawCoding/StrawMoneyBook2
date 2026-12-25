import SwiftUI
import StrawCore

/// 帳戶詳情，依 SMB `AccountDetailPage.vue`：帳戶資料、交易紀錄（含每筆後餘額）、封存。
struct AccountDetailView: View {
    let accountId: String

    @EnvironmentObject private var store: BookStore
    @Environment(\.theme) private var theme
    @State private var editingAccount = false
    @State private var editing: StrawCore.Transaction?
    @State private var confirmingArchive = false

    var body: some View {
        let account = store.book.accounts.first { $0.id == accountId }
        let rows = store.book.history(accountId: accountId)
        ZStack {
            theme.bg.ignoresSafeArea()
            ScrollView {
                LazyVStack(spacing: 12) {
                    if let account {
                        info(account)
                        history(rows)
                        if account.isArchived {
                            Button("恢復帳戶") { store.setArchived(false, accountId: accountId) }
                        } else {
                            Button("封存帳戶", role: .destructive) { confirmingArchive = true }
                        }
                    }
                }
                .padding(16)
            }
        }
        .navigationTitle("帳戶詳情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if account?.isArchived == false {
                Button("編輯") { editingAccount = true }
            }
        }
        .sheet(isPresented: $editingAccount) { AccountForm(account: account) }
        .sheet(item: $editing) { EntryView(editing: $0) }
        .confirmationDialog("封存這個帳戶？交易紀錄會保留。", isPresented: $confirmingArchive, titleVisibility: .visible) {
            Button("封存帳戶", role: .destructive) { store.setArchived(true, accountId: accountId) }
        }
    }

    private func info(_ account: Account) -> some View {
        let balance = store.balance(of: account)
        let credit = account.accountKind == .credit
        return Card {
            VStack(spacing: 8) {
                HStack {
                    Text(account.name).font(.title3.weight(.bold)).foregroundColor(theme.text)
                    Spacer()
                    Text(MoneyFormat.text(balance)).font(.title3.weight(.bold)).foregroundColor(theme.text).monospacedDigit()
                }
                if account.isArchived {
                    Text("此帳戶已封存").font(.footnote).foregroundColor(theme.danger)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                line("帳戶類型", credit ? "信用帳戶" : "現金帳戶")
                if credit {
                    let debt = max(0, -max(balance, -MinorAmount.max))
                    line("目前欠款", MoneyFormat.text(debt))
                    if let limit = account.creditLimitMinor {
                        line("信用額度", MoneyFormat.text(limit))
                        line("可用額度", MoneyFormat.text(max(0, limit - min(debt, limit))))
                    }
                    line("結帳日", account.closeDay.map { "每月 \($0) 日" } ?? "未設定")
                    line("繳款日", account.dueDay.map { "每月 \($0) 日" } ?? "未設定")
                } else {
                    line("所屬群組", account.group ?? "未分組")
                    line("列入群組統計", account.countsInGroup ? "是" : "否")
                }
                line("列入資產", account.countsInAssets ? "是" : "否")
            }
        }
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundColor(theme.muted)
            Spacer()
            Text(value).foregroundColor(theme.text)
        }
        .font(.subheadline)
    }

    @ViewBuilder
    private func history(_ rows: [AccountHistoryRow]) -> some View {
        Text("交易紀錄（\(rows.count) 筆）").font(.title3.weight(.bold)).foregroundColor(theme.text)
            .frame(maxWidth: .infinity, alignment: .leading)
        ForEach(rows) { item in
            let tx = item.transaction
            Button { editing = tx } label: {
                Card {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            if tx.kind != .transfer && !tx.categoryId.isEmpty {
                                CategoryIcon(icon: store.icon(ofCategory: tx.categoryId)).frame(width: 24)
                            }
                            Text(store.title(of: tx))
                                .foregroundColor(theme.text)
                            Text([tx.dayKey, tx.time, tx.note.isEmpty ? nil : tx.note].compactMap { $0 }.joined(separator: "  "))
                                .font(.caption).foregroundColor(theme.muted).lineLimit(1)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(MoneyFormat.text(item.changeMinor, signed: true))
                                .foregroundColor(item.changeMinor < 0 ? theme.danger : theme.ok)
                            Text("餘額 \(MoneyFormat.text(item.balanceAfterMinor))")
                                .font(.caption).foregroundColor(theme.muted)
                        }
                        .monospacedDigit()
                    }
                }
            }
        }
    }
}

/// 新增或編輯帳戶。
struct AccountForm: View {
    let account: Account?
    var initialKind: AccountKind = .cash

    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var profile = AccountProfile(name: "")
    @State private var opening = ""
    @State private var limit = ""
    @State private var formError: String?
    @State private var loaded = false

    var body: some View {
        NavigationView {
            Form {
                Section {
                    TextField("帳戶名稱", text: $profile.name)
                    Picker("幣別", selection: $profile.currency) {
                        ForEach(currencyCodes, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("帳戶類型", selection: $profile.kind) {
                        Text("現金帳戶").tag(AccountKind.cash)
                        Text("信用帳戶").tag(AccountKind.credit)
                    }
                    if profile.kind == .cash {
                        TextField("所屬群組（選填）", text: $profile.group)
                    }
                }
                Section("圖示") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 10) {
                        ForEach(accountIcons, id: \.self) { icon in
                            CategoryIcon(icon: icon)
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(profile.icon == icon ? Color.accentColor.opacity(0.3) : Color.clear))
                                .onTapGesture { profile.icon = profile.icon == icon ? "" : icon }
                        }
                    }
                }
                Section(profile.kind == .cash ? "期初金額" : "目前欠款") {
                    TextField("0", text: $opening).keyboardType(.numbersAndPunctuation)
                }
                if profile.kind == .credit {
                    Section("信用卡") {
                        TextField("信用額度（選填）", text: $limit).keyboardType(.decimalPad)
                        dayPicker("結帳日", $profile.closeDay)
                        dayPicker("繳款日", $profile.dueDay)
                    }
                }
                Section {
                    Toggle("列入資產", isOn: $profile.includeInAssets)
                    if profile.kind == .cash {
                        Toggle("列入群組統計", isOn: $profile.includeInGroupStatistics)
                    }
                }
                if let formError { Text(formError).foregroundColor(.red) }
            }
            .navigationTitle(account == nil ? "新增帳戶" : "編輯帳戶")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("儲存", action: save) }
            }
            .onAppear(perform: load)
        }
        .navigationViewStyle(.stack)
    }

    private func dayPicker(_ title: String, _ selection: Binding<Int?>) -> some View {
        Picker(title, selection: selection) {
            Text("未設定").tag(Int?.none)
            ForEach(1...31, id: \.self) { Text("\($0) 日").tag(Int?.some($0)) }
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let account else { profile.kind = initialKind; return }
        profile = account.profile
        opening = String(format: "%.2f", Double(profile.openingMinor) / 100)
        limit = profile.creditLimitMinor.map { String(format: "%.2f", Double($0) / 100) } ?? ""
    }

    /// Empty means zero; anything unparsable is rejected.
    private func minor(_ text: String) -> MinorAmount? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return 0 }
        guard let value = Double(trimmed) else { return nil }
        return try? MoneyScale.minor(fromMajor: value)
    }

    private func save() {
        guard let openingMinor = minor(opening) else { formError = "金額格式錯誤"; return }
        var result = profile
        result.openingMinor = openingMinor
        if limit.trimmingCharacters(in: .whitespaces).isEmpty {
            result.creditLimitMinor = nil
        } else {
            guard let value = minor(limit) else { formError = "信用額度格式錯誤"; return }
            result.creditLimitMinor = value
        }
        if store.saveAccount(id: account?.id, profile: result) {
            dismiss()
        } else {
            formError = store.lastError
            store.clearError()
        }
    }
}
