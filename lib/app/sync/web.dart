/// A website driven by scripts, kept to the hosts it is meant for.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:webview_flutter/webview_flutter.dart';

import '../app_log.dart';
import '../l10n.dart';

class PortalWeb {
  /// [allows] decides which main-frame addresses may load. [onError] reports connection failures,
  /// [onAlert] takes the page's alerts (null shows nothing), [channels] receive page messages.
  PortalWeb({
    required bool Function(Uri url) allows,
    void Function(String message)? onError,
    void Function(String message)? onAlert,
    Future<bool> Function(String message)? onConfirm,
    void Function()? onFinished,
    Map<String, void Function(String message)> channels = const {},
  }) {
    // Left over when the app was ended while a page was open.
    if (_live == 0) wipe();
    _live++;
    controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final url = Uri.tryParse(request.url);
            if (!request.isMainFrame || url == null || url.scheme == 'about') return NavigationDecision.navigate;
            return allows(url) ? NavigationDecision.navigate : NavigationDecision.prevent;
          },
          onPageStarted: (url) {
            loading = true;
            // The page that would have answered is gone.
            _abandon();
            this.url = Uri.tryParse(url);
          },
          onPageFinished: (url) {
            loading = false;
            this.url = Uri.tryParse(url);
            onFinished?.call();
          },
          onUrlChange: (change) => url = Uri.tryParse(change.url ?? '') ?? url,
          onWebResourceError: (error) {
            if (error.isForMainFrame != true) return;
            loading = false;
            _abandon();
            if (error.errorType == WebResourceErrorType.webContentProcessTerminated) {
              // Back to the first page. Nothing is sent again: the portals remember what they sent.
              if (_home != null) load(_home!);
              return;
            }
            // -999: replaced by another navigation.
            if (error.errorCode != -999) onError?.call(error.description);
          },
        ),
      )
      ..setOnJavaScriptAlertDialog((request) async => onAlert?.call(request.message))
      ..setOnJavaScriptConfirmDialog((request) async => await onConfirm?.call(request.message) ?? false)
      ..addJavaScriptChannel('smbReply', onMessageReceived: (m) => _reply(m.message));
    for (final e in channels.entries) {
      controller.addJavaScriptChannel(e.key, onMessageReceived: (m) => e.value(m.message));
    }
  }

  final controller = WebViewController();
  Uri? url;
  bool loading = true;
  final _waiting = <String, Completer<Map<String, dynamic>>>{};

  /// Portals that are open; the shared cookie store is only cleared when none is.
  static var _live = 0;
  static Future<void> _cleaning = Future.value();
  String? _home;
  var _closed = false, _forgotten = false;

  Future<void> load(String address) async {
    if (_closed) return;
    _home ??= address;
    loading = true;
    await _cleaning;
    if (_closed) return;
    url = Uri.parse(address);
    await controller.loadRequest(url!);
  }

  /// Signs out of every website on this phone.
  static Future<void> wipe() => _cleaning = _cleaning.then((_) async {
    try {
      await WebViewCookieManager().clearCookies();
    } catch (e) {
      AppLog.write('清除網頁資料失敗：$e');
    }
  });

  /// Gives up on a load that is taking too long, so that another page can be asked for.
  Future<void> stop() async {
    loading = false;
    await run('window.stop()');
  }

  /// Stops at once: whatever is still running gets nothing more from the page and sends nothing.
  void close() {
    if (_closed) return;
    _closed = true;
    _abandon();
    controller.loadRequest(Uri.parse('about:blank')).catchError((Object _) {});
  }

  void _abandon() {
    for (final waiting in _waiting.values.toList()) {
      if (!waiting.isCompleted) waiting.complete({});
    }
    _waiting.clear();
  }

  /// Nothing of a session stays on the phone.
  Future<void> forget() async {
    if (_forgotten) return;
    _forgotten = true;
    close();
    if (--_live > 0) return;
    await wipe();
    try {
      await controller.clearLocalStorage();
      await controller.clearCache();
    } catch (e) {
      AppLog.write('清除網頁資料失敗：$e');
    }
  }

  /// Runs a script for its effect.
  Future<void> run(String script) async {
    if (_closed) return;
    try {
      await controller.runJavaScript(script);
    } catch (e) {
      AppLog.write('網頁腳本失敗：$e');
    }
  }

  /// The value of a JavaScript expression; null when it failed. A trailing semicolon is allowed.
  Future<Object?> eval(String expression) async {
    if (_closed) return null;
    var source = expression.trim();
    while (source.endsWith(';')) {
      source = source.substring(0, source.length - 1);
    }
    try {
      final raw = await controller.runJavaScriptReturningResult('JSON.stringify(($source\n) ?? null)');
      var value = raw is String ? jsonDecode(raw) : raw;
      // Android quotes the returned string once more.
      if (raw is String && value is String && raw.startsWith('"\\"')) value = jsonDecode(value);
      return value;
    } catch (e) {
      return null;
    }
  }

  /// Runs [body] as an async function with [arguments] in scope; an empty map when it could not run.
  Future<Map<String, dynamic>> callAsync(String body, Map<String, Object?> arguments) async {
    if (_closed) return {};
    final id = '${Random.secure().nextInt(1 << 32)}';
    final done = Completer<Map<String, dynamic>>();
    _waiting[id] = done;
    final consts = [for (final e in arguments.entries) 'const ${e.key} = ${jsonEncode(e.value)};'].join('\n');
    try {
      await controller.runJavaScript('''
(async function(){
$consts
$body
})().then(function(r){ smbReply.postMessage(JSON.stringify({id: "$id", r: r || {}})); },
          function(e){ smbReply.postMessage(JSON.stringify({id: "$id"})); });''');
      return await done.future.timeout(const Duration(seconds: 90));
    } catch (e) {
      return {};
    } finally {
      _waiting.remove(id);
    }
  }

  void _reply(String message) {
    try {
      final json = jsonDecode(message) as Map<String, dynamic>;
      _waiting.remove(json['id'])?.complete((json['r'] as Map?)?.cast<String, dynamic>() ?? {});
    } catch (_) {}
  }

  /// Tables as `[table][row][cell]` from a script's result.
  static List<List<List<String>>> tables(Object? value) => [
    if (value is List)
      for (final table in value)
        [
          if (table is List)
            for (final row in table)
              [
                if (row is List)
                  for (final cell in row) '$cell',
              ],
        ],
  ];

  /// The picture already loaded in the page (not a new request), from whichever frame has it.
  Future<String?> picture(String selector) async {
    final data = await eval('''
(function visit(win) {
  try {
    var img = win.document.querySelector(${jsonEncode(selector)});
    if (img && img.complete && img.naturalWidth) {
      var c = win.document.createElement('canvas');
      c.width = img.naturalWidth; c.height = img.naturalHeight;
      var g = c.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, c.width, c.height);
      g.drawImage(img, 0, 0);
      return c.toDataURL('image/png');
    }
    for (var i = 0; i < win.frames.length; i++) { var r = visit(win.frames[i]); if (r) return r; }
  } catch (e) {}
  return '';
})(window)''');
    if (data is! String) return null;
    final comma = data.indexOf(',');
    return comma < 0 ? null : data.substring(comma + 1);
  }

  String connectionError(String description) => T('無法連線：{0}', [description]);
}
