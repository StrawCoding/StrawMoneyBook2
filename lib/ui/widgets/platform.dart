/// The controls that exist twice: the system's own on iOS, and the app's everywhere else.
/// Screens use one name for both; which one it is gets fixed when the app is compiled.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart'
    show
        CupertinoActionSheet,
        CupertinoActionSheetAction,
        CupertinoAlertDialog,
        CupertinoDialogAction,
        CupertinoIcons,
        showCupertinoModalPopup;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../core/dates.dart';
import 'color_dialog.dart';
import 'icons.dart';
import 'native_view.dart';

/// A constant in release builds, so the other platform's branch is left out of the app.
@pragma('vm:platform-const-if', !kDebugMode)
bool get onIos => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

/// `SystemUI.swift` answers the `ui.` calls.
const _channel = MethodChannel('com.strawcoding.strawmoneybook2/native');

/// The open picker says what it holds each time that changes, as SwiftUI's bindings do.
const _changes = MethodChannel('com.strawcoding.strawmoneybook2/ui');

Future<R?> _picker<R>(
  String method,
  Map<String, Object?> arguments,
  void Function(Object value)? onChanged,
  Future<R?> Function() own,
) async {
  if (onChanged == null) return _system(method, arguments, own);
  _changes.setMethodCallHandler((call) async => onChanged(call.arguments as Object));
  try {
    return await _system<R>(method, arguments, own);
  } finally {
    _changes.setMethodCallHandler(null);
  }
}

/// What a control of the system has to know about the app around it.
Map<String, Object?> _look(BuildContext context) {
  final theme = SmbTheme.of(context);
  return {'dark': theme.dark, 'tint': theme.primary.toARGB32()};
}

/// Where the widget of [context] is on the screen.
List<double> _place(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  final rect = box.localToGlobal(Offset.zero) & box.size;
  return [rect.left, rect.top, rect.width, rect.height];
}

/// Puts the keyboard away and waits until the page has settled, so that the place measured for a
/// popover is where the control ends up.
Future<void> _settle(BuildContext context) async {
  if (!onIos) return;
  FocusManager.instance.primaryFocus?.unfocus();
  final view = View.of(context);
  for (var i = 0; i < 20 && view.viewInsets.bottom > 0; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

/// Shows the system's control. [own] is the way out when the system cannot show it.
Future<R?> _system<R>(String method, Map<String, Object?> arguments, Future<R?> Function() own) async {
  try {
    return await _channel.invokeMethod<R>(method, arguments);
  } on PlatformException {
    return own();
  } on MissingPluginException {
    return own();
  }
}

/// Closes what the system shows above the app, which the app's lock screen cannot cover.
Future<void> closeSystemPopups() async {
  if (!onIos) return;
  try {
    await _channel.invokeMethod<void>('ui.close');
  } on PlatformException {
    // Nothing is open.
  } on MissingPluginException {
    // No Swift side, so nothing is open.
  }
}

// MARK: Alerts and action sheets

enum PopupRole { normal, destructive, cancel }

/// An alert, or an action sheet with [sheet]: the place of the chosen button, null when closed.
Future<int?> showPopup(
  BuildContext context,
  String title,
  List<(String, PopupRole)> buttons, {
  String? message,
  bool sheet = false,
}) {
  Future<int?> own() async {
    if (!context.mounted) return null;
    if (sheet) {
      Widget button(BuildContext context, int i) => CupertinoActionSheetAction(
        isDestructiveAction: buttons[i].$2 == PopupRole.destructive,
        onPressed: () => Navigator.pop(context, i),
        child: Text(buttons[i].$1),
      );
      final cancel = buttons.indexWhere((b) => b.$2 == PopupRole.cancel);
      return showCupertinoModalPopup<int>(
        context: context,
        builder: (context) => CupertinoActionSheet(
          title: Text(message == null ? title : '$title\n$message'),
          actions: [
            for (var i = 0; i < buttons.length; i++)
              if (i != cancel) button(context, i),
          ],
          cancelButton: cancel < 0 ? null : button(context, cancel),
        ),
      );
    }
    return showDialog<int>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: Text(title),
        content: message == null ? null : Text(message),
        actions: [
          for (final (i, (label, role)) in buttons.indexed)
            CupertinoDialogAction(
              isDestructiveAction: role == PopupRole.destructive,
              onPressed: () => Navigator.pop(context, i),
              child: Text(label),
            ),
        ],
      ),
    );
  }

  if (!onIos) return own();
  return _system('ui.alert', {
    ..._look(context),
    'title': title,
    'message': message,
    'sheet': sheet,
    'buttons': [
      for (final (label, role) in buttons) {'title': label, 'role': role.name},
    ],
  }, own);
}

// MARK: Menus

class MenuChoice {
  const MenuChoice(this.title, this.run, {this.icon, this.on});
  final String title;
  final VoidCallback run;

