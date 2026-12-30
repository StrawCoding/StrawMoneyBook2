/// 功能: every tool, plus settings, so that nothing hides behind an icon.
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
import 'settings.dart';
import 'subscriptions.dart';
import 'sync_hub.dart';
import 'text_entry.dart';

class FeaturesScreen extends StatelessWidget {
  const FeaturesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final services = context.services;
    Widget row(String title, String icon, Widget Function() page, {String detail = ''}) =>
        EntryRow(icon: icon, title: title, detail: detail, chevron: true, onTap: () => context.push(page()));
    return Scaffold(
      appBar: AppBar(
        title: Text(T('功能')),
        actions: [
          TextButton.icon(
            onPressed: () => context.push(const SettingsScreen()),
            icon: Fa('fa-gear', size: 16, color: context.smb.primary),
            label: Text(T('設定')),
          ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: SmbList(
          children: [
            SmbSection(
              title: T('一般功能'),
              children: [
                row(T('預算'), 'fa-chart-pie', BudgetScreen.new),
                row(T('交易日曆'), 'fa-calendar-days', CalendarScreen.new),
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
                row(T('同步與匯入'), 'fa-building-columns', SyncHubScreen.new, detail: T('銀行、電子發票、交通卡')),
                if (services.native.available) row(T('帳本同步與共享'), 'fa-users', CloudSyncScreen.new, detail: 'iCloud'),
                row(T('AI 查帳'), 'fa-shield-halved', AuditScreen.new),
                row(T('備份與匯入'), 'fa-cloud-arrow-up', DataScreen.new),
              ],
            ),
            SmbSection(children: [row(T('設定'), 'fa-gear', SettingsScreen.new)]),
          ],
        ),
      ),
    );
  }
}
