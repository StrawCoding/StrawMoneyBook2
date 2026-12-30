import SwiftUI
import StrawCore

/// 資產，依 SMB `views/assets.vue`：總資產／可支配／負債、資產簡表、資產帳戶群組。
struct AccountsView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.theme) private var theme
    /// Collapsed groups as "ledgerId/group", kept between launches.
    @AppStorage("assets.collapsed") private var collapsedRaw = ""
    @State private var showingInfo = false
    @State private var managing = false
    @State private var drill: Drill?

    private enum Drill: String, Identifiable {
        case lend, borrow, securities, cards
        var id: String { rawValue }
    }

    private struct Group: Identifiable {
        let id: String
        let accounts: [Account]
        let totalMinor: MinorAmount
    }

    /// Credit cards are managed from the summary row, not listed here (as in SMB).
    private var groups: [Group] {
        var order: [String] = []
        var members: [String: [Account]] = [:]
        for account in store.activeAccounts where account.accountKind != .credit {
            let name = account.group ?? T("未分組")
            if members[name] == nil { order.append(name) }
            members[name, default: []].append(account)
        }
        return order.map { name in
            let list = members[name]!
            let total = list.filter { $0.countsInGroup }.reduce(MinorAmount(0)) { sum, account in
                let (value, overflow) = sum.addingReportingOverflow(store.baseBalance(of: account))
                return overflow ? sum : value
            }
            return Group(id: name, accounts: list, totalMinor: total)
        }
    }

    var body: some View {
        NavigationView {
            ZStack {
                theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 12) {
                        hero
                        summaryList
                        accountList
                    }
                    .padding(16)
                }
            }
            .navigationTitle(T("資產"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Menu {
                        ForEach(store.book.ledgers) { ledger in
                            Button(ledger.name) { store.activeLedgerId = ledger.id }
                        }
                    } label: {
                        Label(store.activeLedgerName, systemImage: "book.closed").labelStyle(.titleAndIcon)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { managing = true } label: { Image(systemName: "gearshape.fill") }
                        .accessibilityLabel(T("管理帳戶"))
                }
            }
            .sheet(isPresented: $managing) { AccountManagementView() }
            .sheet(item: $drill) { item in
                switch item {
                case .lend: LoansView(initialLend: true)
                case .borrow: LoansView(initialLend: false)
                case .securities: SecuritiesView()
                case .cards: CardsView()
                }
            }
            .alert(T("總資產"), isPresented: $showingInfo) {
                Button(T("好"), role: .cancel) {}
            } message: {
                Text(T("總資產 = 可支配 + 借出 - 借入 + 未報銷 + 有價證券市值（計入者）。信用卡等負債另外顯示。"))
            }
        }
        .navigationViewStyle(.stack)
    }

    private var hero: some View {
        let summary = store.assetSummary
        return Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(T("總資產")).font(.caption).foregroundColor(theme.muted)
                    Button { showingInfo = true } label: { Image(systemName: "info.circle").font(.caption) }
                        .accessibilityLabel(T("查看總資產說明"))
                }
                Text(MoneyFormat.text(summary.totalMinor))
                    .font(.system(size: 30, weight: .bold)).foregroundColor(theme.text)
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                HStack(spacing: 10) {
                    split(T("可支配"), summary.disposableMinor, theme.ok)
                    split(T("負債"), summary.liabilityMinor, theme.danger)
                }
            }
        }
    }

    private func split(_ title: String, _ minor: MinorAmount, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundColor(theme.muted)
            Text(MoneyFormat.text(minor)).font(.headline).foregroundColor(color)
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(color.opacity(0.12)))
    }

    private var summaryList: some View {
        let loans = store.book.loanTotals(ledgerId: store.activeLedgerId)
        let debt = store.activeAccounts.filter { $0.accountKind == .credit }
            .reduce(MinorAmount(0)) { $0 + max(0, -store.baseBalance(of: $1)) }
        return Card {
            VStack(spacing: 14) {
                Text(T("資產簡表")).font(.headline).foregroundColor(theme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                summaryRow(T("借出"), loans.receivable, .lend)
                summaryRow(T("借入"), loans.payable, .borrow)
                summaryRow(T("有價證券"), store.book.includedSecuritiesMinor(ledgerId: store.activeLedgerId), .securities)
                summaryRow(T("信用卡欠款"), debt, .cards)
            }
        }
    }

    private func summaryRow(_ title: String, _ minor: MinorAmount, _ target: Drill) -> some View {
        Button { drill = target } label: {
            HStack {
                Text(title).foregroundColor(theme.text)
                Spacer()
                Text(MoneyFormat.text(minor)).foregroundColor(target == .cards && minor > 0 ? theme.danger : theme.text)
                    .monospacedDigit()
                Image(systemName: "chevron.right").font(.caption).foregroundColor(theme.muted)
            }
            .contentShape(Rectangle())
        }
    }

    @ViewBuilder
    private var accountList: some View {
        Text(T("資產帳戶")).font(.title3.weight(.bold)).foregroundColor(theme.text)
            .frame(maxWidth: .infinity, alignment: .leading)
        ForEach(groups) { group in
            let key = store.activeLedgerId + "/" + group.id
            let collapsed = Set(collapsedRaw.split(separator: "\n").map(String.init))
            Card {
                VStack(spacing: 12) {
                    Button {
                        collapsedRaw = collapsed.symmetricDifference([key]).joined(separator: "\n")
                    } label: {
                        HStack {
                            Text(group.id).font(.headline).foregroundColor(theme.text)
                            Spacer()
                            Text(MoneyFormat.text(group.totalMinor)).foregroundColor(theme.muted).monospacedDigit()
                            Image(systemName: collapsed.contains(key) ? "chevron.right" : "chevron.down")
                                .font(.caption).foregroundColor(theme.muted)
                        }
                    }
                    if !collapsed.contains(key) {
                        ForEach(group.accounts) { account in
                            NavigationLink(destination: AccountDetailView(accountId: account.id)) { AccountRow(account: account) }
                        }
                    }
                }
            }
        }
    }
}

