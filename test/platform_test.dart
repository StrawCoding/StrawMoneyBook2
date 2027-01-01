/// The controls with two versions: the system's on iOS, the app's own elsewhere.
library;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoActionSheet, CupertinoAlertDialog;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:strawmoneybook2/core/dates.dart';
import 'package:strawmoneybook2/ui/widgets/kit.dart';

import 'native_views.dart';

const _channel = MethodChannel('com.strawcoding.strawmoneybook2/native');
const _ios = TargetPlatformVariant({TargetPlatform.iOS});
const _android = TargetPlatformVariant({TargetPlatform.android});

/// A page with one button per control; each writes its answer to the returned list.
Future<List<Object?>> _page(WidgetTester tester) async {
  if (defaultTargetPlatform == TargetPlatform.iOS) NativeViewsMock(tester);
  final answers = <Object?>[];
  Widget button(String name, Future<Object?> Function(BuildContext) run) => Builder(
    builder: (context) => TextButton(onPressed: () async => answers.add(await run(context)), child: Text(name)),
  );
  await tester.pumpWidget(
    SmbThemeScope(
      theme: SmbTheme.resolve(SmbTheme.defaultId, ThemeCustom()),
      child: MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              button('alert', (c) async {
                await alert(c, 'Title', 'Text');
                return 'closed';
              }),
              button('ask', (c) => ask(c, 'Sure?', action: 'Go', destructive: true)),
              button('confirm', (c) => confirm(c, 'Remove?', message: 'For good', action: 'Remove')),
              button('day', (c) => pickDay(c, const CivilDate(2026, 7, 31), last: DateTime(2026, 7, 20))),
              button('time', (c) => pickTime(c, const TimeOfDay(hour: 8, minute: 5))),
              button('color', (c) => pickColor(c, 'Ground', 0x112233)),
              MenuPicker<int?>('menu', 1, const [(null, 'None'), (1, 'One')], onChanged: answers.add),
              SmbSlider('slider', 3, max: 10, onChanged: (_) {}),
            ],
          ),
        ),
      ),
    ),
  );
  return answers;
}

Map<String, MethodCall> _native(WidgetTester tester, Object? Function(MethodCall) answer) {
  final calls = <String, MethodCall>{};
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
    calls[call.method] = call;
    return answer(call);
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null));
  return calls;
}

