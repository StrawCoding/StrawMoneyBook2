/// The batch actions of the pending list and where the statement periods are set.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:strawmoneybook2/app/identity.dart';
import 'package:strawmoneybook2/app/services.dart';
import 'package:strawmoneybook2/app/store.dart';
import 'package:strawmoneybook2/core/ledger_book.dart';
import 'package:strawmoneybook2/ui/app.dart';
import 'package:strawmoneybook2/ui/screens/pending.dart';
import 'package:strawmoneybook2/ui/screens/sync_forms.dart';
import 'package:strawmoneybook2/ui/screens/sync_hub.dart';
import 'package:strawmoneybook2/ui/widgets/kit.dart';

void main() {
  late Services services;
  late BookStore store;

  Future<void> open(WidgetTester tester, Widget screen, {bool member = true}) async {
    final directory = Directory.systemTemp.createTempSync('smb');
    addTearDown(() => directory.deleteSync(recursive: true));
    SharedPreferences.setMockInitialValues({'auto.learn.asked': true, 'language': 'zh', 'membership.member': member});
    services = Services(Settings(await SharedPreferences.getInstance()), '${directory.path}/StrawMoneyBook2');
    Directory('${directory.path}/StrawMoneyBook2').createSync();
    File('test/fixtures/swift/swift-book.json').copySync('${directory.path}/StrawMoneyBook2/ledger.json');
    store = BookStore('${directory.path}/StrawMoneyBook2', isMember: () => services.membership.isMember);
    tester.view.physicalSize = const Size(1170, 6000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SmbApp(services: services, store: store));
    await tester.pump(const Duration(seconds: 1));
    tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 10));
  }

  testWidgets('select all, one change for all, and discarding the picked lines', (tester) async {
    await open(tester, const PendingScreen());
    final account = store.activeAccounts.first.id;
    services.sync.pending.change(
      (d) => d.addRows(
        [
          BankRow(id: 'bank-hncb-a', dayKey: '2031-01-02', amountMinor: -1100, summary: '刷卡 甲'),
          BankRow(id: 'bank-hncb-b', dayKey: '2031-01-03', amountMinor: -2200, summary: '刷卡 乙'),
        ],
        account,
        store.book,
      ),
    );
    await settle(tester);

    expect(find.text('寫入 2 筆'), findsOneWidget);
    expect(find.text('批量修改支出（2 筆）'), findsOneWidget);
    await tester.tap(find.text('取消全選'));
    await settle(tester);
    expect(find.text('寫入 0 筆'), findsOneWidget);
    expect(find.text('批量修改支出（2 筆）'), findsNothing);
    await tester.tap(find.text('全選'));
    await settle(tester);

    // The first switch is the one for all picked lines.
    List<bool> switches() => [for (final s in tester.widgetList<Switch>(find.byType(Switch))) s.value];
    final before = switches().first;
    await tester.tap(find.byType(Switch).first);
    await settle(tester);
    expect(switches(), List.filled(3, !before));

    await tester.tap(find.text('捨棄已選（2）'));
    await settle(tester);
    // The question's own button says the same.
    await tester.tap(find.text('捨棄已選（2）').last);
    await settle(tester);
    expect(services.sync.pending.items.bank, isEmpty);
    expect(services.sync.pending.items.discarded, hasLength(2));
    await close(tester);
  });

  testWidgets('swiping shows the actions of a row; a long swipe does the first', (tester) async {
    await open(tester, const PendingScreen());
    final done = <String>[];
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => SmbPage(
              title: '',
              children: [
                SwipeActions(
                  key: const ValueKey('row'),
                  actions: [
                    ('甲', () => done.add('甲'), destructive: true),
                    ('乙', () => done.add('乙'), destructive: false),
                  ],
                  child: ButtonRow('列', onPressed: () => done.add('列')),
                ),
              ],
            ),
          ),
        );
    await settle(tester);
    await tester.tap(find.text('列'));
    expect(done, ['列']);
    await tester.drag(find.text('列'), const Offset(-120, 0));
    await settle(tester);
    // The open row closes instead of being pressed.
    await tester.tap(find.byType(ButtonRow), warnIfMissed: false);
    await settle(tester);
    expect(done, ['列']);
    expect(find.text('乙'), findsNothing);
    await tester.drag(find.text('列'), const Offset(-120, 0));
    await settle(tester);
    await tester.tap(find.text('乙'));
    await settle(tester);
    expect(done, ['列', '乙']);
    await tester.drag(find.text('列'), const Offset(-330, 0));
    await settle(tester);
    expect(done, ['列', '乙', '甲']);
    await close(tester);
  });

  testWidgets('the statement periods are a sync setting, not a bank', (tester) async {
    await open(tester, const SyncHubScreen());
    await settle(tester);
    expect(find.text('刷卡查詢期別'), findsNothing);
    await tester.tap(find.text('自動登入與同步設定'));
    await settle(tester);
    await tester.tap(find.text('刷卡查詢期別'));
    await settle(tester);
    // The last one picked cannot be taken away.
    await tester.tap(find.text('未入帳').last);
    await settle(tester);
    expect(services.sync.state.cardRanges, [0]);
    await tester.tap(find.text('本期'));
    await settle(tester);
    await tester.tap(find.text('未入帳').last);
    await settle(tester);
    expect(services.sync.state.cardRanges, [1]);
    await close(tester);
  });

  testWidgets('no statement periods without a membership', (tester) async {
    // The test app has member features open.
    AppIdentity.current = AppIdentity.shipping;
    addTearDown(() => AppIdentity.current = AppIdentity.testApp);
    await open(tester, const AutomationScreen(), member: false);
    await settle(tester);
    expect(find.text('刷卡查詢期別'), findsNothing);
    await close(tester);
  });
}