  /// A category's icon.
  final String? icon;

  /// Set where one choice of the list is the current one.
  final bool? on;
}

class MenuGroup {
  const MenuGroup(this.choices, {this.title});
  final String? title;
  final List<MenuChoice> choices;
}

/// SwiftUI's `Menu`: [child] opens a list of choices.
class SmbMenu extends StatelessWidget {
  const SmbMenu({
    super.key,
    required this.label,
    required this.groups,
    required this.child,
    this.enabled = true,
    this.bar = false,
    this.under = false,
    this.atEnd = false,
    this.atStart = false,
  });
  final String label;
  final List<MenuGroup> groups;
  final Widget child;
  final bool enabled;

  /// An icon button of a navigation bar.
  final bool bar;

  /// The app's own menu opens below the child, not over it.
  final bool under;

  /// The menu belongs to the right end of the child, where a form row has its value.
  final bool atEnd;

  /// The menu belongs to the words at the left end of a full-width row.
  final bool atStart;

  List<PopupMenuEntry<VoidCallback>> _entries(BuildContext context) {
    final theme = SmbTheme.of(context);
    Widget content(MenuChoice c) {
      final text = Text(c.title);
      if (c.on != null) {
        return Row(
          children: [
            SizedBox(
              width: 28,
              child: c.on! ? Icon(CupertinoIcons.checkmark_alt, size: 20, color: theme.primary) : null,
            ),
            Flexible(child: text),
          ],
        );
      }
      if (c.icon == null) return text;
      return Row(
        spacing: 12,
        children: [
          CategoryIcon(c.icon, color: theme.text),
          Flexible(child: text),
        ],
      );
    }

    return [
      for (final group in groups) ...[
        if (group.title != null)
          PopupMenuItem(
            enabled: false,
            height: 32,
            child: Text(group.title!, style: TextStyle(color: theme.muted, fontSize: 13)),
          ),
        for (final choice in group.choices) PopupMenuItem(value: choice.run, child: content(choice)),
      ],
    ];
  }

  static const _limits = BoxConstraints(maxHeight: 420);

  Future<void> _open(BuildContext context) async {
    final choices = [for (final group in groups) ...group.choices];
    await _settle(context);
    if (!context.mounted) return;
    final place = _place(context);
    if (atEnd && place[2] > 160) {
      place[0] += place[2] - 160;
      place[2] = 160;
    }
    if (atStart && place[2] > 160) place[2] = 160;
    final look = _look(context);
    final shown = [
      for (final group in groups)
        {
          'title': group.title,
          'choices': [
            for (final c in group.choices)
              {'title': c.title, 'on': c.on ?? false, if (c.icon != null) ...await menuIcon(c.icon!)},
          ],
        },
    ];
    final picked = await _system<int>('ui.menu', {...look, 'place': place, 'groups': shown}, () async {
      if (!context.mounted) return null;
      final overlay = Navigator.of(context, rootNavigator: true).overlay!.context.findRenderObject()! as RenderBox;
      final run = await showMenu<VoidCallback>(
        context: context,
        useRootNavigator: true,
        constraints: _limits,
        position: RelativeRect.fromRect(
          overlay.globalToLocal(Offset(place[0], place[1] + (under ? place[3] : 0))) & Size(place[2], 0),
          Offset.zero & overlay.size,
        ),
        items: _entries(context),
      );
      return run == null ? null : choices.indexWhere((c) => c.run == run);
    });
    if (picked != null && context.mounted) choices[picked].run();
  }

  @override
  Widget build(BuildContext context) {
    if (onIos) {
      return Semantics(
        button: true,
        enabled: enabled,
        tooltip: label,
        child: InkWell(
          customBorder: bar ? const CircleBorder() : null,
          onTap: enabled ? () => _open(context) : null,
          child: bar ? SizedBox.square(dimension: 48, child: Center(child: child)) : child,
        ),
      );
    }
    return PopupMenuButton<VoidCallback>(
      // Above the tab bar.
      useRootNavigator: true,
      tooltip: label,
      enabled: enabled,
      position: under ? PopupMenuPosition.under : null,
      constraints: _limits,
      onSelected: (run) => run(),
      itemBuilder: _entries,
      icon: bar ? child : null,
      child: bar ? null : child,
    );
  }
}

// MARK: Dates, times and colours

