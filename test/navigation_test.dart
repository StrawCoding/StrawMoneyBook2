/// Tabs keep their own pages; sheets are dragged and swiped as on iOS.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:strawmoneybook2/app/services.dart';
import 'package:strawmoneybook2/app/store.dart';
import 'package:strawmoneybook2/ui/app.dart';
import 'package:strawmoneybook2/ui/widgets/kit.dart';

import 'native_views.dart';

void main() {
  testWidgets(
    'the tab bar stays, and sheets are swiped and dragged away',
    variant: const TargetPlatformVariant({TargetPlatform.iOS}),
    (tester) async {
      final directory = Directory.systemTemp.createTempSync('smb');
      addTearDown(() => directory.deleteSync(recursive: true));
      SharedPreferences.setMockInitialValues({'auto.learn.asked': true, 'language': 'zh'});
      final services = Services(Settings(await SharedPreferences.getInstance()), '${directory.path}/book');
      Directory('${directory.path}/book').createSync();
      File('test/fixtures/swift/swift-book.json').copySync('${directory.path}/book/ledger.json');
      final store = BookStore('${directory.path}/book', isMember: () => false);
      final native = NativeViewsMock(tester);
      await tester.pumpWidget(SmbApp(services: services, store: store));
      await tester.pump(const Duration(seconds: 1));
      await native.drawn();

      // The system draws the tab bar: its taps arrive as the number of the tab.
      const home = 0, settings = 4;
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate);
      }

      await native.set('tabbar', settings);
      await tap(find.text('匯率'));
      expect(find.byType(SmbTabBar).hitTestable(), findsOneWidget);
      expect(native.of('tabbar').single['value'], settings);
      expect(find.text('自動同步匯率'), findsOneWidget);
      // Another tab and back: the page is still there. Tapping the tab again returns to its start.
      await native.set('tabbar', home);
      await native.set('tabbar', settings);
      expect(find.text('自動同步匯率'), findsOneWidget);
      await native.set('tabbar', settings);
      expect(find.text('自動同步匯率'), findsNothing);

      // A sheet covers the bar.
      final context = tester.element(find.text('帳本管理'));
      context.push(
        Builder(
          builder: (c) => SmbPage(
            title: '第一頁',
            children: [
              TextButton(
                onPressed: () => c.push(const SmbPage(title: '第二頁', children: [])),
                child: const Text('下一頁'),
              ),
            ],
          ),
        ),
        dialog: true,
      );
      await tester.pumpAndSettle();
      expect(find.byType(SmbTabBar).hitTestable(), findsNothing);
      await tap(find.text('下一頁'));
      await tester.dragFrom(const Offset(5, 300), const Offset(600, 0));
      await tester.pumpAndSettle();
      expect(find.text('第二頁'), findsNothing);

      // A short pull springs back; a long one closes.
      final top = tester.getTopLeft(find.text('第一頁')).dy;
      await tester.timedDrag(find.text('第一頁'), const Offset(0, 60), const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('第一頁')).dy, top);
      await tester.timedDrag(find.text('第一頁'), const Offset(0, 400), const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('第一頁'), findsNothing);
    },
  );
}