struct AccountRow: View {
    let account: Account

    @EnvironmentObject private var store: BookStore
    @Environment(\.theme) private var theme

    private var note: String {
        [account.countsInAssets ? nil : T("不計入資產"), account.countsInGroup ? nil : T("不計入群組統計"),
         account.isArchived ? T("已封存") : nil].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(icon: accountIcon(account), size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(account.name).foregroundColor(theme.text)
                if !note.isEmpty { Text(note).font(.caption).foregroundColor(theme.muted) }
            }
            Spacer()
            Text(store.money(store.balance(of: account), accountId: account.id))
                .foregroundColor(theme.text).monospacedDigit()
        }
        .opacity(account.countsInAssets && !account.isArchived ? 1 : 0.55)
        .contentShape(Rectangle())
    }
}

/// 帳戶管理（SMB `AssetAccountManagementPage.vue`）：全部帳戶，含信用卡與已封存。
struct AccountManagementView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false
    @State private var renaming: String?
    @State private var deleting: Account?

    var body: some View {
        NavigationView {
            ThemedList {
                ForEach(accountGroups(store.activeAccounts)) { group in
                    Section(group.title) {
                        let members = store.activeAccounts.filter { a in group.options.contains { $0.id == a.id } }
                        ForEach(members) { link($0) }
                            .onMove { from, to in
                                var ids = members.map(\.id)
                                ids.move(fromOffsets: from, toOffset: to)
                                store.run { $0.reorderAccounts(ids) }
                            }
                    }
                }
                let names = groupNames
                if !names.isEmpty {
                    Section(T("群組順序與名稱（點一下改名，按「編輯」拖曳排序）")) {
                        ForEach(names, id: \.self) { name in Button(name) { renaming = name } }
                            .onMove { from, to in
                                var order = names
                                order.move(fromOffsets: from, toOffset: to)
                                let ledgerId = store.activeLedgerId
                                store.run { $0.setAccountGroupOrder(ledgerId: ledgerId, order) }
                            }
                    }
                }
                if !store.archivedAccounts.isEmpty {
                    Section(T("已封存")) { ForEach(store.archivedAccounts) { link($0) } }
                }
            }
            .navigationTitle(T("帳戶管理"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("關閉")) { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) { EditButton() }
                ToolbarItem(placement: .confirmationAction) {
                    Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel(T("新增帳戶"))
                }
            }
            .sheet(isPresented: $adding) { AccountForm(account: nil) }
            .modifier(DeleteAccountDialog(account: $deleting))
            .sheet(isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                GroupRenameForm(old: renaming ?? "")
            }
        }
        .navigationViewStyle(.stack)
    }

    /// Groups in the order the screens show them.
    private var groupNames: [String] {
        var seen = Set<String>()
        return store.activeAccounts.compactMap(\.group).filter { seen.insert($0).inserted }
    }

    private func link(_ account: Account) -> some View {
        NavigationLink(destination: AccountDetailView(accountId: account.id)) { AccountRow(account: account) }
            .swipeActions { Button(T("刪除"), role: .destructive) { deleting = account } }
    }
}

struct GroupRenameForm: View {
    let old: String
    @EnvironmentObject private var store: BookStore
    @State private var name = ""

    var body: some View {
        SheetForm(title: T("群組改名"), save: {
            let ledgerId = store.activeLedgerId
            return store.formResult(store.run { try $0.renameAccountGroup(ledgerId: ledgerId, from: old, to: name) })
        }) {
            TextField(T("群組名稱"), text: $name).onAppear { if name.isEmpty { name = old } }
        }
    }
}

/// Confirms deleting an account and says what happens to its records.
struct DeleteAccountDialog: ViewModifier {
    @Binding var account: Account?
    var done: () -> Void = {}

    @EnvironmentObject private var store: BookStore
    @State private var failure: String?

    func body(content: Content) -> some View {
        content
            .confirmationDialog(message, isPresented: Binding(get: { account != nil }, set: { if !$0 { account = nil } }),
                                titleVisibility: .visible) {
                if let account, store.book.accountHasHistory(account.id) {
                    Button(T("刪除帳戶，保留資料"), role: .destructive) { delete(removingData: false) }
                    if !store.book.removableEntries(accountId: account.id).isEmpty {
                        Button(T("刪除帳戶和資料"), role: .destructive) { delete(removingData: true) }
                    }
                } else {
                    Button(T("刪除帳戶"), role: .destructive) { delete(removingData: false) }
                }
            }
            .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button(T("好"), role: .cancel) {}
            }
    }

    private func delete(removingData: Bool) {
        guard let id = account?.id else { return }
        if let error = store.formResult(store.run { try $0.deleteAccount(id: id, removingData: removingData) }) {
            failure = error
        } else {
            done()
        }
    }

    private var message: String {
        guard let account else { return "" }
        if !store.book.accountHasHistory(account.id) { return T("刪除「\(account.name)」？") }
        let count = store.book.removableEntries(accountId: account.id).count
        return T("刪除「\(account.name)」？目前餘額 \(store.money(store.balance(of: account), accountId: account.id))。可刪除的紀錄 \(count) 筆；和其他帳戶的轉帳會保留。保留的資料之後可在「資料管理與備份 → 進階管理」刪除。刪除後無法復原。")
    }
}
