/// Every screen of the app with what it needs to open, for the widget test and the simulator pictures.
library;

import 'package:material_ui/material_ui.dart';
import 'package:strawmoneybook2/app/backup.dart';
import 'package:strawmoneybook2/app/store.dart';
import 'package:strawmoneybook2/app/sync/bank.dart';
import 'package:strawmoneybook2/core/bank_parse.dart';
import 'package:strawmoneybook2/core/ledger_book.dart';
import 'package:strawmoneybook2/core/models.dart';
import 'package:strawmoneybook2/ui/screens/accounts.dart';
import 'package:strawmoneybook2/ui/screens/analysis.dart';
import 'package:strawmoneybook2/ui/screens/audit.dart';
import 'package:strawmoneybook2/ui/screens/backup.dart';
import 'package:strawmoneybook2/ui/screens/budget.dart';
import 'package:strawmoneybook2/ui/screens/calendar.dart';
import 'package:strawmoneybook2/ui/screens/cards.dart';
import 'package:strawmoneybook2/ui/screens/categories.dart';
import 'package:strawmoneybook2/ui/screens/claims.dart';
import 'package:strawmoneybook2/ui/screens/cloud.dart';
import 'package:strawmoneybook2/ui/screens/data.dart';
import 'package:strawmoneybook2/ui/screens/entry.dart';
import 'package:strawmoneybook2/ui/screens/features.dart';
import 'package:strawmoneybook2/ui/screens/jars.dart';
import 'package:strawmoneybook2/ui/screens/ledgers.dart';
import 'package:strawmoneybook2/ui/screens/loans.dart';
import 'package:strawmoneybook2/ui/screens/membership.dart';
import 'package:strawmoneybook2/ui/screens/onboarding.dart';
import 'package:strawmoneybook2/ui/screens/rules.dart';
import 'package:strawmoneybook2/ui/screens/search.dart';
import 'package:strawmoneybook2/ui/screens/securities.dart';
import 'package:strawmoneybook2/ui/screens/settings.dart';
import 'package:strawmoneybook2/ui/screens/subscriptions.dart';
import 'package:strawmoneybook2/ui/screens/sync_forms.dart';
import 'package:strawmoneybook2/ui/screens/sync_hub.dart';
import 'package:strawmoneybook2/ui/screens/pending.dart';
import 'package:strawmoneybook2/ui/screens/text_entry.dart';
import 'package:strawmoneybook2/ui/screens/theme_screen.dart';

Map<String, Widget> everyScreen(BookStore store) => {..._listScreens(store), ..._detailScreens(store)};

/// What is opened from a list: details and forms.
Map<String, Widget> _detailScreens(BookStore store) {
  final book = store.book;
  final account = store.activeAccounts.first;
  final card = store.activeAccounts.where((a) => a.kind == AccountKind.credit).firstOrNull;
  final period = store.budgetPeriod(store.today);
  final category = store.categories(CategoryKind.expense).first;
  final expense = book.transactions.where((t) => t.kind == TransactionKind.expense).first;
  final loan = store.loans.firstOrNull;
  final holding = store.holdings.firstOrNull;
  final sheet = store.claims.firstOrNull;
  final jar = store.jars.firstOrNull;
  final ledgerId = store.activeLedgerId;
  final item = book.budgetItemsOf(ledgerId, period.key).firstOrNull;
  final pool = book.budgetPoolsOf(ledgerId, period.key).firstOrNull;
  return {
    'account-new': const AccountForm(),
    'account-edit': AccountForm(account: account),
    'group-rename': const GroupRenameForm('外幣'),
    'entry-edit': EntryScreen(editing: expense),
    'refund': RefundScreen(expense),
    'category-new': const CategoryForm(kind: CategoryKind.expense),
    'category-edit': CategoryForm(category: category, kind: CategoryKind.expense),
    'category-icons': const IconPickerScreen('fa-tag'),
    'category-order': const CategoryOrderScreen(CategoryKind.expense),
    'category-detail': CategoryDetailScreen(expense.categoryId, period.range),
    'budget-form': BudgetForm(periodKey: period.key),
    if (item != null) 'budget-edit': BudgetForm(periodKey: period.key, item: item),
    'pool-form': PoolForm(periodKey: period.key),
    if (pool != null) 'pool': PoolScreen(poolId: pool.id, range: period.range),
    'auto-save': AutoSaveScreen(period.key),
    'auto-save-form': AutoSaveForm(
      draft: BudgetSaveRule(
        ledgerId: ledgerId,
        periodKey: period.key,
        scope: SaveScope.total,
        refId: '',
        sourceAccountId: '',
        targetAccountId: '',
      ),
    ),
    'surplus': const SurplusForm(100000),
    if (card != null) ...{
      'statements': StatementsScreen(card.id),
      'card-pay': CardPayForm(accountId: card.id, suggestedMinor: 118800),
    },
    'subscription-new': const SubscriptionForm(),
    if (store.subscriptions.isNotEmpty) 'subscription-edit': SubscriptionForm(subscription: store.subscriptions.first),
    'jar-new': const JarForm(),
    if (jar != null) ...{'jar-edit': JarForm(jar: jar), 'jar-deposit': MoveMoneyForm(jar.id, deposit: true)},
    'ledger-new': const LedgerForm(),
    'loan-new': const LoanForm(isLend: true),
    if (loan != null) ...{
      'counterparty': CounterpartyScreen(name: loan.counterparty, isLend: loan.isLend),
      'loan': LoanScreen(loan.id),
      'loan-repay': RepayForm(loan: loan),
      'loan-edit': LoanEditForm(loan),
    },
    'holding-new': const HoldingForm(),
    if (holding != null) ...{
      'holding': HoldingScreen(holding.id),
      'holding-edit': HoldingForm(holding: holding),
      'trade-buy': TradeForm(holding: holding, isBuy: true),
      'trade-sell': TradeForm(holding: holding, isBuy: false),
    },
    'rule-new': const RuleForm(),
    'batch-edit': BatchEditForm({expense.id}, (_) {}),
    'settle': SettleForm([expense.id]),
    'target': TargetForm(expense),
    if (sheet != null && (sheet.payments?.isNotEmpty ?? false))
      'claim-payment': ClaimPaymentForm(claimId: sheet.id, payment: sheet.payments!.first),
    'invoice-import': InvoiceImportForm([
      EInvoice(number: 'AB12345678', amount: 120, dayKey: '${store.today}', merchant: '便利商店'),
    ]),
    'invoice': const InvoiceScreen(),
    for (final c in TransitCard.values) 'transit-${c.name}': TransitScreen(c),
    'custom-bank': CustomBankScreen(CustomBank(id: 'x', name: '範例銀行', url: 'https://example.com')),
    'report-text': const ReportTextScreen('範例文字'),
  };
}

