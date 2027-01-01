/// Every screen of the app with what it needs to open, for the widget test and the simulator pictures.
library;

import 'package:material_ui/material_ui.dart';
import 'package:strawmoneybook2/app/backup.dart';
import 'package:strawmoneybook2/app/store.dart';
import 'package:strawmoneybook2/app/sync/bank.dart';
import 'package:strawmoneybook2/core/ledger_book.dart';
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

Map<String, Widget> everyScreen(BookStore store) => {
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
