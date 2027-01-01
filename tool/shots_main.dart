/// The app with a driver that opens every screen and waits for the host to photograph it.
/// Only for the simulator job in CI; see `tool/ios_shots.sh`.
library;

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:strawmoneybook2/core/dates.dart';
import 'package:strawmoneybook2/main.dart' as app;
import 'package:strawmoneybook2/ui/app.dart';
import 'package:strawmoneybook2/ui/widgets/ios.dart';
import 'package:strawmoneybook2/ui/widgets/native_view.dart';

import 'screens.dart';

late final File _request;

Iterable<Element> _elements() sync* {
  final queue = [WidgetsBinding.instance.rootElement!];
  while (queue.isNotEmpty) {
    final element = queue.removeLast();
    yield element;
    final children = <Element>[];
    element.visitChildren(children.add);
    queue.addAll(children.reversed);
  }
}

Future<void> _wait([int milliseconds = 1500]) => Future<void>.delayed(Duration(milliseconds: milliseconds));

/// Asks the host for a picture and waits until it is taken.
Future<void> _photograph(String name) async {
  _request.writeAsStringSync(name);
  while (_request.existsSync()) {
    await _wait(200);
  }
}

/// The tallest list on the screen in front.
ScrollPosition? _list() {
  ScrollPosition? found;
  for (final element in _elements()) {
    if (element is! StatefulElement || element.state is! ScrollableState) continue;
    final position = (element.state as ScrollableState).position;
    final route = ModalRoute.of(element);
    if (position.axis != Axis.vertical || !position.hasContentDimensions || !(route?.isCurrent ?? false)) continue;
    final box = element.renderObject;
    // The other tabs stay built behind the one shown.
    if (box is! RenderBox || !TickerMode.valuesOf(element).enabled) continue;
    if (found == null || position.maxScrollExtent > found.maxScrollExtent) found = position;
  }
  return found;
}

/// The screen as it opens, then page by page to its end.
Future<void> _shoot(String name) async {
  await _wait();
  await _photograph(name);
  final list = _list();
  if (list == null) return;
  for (var page = 2; page <= 8 && list.pixels < list.maxScrollExtent - 1; page++) {
    list.jumpTo((list.pixels + list.viewportDimension * 0.75).clamp(0, list.maxScrollExtent));
    await _wait(700);
    await _photograph('$name~$page');
  }
}

Future<void> main() async {
  await app.main();
  final support = await getApplicationSupportDirectory();
  _request = File('${support.path}/shot');
  await _wait(4000);
  final shell = _elements().map((e) => e.widget).whereType<SmbApp>().first;
  // The sample book ends on this day, and so do the pictures of the SwiftUI app.
  shell.store.today = CivilDate(2026, 12, 31);
  // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
  shell.store.notifyListeners();
  try {
    await _shoot('00-home');
    for (var tab = 1; tab <= 4; tab++) {
      final bar = _elements().map((e) => e.widget).whereType<NativeView>().where((v) => v.kind == 'tabbar').first;
      bar.onChanged!(tab);
      await _shoot('0$tab-tab');
    }
    final navigator = _elements().whereType<StatefulElement>().map((e) => e.state).whereType<NavigatorState>().first;
    for (final entry in everyScreen(shell.store).entries) {
      navigator.push<void>(
        pushedScreens.contains(entry.key)
            ? MaterialPageRoute<void>(builder: (_) => entry.value)
            : SheetRoute<void>((_) => entry.value),
      );
      await _shoot(entry.key);
      navigator.popUntil((route) => route.isFirst);
      await _wait(800);
    }
  } catch (e, stack) {
    debugPrint('SHOTS FAILED: $e\n$stack');
    await _photograph('zz-failed');
  }
  _request.writeAsStringSync('done');
}
