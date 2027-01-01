/// A UIKit control among the Flutter widgets; `NativeViews.swift` makes it.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

/// Put around screens that have navigators of their own, so that the controls in them know when
/// something covers the whole.
class CoverScope extends StatelessWidget {
  const CoverScope({super.key, required this.child});
  final Widget child;

  static bool of(BuildContext context) =>
      (context.dependOnInheritedWidgetOfExactType<_Covered>()?.covered ?? false) ||
      !(ModalRoute.isCurrentOf(context) ?? true);

  @override
  Widget build(BuildContext context) => _Covered(covered: of(context), child: child);
}

class _Covered extends InheritedWidget {
  const _Covered({required this.covered, required super.child});
  final bool covered;

  @override
  bool updateShouldNotify(_Covered old) => old.covered != covered;
}

class NativeView extends StatefulWidget {
  const NativeView(
    this.kind,
    this.params, {
    super.key,
    this.onChanged,
    this.gestures = const {},
    this.hitTest = PlatformViewHitTestBehavior.opaque,
  });
  final String kind;

  /// What the control shows; sent again when it differs.
  final Map<String, Object?> params;

  /// What the user set it to.
  final ValueChanged<Object>? onChanged;

  /// The touches the control takes from a list around it.
  final Set<Factory<OneSequenceGestureRecognizer>> gestures;
  final PlatformViewHitTestBehavior hitTest;

  static const type = 'smb/control';

  @override
  State<NativeView> createState() => _NativeViewState();
}

class _NativeViewState extends State<NativeView> {
  MethodChannel? _channel;
  late var _sent = _params;

  Map<String, Object?> get _params => {
    'kind': widget.kind,
    'dark': SmbTheme.of(context).dark,
    'enabled': widget.onChanged != null,
    ...widget.params,
  };

  static bool _same(Map<String, Object?> a, Map<String, Object?> b) =>
      a.length == b.length && a.keys.every((k) => _equal(a[k], b[k]));

  static bool _equal(Object? a, Object? b) {
    if (a is Uint8List) return identical(a, b);
    if (a is List && b is List) {
      return a.length == b.length && List.generate(a.length, (i) => i).every((i) => _equal(a[i], b[i]));
    }
    if (a is Map && b is Map) return a.length == b.length && a.keys.every((k) => _equal(a[k], b[k]));
    return a == b;
  }

  void _update({bool always = false}) {
    final params = _params;
    if (!always && _same(params, _sent)) return;
    _sent = params;
    _channel?.invokeMethod<void>('update', params);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(NativeView old) {
    super.didUpdateWidget(old);
    _update();
  }

  void _created(int id) {
    _channel = MethodChannel('com.strawcoding.strawmoneybook2/view/$id')
      ..setMethodCallHandler((call) async {
        if (call.method != 'changed' || !mounted) return;
        widget.onChanged?.call(call.arguments as Object);
        // A refused change has to be put back.
        WidgetsBinding.instance
          ..addPostFrameCallback((_) {
            if (mounted) _update(always: true);
          })
          ..scheduleFrame();
      });
    // It may have changed while the view was being made.
    _update();
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  // A view left on screen under a sheet makes the engine drop what the sheet draws over it
  // (flutter/flutter#195589), so a covered one is kept but not drawn.
  @override
  Widget build(BuildContext context) => Visibility(
    visible: !CoverScope.of(context),
    maintainState: true,
    maintainAnimation: true,
    maintainSize: true,
    child: UiKitView(
      viewType: NativeView.type,
      creationParams: _sent,
      creationParamsCodec: const StandardMessageCodec(),
      onPlatformViewCreated: _created,
      gestureRecognizers: widget.gestures,
      hitTestBehavior: widget.hitTest,
    ),
  );
}
