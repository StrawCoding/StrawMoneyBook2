/// A UIKit control among the Flutter widgets; `NativeViews.swift` makes it.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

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

  @override
  Widget build(BuildContext context) => UiKitView(
    viewType: NativeView.type,
    creationParams: _sent,
    creationParamsCodec: const StandardMessageCodec(),
    onPlatformViewCreated: _created,
    gestureRecognizers: widget.gestures,
    hitTestBehavior: widget.hitTest,
  );
}
