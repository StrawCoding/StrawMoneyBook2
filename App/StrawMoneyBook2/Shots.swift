import SwiftUI
import StrawCore

/// Screenshot harness (throwaway branch): `-shot <name>` opens one screen with the seeded book.
struct ShotHost: View {
    let name: String
    @EnvironmentObject private var store: BookStore
    @State private var up = false

    static let tabs = ["home": 0, "analysis": 1, "accounts": 2, "features": 3, "settings": 4]
    static let pushed = ["synchub", "cloudsync", "audit", "data", "ledgers", "categories", "addons", "rules",
                         "rates", "theme", "membership", "log", "pending-invoice", "pending-bank"]

    var body: some View {
        if let tab = ShotHost.tabs[name] {
            RootTabs(tab: tab)
        } else if ShotHost.pushed.contains(name) {
            NavigationView { screen }.navigationViewStyle(.stack)
        } else {
            RootTabs(tab: 0)
                .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { up = true } }
                .sheet(isPresented: $up) { screen }
        }
    }

    @ViewBuilder private var screen: some View {
        let ledger = store.activeLedgerId
        let period = store.budgetPeriod(containing: store.today)
        switch name {
        case "entry": EntryView()
        case "budget": BudgetView()
        case "calendar": CalendarView()
        case "search": SearchView()
        case "cards": CardsView()
        case "loans": LoansView()
        case "reimbursement": ReimbursementView()
        case "claims": ClaimsView()
        case "claim": NavigationView { ClaimDetailView(claimId: "claim1") }
        case "claim-form": ClaimForm(sheet: nil, preselected: [])
        case "jars": JarsView()
        case "jar-form": JarForm(jar: nil)
        case "securities": SecuritiesView()
        case "holding": NavigationView { HoldingDetailView(holdingId: "h1") }
        case "holding-form": HoldingForm(holding: nil)
        case "subscriptions": SubscriptionsView()
        case "subscription-form": SubscriptionForm(subscription: nil)
        case "textentry": TextEntryView()
        case "accounts-manage": NavigationView { AccountManagementView() }
        case "account": NavigationView { AccountDetailView(accountId: "bank") }
        case "account-form": AccountForm(account: nil)
        case "loan": NavigationView { LoanDetailView(loanId: "loanA") }
        case "loan-form": LoanForm(isLend: true, name: "")
        case "category-form": CategoryForm(category: nil, kind: .expense)
        case "pool-form": PoolForm(periodKey: period.key, pool: nil)
        case "synchub": SyncHubView()
        case "cloudsync": CloudSyncView()
        case "audit": AIAuditView()
        case "data": DataView()
        case "ledgers": LedgersView()
        case "categories": CategoriesView()
        case "addons": AddonsView()
        case "rules": RulesView()
        case "rates": RatesView()
        case "theme": ThemeView()
        case "membership": MembershipView()
        case "log": LogView()
        case "pending", "pending-invoice", "pending-bank": PendingView()
        case "automation": AutomationView()
        case "bank": BankView()
        case "einvoice": EInvoiceView()
        default: Text(verbatim: "unknown \(name) \(ledger)")
        }
    }
}
