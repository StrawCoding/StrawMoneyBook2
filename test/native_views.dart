/// Stands in for `NativeViews.swift`: records the UIKit controls asked for and answers for them.
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class NativeViewsMock {
  NativeViewsMock(this.tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform_views, (call) async {
      if (call.method == 'create') {
        final args = call.arguments as Map;
        final bytes = args['params'] as Uint8List;
        views[args['id'] as int] =
            const StandardMessageCodec().decodeMessage(ByteData.sublistView(bytes))! as Map<Object?, Object?>;
        final channel = MethodChannel('com.strawcoding.strawmoneybook2/view/${args['id']}');
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (update) async {
          views[args['id'] as int] = update.arguments as Map<Object?, Object?>;
          return null;
        });
      } else if (call.method == 'dispose') {
        views.remove(call.arguments as int);
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform_views, null),
    );
  }
  final WidgetTester tester;

  /// What each live control was last told to show.
  final views = <int, Map<Object?, Object?>>{};

  Iterable<Map<Object?, Object?>> of(String kind) => views.values.where((v) => v['kind'] == kind);

  /// The tab bar waits for its pictures, which are only drawn in real time.
  Future<void> drawn() async {
    // One picture after the other: each needs a real moment, then a frame.
    for (var i = 0; i < 30 && of('tabbar').isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(of('tabbar'), isNotEmpty);
  }

  /// The user setting the first control of [kind].
  Future<void> set(String kind, Object value) async {
    final id = views.entries.firstWhere((e) => e.value['kind'] == kind).key;
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'com.strawcoding.strawmoneybook2/view/$id',
      const StandardMethodCodec().encodeMethodCall(MethodCall('changed', value)),
      (_) {},
    );
    await tester.pumpAndSettle();
  }
}
