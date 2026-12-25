import SwiftUI
import StrawCore

/// 信用卡，依 SMB `CreditCardsPage.vue`：欠款、額度使用率、本期帳單、繳款。
struct CardsView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false
    @State private var repaying: Account?

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 12) {
                    let cards = store.activeAccounts.filter { $0.accountKind == .credit }
                    if cards.isEmpty {
                        Text("還沒有信用卡").foregroundColor(theme.muted)
                    }
                    ForEach(cards) { card($0) }
                }
                .padding(16)
                .frame(maxWidth: .infinity)
            }
            .background(theme.bg.ignoresSafeArea())
            .navigationTitle("信用卡")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("關閉") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("新增信用卡")
                }
            }
            .sheet(isPresented: $adding) { AccountForm(account: nil, initialKind: .credit) }
            .sheet(item: $repaying) { account in
                MoveMoneyForm(title: "繳款", fixedAccountId: account.id, fixedIsDestination: true,
                              suggestedMinor: store.cardStatus(account.id)?.remainingMinor ?? 0)
            }
        }
        .navigationViewStyle(.stack)
    }

    @ViewBuilder
    private func card(_ account: Account) -> some View {
        if let status = store.cardStatus(account.id) {
            Card {
                VStack(spacing: 8) {
                    NavigationLink(destination: AccountDetailView(accountId: account.id)) {
                        HStack {
                            Text(account.name).font(.headline).foregroundColor(theme.text)
                            Spacer()
                            Text(MoneyFormat.text(status.debtMinor)).font(.headline).foregroundColor(theme.danger)
                            Image(systemName: "chevron.right").font(.caption).foregroundColor(theme.muted)
                        }
                    }
                    if let ratio = status.utilization, let available = status.availableMinor {
                        BudgetBar(ratio: ratio)
                        line("額度使用率", "\(Int((ratio * 100).rounded()))%")
                        line("可用額度", MoneyFormat.text(available))
                    }
                    if let close = status.statementCloseDay {
                        line("帳單（\(close.description) 結帳）", MoneyFormat.text(status.statementBalanceMinor))
                        line("尚未繳清", MoneyFormat.text(status.remainingMinor))
                        if let due = status.dueDay {
                            line(status.isOverdue ? "已逾期，繳款日" : "繳款日", due.description)
                        }
                    } else {
                        Text("在帳戶詳情設定結帳日後顯示帳單").font(.caption).foregroundColor(theme.muted)
                    }
                    if status.statementCloseDay != nil {
                        NavigationLink("帳單紀錄", destination: CardStatementsView(accountId: account.id))
                            .foregroundColor(theme.primary)
                    }
                    Button("繳款") { repaying = account }.foregroundColor(theme.primary)
                }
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
}

/// Every billing period with what is still unpaid; repayments settle the oldest first.
struct CardStatementsView: View {
    let accountId: String
    @EnvironmentObject private var store: BookStore

    var body: some View {
        List(store.book.cardStatements(accountId: accountId, today: store.today)) { statement in
            Section {
                line("本期消費", MoneyFormat.text(statement.chargedMinor))
                line("尚未繳清", MoneyFormat.text(statement.remainingMinor))
                if let due = statement.dueDay {
                    line(statement.isOverdue(today: store.today) ? "已逾期，繳款日" : "繳款日", due.description)
                }
                let ids = Set(statement.transactionIds)
                DisclosureGroup("明細 \(ids.count) 筆") {
                    ForEach(store.book.history(accountId: accountId).filter { ids.contains($0.transaction.id) },
                            id: \.transaction.id) { row in
                        line("\(row.transaction.dayKey) \(store.title(of: row.transaction))", MoneyFormat.text(row.changeMinor))
                    }
                }
            } header: {
                Text("\(statement.start.description) 至 \(statement.closeDay.description)\(statement.isOpen ? "（未出帳）" : "")")
            }
        }
        .navigationTitle("帳單紀錄")
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundColor(.secondary)
        }
    }
}