Map<String, Widget> _listScreens(BookStore store) => {
  'entry': const EntryScreen(),
  'accounts-manage': const AccountManagementScreen(),
  if (store.activeAccounts.isNotEmpty) 'account': AccountScreen(store.activeAccounts.first.id),
  'cards': const CardsScreen(),
  'budget': const BudgetScreen(),
  'categories': const CategoriesScreen(),
  'ledgers': const LedgersScreen(),
  'subscriptions': const SubscriptionsScreen(),
  'jars': const JarsScreen(),
  'loans': const LoansScreen(),
  'claims': const ClaimsScreen(),
  'securities': const SecuritiesScreen(),
  'text-entry': const TextEntryScreen(),
  'calendar': const CalendarScreen(),
  'search': const SearchScreen(),
  'analysis': const AnalysisScreen(),
  'features': const FeaturesScreen(),
  'settings': const SettingsScreen(),
  'rates': const RatesScreen(),
  'addons': const AddonsScreen(),
  'rules': const RulesScreen(),
  'theme': const ThemeScreen(),
  'membership': const MembershipScreen(),
  'data': const DataScreen(),
  'audit': const AuditScreen(),
  'sync': const SyncHubScreen(),
  'pending': const PendingScreen(),
  'import-log': const ImportLogScreen(),
  'automation': const AutomationScreen(),
  'bank-locked': const BankScreen(),
  'reimbursement': const ReimbursementScreen(),
  'claim-new': const ClaimForm(),
  for (final sheet in store.book.claims.take(1)) ...{
    'claim': ClaimScreen(sheet.id),
    'claim-edit': ClaimForm(sheet: sheet),
    'claim-pay': PayClaimForm(sheet),
  },
  'claim-line': ClaimLineForm(save: (_) {}, remove: (_) {}),
  'advance': const AdvanceForm(),
  'login': LoginForm(site: 'hncb', fields: huaNanFields),
  'consent': Scaffold(body: ConsentView(done: () {})),
  'import-rule': const ImportRuleForm(),
  'add-bank': const AddBankForm(),
  'card-ranges': const CardRangeScreen(sheet: true),
  'audit-review': const AuditReviewScreen('nothing'),
  'bank-import': BankImportForm(
    ImportPreview([
      BankRow(id: 'a', dayKey: '2031-01-02', amountMinor: -1100, summary: '刷卡 甲'),
      BankRow(id: 'b', dayKey: '2031-01-03', amountMinor: 2200, summary: '存入'),
    ], accountId: store.activeAccounts.first.id),
  ),
  'cover': Scaffold(
    body: PortalCover(
      status: '同步完成',
      finished: true,
      hasLogin: true,
      setUpLogin: () {},
      reload: () {},
      start: DateTime(2031),
      earliest: DateTime(2030),
      setStart: (_) {},
      needsStart: false,
      confirmStart: () {},
    ),
  ),
  'log': const LogScreen(),
  'deleted': const DeletedDataScreen(),
  'cloud': const CloudSyncScreen(),
  for (final kind in BackupKind.values) 'backup-${kind.name}': BackupScreen(kind),
  'restore': const RestoreScreen(),
  'welcome': const WelcomeScreen(),
  'intro': const IntroScreen(),
};

/// Settings pages and the advanced tools are pushed; the rest come up as sheets.
const pushedScreens = {
  'categories',
  'ledgers',
  'rates',
  'addons',
  'rules',
  'theme',
  'membership',
  'data',
  'audit',
  'sync',
  'analysis',
  'features',
  'settings',
};