/// Chooses a day; [context] is the control it belongs to. Null when nothing was chosen.
Future<CivilDate?> pickDay(
  BuildContext context,
  CivilDate initial, {
  DateTime? first,
  DateTime? last,
  ValueChanged<CivilDate>? onChanged,
}) async {
  CivilDate read(List<Object?> v) => CivilDate(v[0]! as int, v[1]! as int, v[2]! as int);
  final from = first ?? DateTime(2000), to = last ?? DateTime(2100);
  var start = initial.toDateTime();
  if (start.isBefore(from)) start = from;
  if (start.isAfter(to)) start = to;
  Future<List<Object?>?> own() async {
    if (!context.mounted) return null;
    final day = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: from,
      lastDate: to,
      locale: AppLanguage.locale,
    );
    return day == null ? null : [day.year, day.month, day.day];
  }

  await _settle(context);
  if (!context.mounted) return null;
  final picked = onIos
      ? await _picker<List<Object?>>(
          'ui.date',
          {
            ..._look(context),
            'place': _place(context),
            'locale': AppLanguage.locale.toString(),
            'value': [start.year, start.month, start.day],
            'min': [from.year, from.month, from.day],
            'max': [to.year, to.month, to.day],
          },
          onChanged == null ? null : (v) => onChanged(read(v as List<Object?>)),
          own,
        )
      : await own();
  return picked == null ? null : read(picked);
}

/// Chooses a time of day; [context] is the control it belongs to.
Future<TimeOfDay?> pickTime(BuildContext context, TimeOfDay initial, {ValueChanged<TimeOfDay>? onChanged}) async {
  TimeOfDay read(List<Object?> v) => TimeOfDay(hour: v[0]! as int, minute: v[1]! as int);
  Future<List<Object?>?> own() async {
    if (!context.mounted) return null;
    final time = await showTimePicker(context: context, initialTime: initial);
    return time == null ? null : [time.hour, time.minute];
  }

  await _settle(context);
  if (!context.mounted) return null;
  final picked = onIos
      ? await _picker<List<Object?>>(
          'ui.time',
          {
            ..._look(context),
            'place': _place(context),
            'locale': AppLanguage.locale.toString(),
            'hours24': MediaQuery.alwaysUse24HourFormatOf(context),
            'value': [initial.hour, initial.minute],
          },
          onChanged == null ? null : (v) => onChanged(read(v as List<Object?>)),
          own,
        )
      : await own();
  return picked == null ? null : read(picked);
}

/// Chooses a colour, as 0xRRGGBB.
Future<int?> pickColor(BuildContext context, String title, int value, {ValueChanged<int>? onChanged}) {
  Future<int?> own() async =>
      context.mounted ? showDialog<int>(context: context, builder: (_) => ColorDialog(title, value)) : null;
  if (!onIos) return own();
  return _picker(
    'ui.color',
    {..._look(context), 'title': title, 'value': value},
    onChanged == null ? null : (v) => onChanged(v as int),
    own,
  );
}

// MARK: Controls standing in the page

/// Sideways drags belong to the control, up and down ones to the list around it.
final _sideways = {Factory<OneSequenceGestureRecognizer>(HorizontalDragGestureRecognizer.new)};

class SmbSwitch extends StatelessWidget {
  const SmbSwitch(this.value, {super.key, required this.onChanged});
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => onIos
      // As wide as the widest UISwitch, which is held at the right end.
      ? SizedBox(
          width: 64,
          height: 32,
          child: NativeView(
            'switch',
            {'value': value},
            gestures: _sideways,
            onChanged: onChanged == null ? null : (v) => onChanged!(v as bool),
          ),
        )
      : Switch(value: value, onChanged: onChanged, activeTrackColor: const Color(0xff30d158));
}

class SmbStepper extends StatelessWidget {
  const SmbStepper(this.value, {super.key, required this.min, required this.max, required this.onChanged});
  final int value, min, max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 96,
    height: 32,
    child: NativeView(
      'stepper',
      {'value': value, 'min': min, 'max': max},
      // Held down, it keeps counting.
      gestures: {Factory<OneSequenceGestureRecognizer>(LongPressGestureRecognizer.new)},
      onChanged: (v) => onChanged(v as int),
    ),
  );
}

class SmbSpinner extends StatelessWidget {
  const SmbSpinner({super.key, this.size = 36});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: onIos
        ? const NativeView('spinner', {}, hitTest: PlatformViewHitTestBehavior.transparent)
        : CircularProgressIndicator(strokeWidth: size < 24 ? 2 : 4),
  );
}

class SmbSlider extends StatelessWidget {
  const SmbSlider(this.label, this.value, {super.key, required this.max, this.divisions, required this.onChanged});
  final String label;
  final double value, max;
  final int? divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => onIos
      ? SizedBox(
          width: double.infinity,
          height: 40,
          child: NativeView(
            'slider',
            {'value': value, 'max': max, 'divisions': divisions, 'tint': SmbTheme.of(context).primary.toARGB32()},
            gestures: _sideways,
            onChanged: (v) => onChanged(v as double),
          ),
        )
      : Slider(
          padding: const EdgeInsets.symmetric(vertical: 10),
          value: value,
          max: max,
          divisions: divisions,
          semanticFormatterCallback: (v) => '$label ${v.round()}',
          onChanged: onChanged,
        );
}
