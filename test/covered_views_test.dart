/// A native control under a sheet must not be drawn, or iOS loses what the sheet paints over it.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:strawmoneybook2/app/theme.dart';
import 'package:strawmoneybook2/ui/widgets/ios.dart';
import 'package:strawmoneybook2/ui/widgets/native_view.dart';

import 'native_views.dart';

void main() {
  testWidgets('a control under a sheet is kept but not drawn', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    NativeViewsMock(tester);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        builder: (_, child) => SmbThemeScope(theme: SmbTheme.all.first, child: child!),
        // As the tabs are: a navigator inside the first page.
        home: CoverScope(
          child: Navigator(
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: SizedBox(width: 64, height: 32, child: NativeView('switch', {}))),
            ),
          ),
        ),
      ),
    );
    final view = find.byType(UiKitView);
    expect(view, findsOneWidget);
    navigator.currentState!.push(SheetRoute<void>((_) => const Scaffold()));
    await tester.pumpAndSettle();
    expect(find.byType(UiKitView, skipOffstage: false), findsOneWidget);
    expect(tester.widget<Visibility>(find.byType(Visibility, skipOffstage: false).last).visible, isFalse);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(view, findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });
}
