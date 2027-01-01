/// Renders every main screen with sample data; layout overflows and build errors fail the test.
/// With SMB_SHOTS=<folder> each screen is also saved as a picture.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:strawmoneybook2/app/backup.dart';
import 'package:strawmoneybook2/app/services.dart';
import 'package:strawmoneybook2/app/store.dart';
import 'package:strawmoneybook2/app/sync/bank.dart';
import 'package:strawmoneybook2/core/ledger_book.dart';
import 'package:strawmoneybook2/ui/app.dart';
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
import 'package:strawmoneybook2/ui/widgets/ios.dart';

import 'native_views.dart';

final _shots = Platform.environment['SMB_SHOTS'];

Future<void> _fonts() async {
  const cjk = '/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc';
  if (_shots == null || !File(cjk).existsSync()) return;
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final path in paths) {
      loader.addFont(Future.value(ByteData.sublistView(File(path).readAsBytesSync())));
    }
    await loader.load();
  }

  for (final family in [
    'FlutterTest',
    'Roboto',
    'CupertinoSystemText',
    'CupertinoSystemDisplay',
    '.AppleSystemUIFont',
  ]) {
    await load(family, [cjk]);
  }
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null) {
    await load('MaterialIcons', ['$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
  }
  final manifest = File('pubspec.yaml').readAsStringSync();
  for (final m in RegExp(r'family: (\S+)\s+fonts:\s+- asset: (\S+)').allMatches(manifest)) {
    await load(m[1]!, [m[2]!]);
  }
}

void main() {
  testWidgets(
    'every screen builds with data',
    variant: const TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS}),
    (tester) async {
      await tester.runAsync(_fonts);
      final native = defaultTargetPlatform == TargetPlatform.iOS ? NativeViewsMock(tester) : null;
      final directory = Directory.systemTemp.createTempSync('smb');
      addTearDown(() => directory.deleteSync(recursive: true));
      SharedPreferences.setMockInitialValues({'auto.learn.asked': true, 'language': 'zh'});
      final services = Services(Settings(await SharedPreferences.getInstance()), '${directory.path}/StrawMoneyBook2');
      // A full book written by the SwiftUI app.
      Directory('${directory.path}/StrawMoneyBook2').createSync();
      File('test/fixtures/swift/swift-book.json').copySync('${directory.path}/StrawMoneyBook2/ledger.json');
      final store = BookStore('${directory.path}/StrawMoneyBook2', isMember: () => services.membership.isMember);
      expect(store.loadFailure, isNull);
      expect(store.needsSetup, isFalse);

      // An iPhone 17, as in the reference pictures of the SwiftUI app.
      tester.view.physicalSize = const Size(1206, 2622);
      tester.view.devicePixelRatio = 3;
      tester.view.padding = const FakeViewPadding(top: 186, bottom: 102);
      tester.view.viewPadding = const FakeViewPadding(top: 186, bottom: 102);
      addTearDown(tester.view.reset);
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: SmbApp(services: services, store: store),
        ),
      );
      await tester.pump(const Duration(seconds: 1));

      final problems = <String>[];
      Future<void> check(String name) async {
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump(const Duration(milliseconds: 600));
        for (var e = tester.takeException(); e != null; e = tester.takeException()) {
          problems.add('$name: ${'$e'.split('\n').take(3).join(' ')}');
        }
        final folder = _shots;
        if (folder == null) return;
        await tester.runAsync(() async {
          final render = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await render.toImage(pixelRatio: 1);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          File('$folder/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
        });
      }

      await check('00-home');
      var index = 1;
      await native?.drawn();
      for (final (i, tab) in ['分析', '資產', '功能', '設定'].indexed) {
        // On iOS the system draws the tab bar.
        if (native == null) {
          await tester.tap(find.text(tab).last);
        } else {
          await native.set('tabbar', i + 1);
        }
        await check('0${index++}-tab');
      }

      final screens = <String, Widget>{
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
      final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
      for (final entry in screens.entries) {
        // Settings pages and the advanced tools are pushed; the rest come up as sheets.
        const pushed = {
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
        navigator.push<void>(
          pushed.contains(entry.key)
              ? MaterialPageRoute<void>(builder: (_) => entry.value)
              : SheetRoute<void>((_) => entry.value),
        );
        await check(entry.key);
        navigator.pop();
        await tester.pump(const Duration(seconds: 1));
      }

      // Let the pending follow-up work run out before the test ends.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 10));
      expect(problems, isEmpty, reason: problems.join('\n'));
    },
  );
}
