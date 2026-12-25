import SwiftUI
import StrawCore

/// 資產，依 SMB `views/assets.vue`：總資產／可支配／負債、資產摘要、分組帳戶。
struct AccountsView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.theme) private var theme
    @State private var collapsed: Set<String> = []
    @State private var adding = false
    @State private var showingInfo = false

    private struct Group: Identifiable {
        let id: String
        let accounts: [Account]
        let totalMinor: MinorAmount
    }

    private var groups: [Group] {
        var order: [String] = []
        var members: [String: [Account]] = [:]
        for account in store.activeAccounts {
            let name = account.accountKind == .credit ? "信用卡" : (account.group ?? "未分組")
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

    @State private var showingLoans = false
    @State private var showingSecurities = false

    var body: some View {
        NavigationView {
            ZStack {
                theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 12) {
                        hero
                        drillList
                        accountList
                    }
                    .padding(16)
                }
            }
            .navigationTitle("資產")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button { adding = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("新增帳戶")
            }
            .sheet(isPresented: $adding) { AccountForm(account: nil) }
            .alert("總資產說明", isPresented: $showingInfo) {
                Button("好", role: .cancel) {}
            } message: {
                Text("總資產＝列入資產的現金帳戶正餘額＋借出未收回－借入未還＋待報銷＋證券市值。信用卡等負債另外顯示、不扣除。")
            }
        }
        .navigationViewStyle(.stack)
    }

    private var hero: some View {
        let summary = store.assetSummary
        return Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("總資產").font(.caption).foregroundColor(theme.muted)
                    Button { showingInfo = true } label: { Image(systemName: "info.circle").font(.caption) }
                        .accessibilityLabel("查看總資產說明")
                }
                Text(MoneyFormat.text(summary.totalMinor))
                    .font(.system(size: 30, weight: .bold)).foregroundColor(theme.text)
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                HStack(spacing: 10) {
                    split("可支配", summary.disposableMinor, theme.ok)
                    split("負債", summary.liabilityMinor, theme.danger)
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

    private var drillList: some View {
        Card {
            VStack(spacing: 12) {
                drill("借出／借入") { showingLoans = true }
                    .sheet(isPresented: $showingLoans) { LoansView() }
                drill("證券") { showingSecurities = true }
                    .sheet(isPresented: $showingSecurities) { SecuritiesView() }
            }
        }
    }

    private func drill(_ title: String, open: @escaping () -> Void) -> some View {
        Button(action: open) {
            HStack {
                Text(title).foregroundColor(theme.text)
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundColor(theme.muted)
            }
        }
    }

    @ViewBuilder
    private var accountList: some View {
        Text("資產帳戶").font(.title3.weight(.bold)).foregroundColor(theme.text)
            .frame(maxWidth: .infinity, alignment: .leading)
        ForEach(groups) { group in
            Card {
                VStack(spacing: 12) {
                    Button {
                        if collapsed.contains(group.id) { collapsed.remove(group.id) } else { collapsed.insert(group.id) }
                    } label: {
                        HStack {
                            Text(group.id).font(.headline).foregroundColor(theme.text)
                            Spacer()
                            Text(MoneyFormat.text(group.totalMinor)).foregroundColor(theme.muted).monospacedDigit()
                            Image(systemName: collapsed.contains(group.id) ? "chevron.right" : "chevron.down")
                                .font(.caption).foregroundColor(theme.muted)
                        }
                    }
                    if !collapsed.contains(group.id) {
                        ForEach(group.accounts) { account in
                            NavigationLink(destination: AccountDetailView(accountId: account.id)) { row(account) }
                        }
                    }
                }
            }
        }
        let archived = store.archivedAccounts
        if !archived.isEmpty {
            Card {
                VStack(spacing: 12) {
                    Text("已封存").font(.headline).foregroundColor(theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(archived) { account in
                        NavigationLink(destination: AccountDetailView(accountId: account.id)) { row(account) }
                    }
                }
            }
        }
    }

    private func row(_ account: Account) -> some View {
        HStack(spacing: 12) {
            Image(systemName: account.accountKind == .credit ? "creditcard.fill" : "banknote.fill")
                .foregroundColor(theme.primary).frame(width: 28)
            Text(account.name).foregroundColor(theme.text)
            Spacer()
            Text(store.money(store.balance(of: account), accountId: account.id)).foregroundColor(theme.text).monospacedDigit()
        }
        .opacity(account.countsInAssets && !account.isArchived ? 1 : 0.55)
        .contentShape(Rectangle())
    }
}
