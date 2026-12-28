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
                        Text(T("還沒有信用卡")).foregroundColor(theme.muted)
                    }
                    ForEach(cards) { card($0) }
                }
                .padding(16)
                .frame(maxWidth: .infinity)
            }
            .background(theme.bg.ignoresSafeArea())
            .navigationTitle(T("信用卡"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("關閉")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel(T("新增信用卡"))
                }
            }
            .sheet(isPresented: $adding) { AccountForm(account: nil, initialKind: .credit) }
            .sheet(item: $repaying) { account in
                MoveMoneyForm(title: T("繳款"), fixedAccountId: account.id, fixedIsDestination: true,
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
                            Text(store.money(status.debtMinor, accountId: account.id)).font(.headline).foregroundColor(theme.danger)
                            Image(systemName: "chevron.right").font(.caption).foregroundColor(theme.muted)
                        }
                    }
                    if let ratio = status.utilization, let available = status.availableMinor {
                        BudgetBar(ratio: ratio)
                        line(T("額度使用率"), "\(Int((ratio * 100).rounded()))%")
                        line(T("可用額度"), store.money(available, accountId: account.id))
                    }
                    if let close = status.statementCloseDay {
                        line(T("帳單（\(close.description) 結帳）"), store.money(status.statementBalanceMinor, accountId: account.id))
                        line(T("尚未繳清"), store.money(status.remainingMinor, accountId: account.id))
                        if let due = status.dueDay {
                            line(status.isOverdue ? T("已逾期，繳款日") : T("繳款日"), due.description,
                                 tone: status.isOverdue ? \.danger : \.text)
                        }
                    } else {
                        Text(T("在帳戶詳情設定結帳日後顯示帳單")).font(.caption).foregroundColor(theme.muted)
                    }
                    if status.statementCloseDay != nil {
                        NavigationLink(T("帳單紀錄"), destination: CardStatementsView(accountId: account.id))
                            .foregroundColor(theme.primary)
                    }
                    Button(T("繳款")) { repaying = account }.foregroundColor(theme.primary)
                }
            }
        }
    }

    private func line(_ title: String, _ value: String, tone: KeyPath<Theme, Color> = \.text) -> some View {
        InfoRow(title, value, tone: tone).font(.subheadline)
    }
}

/// Every billing period with what is still unpaid; repayments settle the oldest first.
struct CardStatementsView: View {
    let accountId: String
    @EnvironmentObject private var store: BookStore
    @State private var paying: CardStatement?

    var body: some View {
        ThemedList {
            ForEach(store.book.cardStatements(accountId: accountId, today: store.today)) { statement in
            Section {
                line(T("本期消費"), store.money(statement.chargedMinor, accountId: accountId))
                line(T("尚未繳清"), store.money(statement.remainingMinor, accountId: accountId))
                if let due = statement.dueDay {
                    line(statement.isOverdue(today: store.today) ? T("已逾期，繳款日") : T("繳款日"), due.description,
                         tone: statement.isOverdue(today: store.today) ? \.danger : \.text)
                }
                if statement.remainingMinor > 0 && !statement.isOpen {
                    Button(T("繳這期帳單")) { paying = statement }
                }
                let ids = Set(statement.transactionIds)
                DisclosureGroup(T("明細 \(ids.count) 筆")) {
                    ForEach(store.book.history(accountId: accountId).filter { ids.contains($0.transaction.id) },
                            id: \.transaction.id) { row in
                        TransactionRow(tx: row.transaction, history: row, historyAccountId: accountId)
                    }
                }
            } header: {
                Text(T("\(statement.start.description) 至 \(statement.closeDay.description)\(statement.isOpen ? T("（未出帳）") : "")"))
            }
            }
        }
        .navigationTitle(T("帳單紀錄"))
        .sheet(item: $paying) { StatementPayForm(accountId: accountId, statement: $0) }
    }

    private func line(_ title: String, _ value: String, tone: KeyPath<Theme, Color> = \.text) -> some View {
        InfoRow(title, value, tone: tone)
    }
}

struct StatementPayForm: View {
    let accountId: String
    let statement: CardStatement

    @EnvironmentObject private var store: BookStore
    @State private var source = ""
    @State private var amount = ""
    /// What the form itself put in; a typed amount is left alone.
    @State private var filled = ""
    @State private var date = Date()

    var body: some View {
        SheetForm(title: T("繳款"), save: {
            guard let value = positiveMinor(amount) else { return T("金額格式錯誤") }
            return store.formResult(store.run {
                try $0.repayCard(accountId: accountId, from: source, amountMinor: value,
                                 dayKey: DayKeys.key(for: date), statementClose: statement.closeDay.description)
            })
        }) {
            GroupedPicker(title: T("轉出帳戶"), selection: $source,
                          groups: accountGroups(store.activeAccounts.filter { $0.id != accountId }))
            TextField(T("金額"), text: $amount).keyboardType(.decimalPad)
            DatePicker(T("日期"), selection: $date, displayedComponents: .date)
        }
        .onAppear { if amount.isEmpty { (amount, filled) = (editableAmount(statement.remainingMinor), editableAmount(statement.remainingMinor)) } }
        // The amount is in the currency of the account paying.
        .onChange(of: source) { id in
            let book = store.book
            func rate(_ accountId: String) -> Double? {
                guard let code = book.accounts.first(where: { $0.id == accountId })?.currencyCode else { return nil }
                return code == LedgerBook.baseCurrency ? 1 : book.rate(of: code)
            }
            guard let card = rate(accountId), let paying = rate(id), paying > 0 else { return }
            guard amount == filled else { return }
            filled = editableAmount(MinorAmount((Double(statement.remainingMinor) * card / paying).rounded()))
            amount = filled
        }
    }
}
