/// Display languages (SMB ships zh-TW, en, ja). Source strings are Traditional Chinese.
library;

import 'dart:ui';

import 'translations.dart';

enum AppLanguage {
  system,
  zh,
  en,
  ja;

  /// Own names, never translated.
  String get title => switch (this) {
    system => T('跟隨系統'),
    zh => '繁體中文',
    en => 'English',
    ja => '日本語',
  };

  /// The setting; [system] follows the phone.
  static AppLanguage chosen = AppLanguage.system;

  /// The language in use: anything but Chinese or Japanese is English.
  static AppLanguage get current {
    if (chosen != system) return chosen;
    final code = PlatformDispatcher.instance.locale.languageCode;
    return code == 'zh' ? zh : (code == 'ja' ? ja : en);
  }

  static Locale get locale => switch (current) {
    en => const Locale('en', 'US'),
    ja => const Locale('ja', 'JP'),
    _ => const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant', countryCode: 'TW'),
  };
}

final Map<String, (String, String)> _table = {
  for (final line in translationRows.split('\n'))
    if (line.split('|') case [final zh, final en, final ja]) zh: (en, ja),
};

/// Templates that can recognise an already formatted message, most specific first.
final List<(RegExp, String)> _patterns = () {
  final han = RegExp(r'[\u4E00-\u9FFF]');
  final keys = _table.keys.where((k) => k.contains('{0}') && han.hasMatch(k)).toList()
    ..sort((a, b) => a.length != b.length ? b.length.compareTo(a.length) : b.compareTo(a));
  return [
    for (final key in keys)
      (
        RegExp(
          '^${RegExp.escape(key).replaceAll(
            RegExp(r'\\\{[0-9]\\\}'),
            // A list template must not let one value swallow the next item.
            key.contains('、') || key.endsWith(' {0}') ? r'([^、，]+?)' : r'(.+?)',
          )}\$',
        ),
        key,
      ),
  ];
}();

String? _translation(String key) => switch (AppLanguage.current) {
  AppLanguage.en => _table[key]?.$1,
  AppLanguage.ja => _table[key]?.$2,
  _ => null,
};

String _fill(String template, List<Object?> values) {
  var out = template;
  for (var i = 0; i < values.length; i++) {
    out = out.replaceAll('{$i}', '${values[i]}');
  }
  return out;
}

/// Translates a string written in the app; `{0}`, `{1}` are replaced by [values].
// ignore: non_constant_identifier_names
String T(String template, [List<Object?> values = const []]) => _fill(_translation(template) ?? template, values);

/// Translates a message that arrives already formatted (errors and titles from the core).
// ignore: non_constant_identifier_names
String L(String text) {
  if (AppLanguage.current == AppLanguage.zh) return text;
  final exact = _translation(text);
  if (exact != null) return exact;
  for (final (pattern, key) in _patterns) {
    final match = pattern.firstMatch(text);
    if (match == null) continue;
    final values = [for (var i = 1; i <= match.groupCount; i++) _translation(match[i]!) ?? match[i]!];
    return _fill(_translation(key) ?? key, values);
  }
  // Lists such as the import summary are joined from separate pieces.
  for (final separator in const ['，', '、']) {
    if (text.contains(separator)) {
      return text.split(separator).map(L).join(AppLanguage.current == AppLanguage.ja ? '、' : ', ');
    }
  }
  return text;
}

/// Short weekday names, starting on Sunday or on Monday.
List<String> weekdayNames({required bool sundayFirst}) {
  final names = switch (AppLanguage.current) {
    AppLanguage.en => ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'],
    AppLanguage.ja => ['日', '月', '火', '水', '木', '金', '土'],
    _ => ['日', '一', '二', '三', '四', '五', '六'],
  };
  return sundayFirst ? names : [...names.skip(1), names.first];
}