void main() {
  testWidgets('iOS asks the system', variant: _ios, (tester) async {
    final calls = _native(
      tester,
      (call) => switch (call.method) {
        'ui.alert' => (call.arguments as Map)['sheet'] == true ? 0 : 1,
        'ui.menu' => 0,
        'ui.date' => [2026, 7, 2],
        'ui.time' => [21, 30],
        'ui.color' => 0xabcdef,
        _ => null,
      },
    );
    final answers = await _page(tester);
    for (final name in ['alert', 'ask', 'confirm', 'day', 'time', 'color', 'menu']) {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }
    expect(answers, [
      'closed',
      true,
      true,
      const CivilDate(2026, 7, 2),
      const TimeOfDay(hour: 21, minute: 30),
      0xabcdef,
      null,
    ]);
    final alertArgs = calls['ui.alert']!.arguments as Map;
    expect(alertArgs['message'], 'For good');
    expect([for (final b in alertArgs['buttons'] as List) (b as Map)['role']], ['destructive', 'cancel']);
    // A day outside the allowed days starts at the nearest one.
    expect((calls['ui.date']!.arguments as Map)['value'], [2026, 7, 20]);
    final menu = calls['ui.menu']!.arguments as Map;
    expect(
      [for (final c in ((menu['groups'] as List).single as Map)['choices'] as List) (c as Map)['on']],
      [false, true],
    );
    expect((menu['place'] as List)[2], 160);
    expect(find.byType(CupertinoAlertDialog), findsNothing);
  });

  testWidgets('an open picker of the system reports each change', variant: _ios, (tester) async {
    final seen = <CivilDate>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'com.strawcoding.strawmoneybook2/ui',
        const StandardMethodCodec().encodeMethodCall(const MethodCall('changed', [2026, 3, 4])),
        (_) {},
      );
      return [2026, 3, 5];
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null));
    await tester.pumpWidget(
      SmbThemeScope(
        theme: SmbTheme.resolve(SmbTheme.defaultId, ThemeCustom()),
        child: MaterialApp(
          home: Scaffold(body: DayRow('Day', const CivilDate(2026, 3, 1), onChanged: seen.add)),
        ),
      ),
    );
    await tester.tap(find.byType(DateChip));
    await tester.pumpAndSettle();
    expect(seen, [const CivilDate(2026, 3, 4), const CivilDate(2026, 3, 5)]);
  });

  testWidgets('the controls in the page are UIKit ones, and follow the app', variant: _ios, (tester) async {
    final native = NativeViewsMock(tester);
    var on = false, count = 2, picked = 'a', refuse = false;
    await tester.pumpWidget(
      SmbThemeScope(
        theme: SmbTheme.resolve(SmbTheme.defaultId, ThemeCustom()),
        child: MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, update) => ListView(
                children: [
                  SwitchRow('Switch', on, onChanged: (v) => update(() => on = refuse ? on : v)),
                  SegmentRow([('a', 'A'), ('b', 'B')], picked, onChanged: (v) => update(() => picked = v)),
                  StepperRow('Count', count, min: 0, max: 9, onChanged: (v) => update(() => count = v)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(UiKitView), findsNWidgets(3));
    await native.set('switch', true);
    await native.set('segmented', 1);
    await native.set('stepper', 3);
    expect((on, picked, count), (true, 'b', 3));
    expect(native.of('switch').single['value'], true);
    expect(native.of('segmented').single['value'], 1);
    // A change the app does not take is put back.
    refuse = true;
    await native.set('switch', false);
    expect(on, true);
    expect(native.of('switch').single['value'], true);
  });

  testWidgets('closing a control of the system chooses nothing', variant: _ios, (tester) async {
    _native(tester, (_) => null);
    final answers = await _page(tester);
    for (final name in ['ask', 'confirm', 'day', 'time', 'color', 'menu']) {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }
    expect(answers, [false, false, null, null, null]);
  });

  testWidgets('iOS falls back to the own controls when the system refuses', variant: _ios, (tester) async {
    _native(tester, (_) => throw PlatformException(code: 'native'));
    final answers = await _page(tester);
    await tester.tap(find.text('menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('None'));
    await tester.pumpAndSettle();
    expect(answers, [null]);
    await tester.tap(find.text('alert'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoAlertDialog), findsOneWidget);
  });

  testWidgets('Android never asks the system', variant: _android, (tester) async {
    final calls = _native(tester, (_) => null);
    final answers = await _page(tester);
    expect(find.byType(Slider), findsOneWidget);

    await tester.tap(find.text('ask'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('confirm'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoActionSheet), findsOneWidget);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('None'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('color'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '0a0b0c');
    await tester.pump();
    await tester.tap(find.byType(TextButton).last);
    await tester.pumpAndSettle();
    expect(answers, [true, true, null, 0x0a0b0c]);
    await closeSystemPopups();
    expect(calls, isEmpty);
  });

  testWidgets("a menu row's value sits at the right end", variant: _android, (tester) async {
    await tester.pumpWidget(
      SmbThemeScope(
        theme: SmbTheme.resolve(SmbTheme.defaultId, ThemeCustom()),
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                for (final icon in [null, 'fa-language'])
                  MenuPicker('Lang', 1, [(1, 'Value ${icon ?? ''}')], icon: icon, onChanged: (_) {}),
              ],
            ),
          ),
        ),
      ),
    );
    final end = tester.getRect(find.byType(Scaffold)).right;
    // The padding of the row, then the arrows and the gap before them.
    for (final value in ['Value ', 'Value fa-language']) {
      expect(tester.getRect(find.text(value)).right, moreOrLessEquals(end - 16 - 14 - 4, epsilon: 1));
    }
  });

  test('a category icon becomes a picture for the system menu', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final icon = await menuIcon('fa-tag');
    expect(icon['tinted'], isTrue);
    expect((icon['image']! as Uint8List).sublist(1, 4), 'PNG'.codeUnits);
    expect(await menuIcon('img:iVBORw=='), containsPair('tinted', false));
  });
}
