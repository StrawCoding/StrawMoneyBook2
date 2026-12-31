/// 功能: every tool, as SMB's `FeatureListPage.vue`.
library;

import 'package:material_ui/material_ui.dart';

import '../scope.dart';
import '../widgets/kit.dart';
import 'audit.dart';
import 'budget.dart';
import 'calendar.dart';
import 'cards.dart';
import 'claims.dart';
import 'cloud.dart';
import 'data.dart';
import 'jars.dart';
import 'loans.dart';
import 'search.dart';
import 'securities.dart';
import 'subscriptions.dart';
import 'sync_hub.dart';
import 'text_entry.dart';

class FeaturesScreen extends StatelessWidget {
  const FeaturesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final services = context.services;
    // General tools come up as sheets; the advanced ones are pushed.
    Widget row(String title, String icon, Widget Function() page) =>
        MenuRow(title, icon, chevron: false, onTap: () => context.push(page(), dialog: true));
    Widget link(String title, String icon, Widget Function() page) =>
        MenuRow(title, icon, onTap: () => context.push(page()));
    return Scaffold(
      appBar: SmbNavBar(title: T('功能')),
      body: SafeArea(
        top: false,
        bottom: false,
        child: SmbList(
          children: [
            SmbSection(
              title: T('一般功能'),
              children: [
                row(T('預算'), 'fa-chart-pie', BudgetScreen.new),
                row(T('交易日曆'), 'fa-calendar', CalendarScreen.new),
                row(T('搜尋交易'), 'fa-magnifying-glass', SearchScreen.new),
                row(T('借貸'), 'fa-hand-holding-dollar', LoansScreen.new),
                row(T('報銷'), 'fa-receipt', ReimbursementScreen.new),
                row(T('請款單'), 'fa-file-invoice-dollar', ClaimsScreen.new),
                row(T('存錢筒'), 'fa-piggy-bank', JarsScreen.new),
                row(T('證券'), 'fa-chart-line', SecuritiesScreen.new),
                row(T('信用卡'), 'fa-credit-card', CardsScreen.new),
                row(T('訂閱追蹤'), 'fa-clock-rotate-left', SubscriptionsScreen.new),
                row(T('AI 記帳'), 'fa-wand-magic-sparkles', TextEntryScreen.new),
              ],
            ),
            SmbSection(
              title: T('進階功能'),
              children: [
                link(T('同步與匯入'), 'fa-building-columns', SyncHubScreen.new),
                if (services.native.available) link(T('帳本同步與共享'), 'fa-users', CloudSyncScreen.new),
                link(T('AI 查帳'), 'fa-wand-magic-sparkles', AuditScreen.new),
                link(T('備份與匯入'), 'fa-cloud-arrow-up', DataScreen.new),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
