/// SMB `theme.service.js` colour schemes (same ids, names and hex values).
library;

import 'dart:convert';

import 'package:material_ui/material_ui.dart';

class SmbTheme {
  const SmbTheme(
    this.id,
    this.name,
    this.dark,
    this.bg,
    this.card,
    this.primary,
    this.secondary,
    this.text,
    this.muted,
    this.danger,
    this.ok,
    this.button,
    this.input, {
    this.radius = defaultRadius,
  });

  final String id, name;
  final bool dark;
  final Color bg, card, primary, secondary, text, muted, danger, ok, button, input;
  final double radius;

  static const defaultId = 'charcoal';
  static const defaultRadius = 18.0;

  static const all = <SmbTheme>[
    SmbTheme(
      'charcoal',
      '高級炭灰',
      true,
      Color(0xff121212),
      Color(0xff242424),
      Color(0xffffc107),
      Color(0xff81c784),
      Color(0xffeeeeee),
      Color(0xffb0b0b0),
      Color(0xffef9a9a),
      Color(0xff81c784),
      Color(0xff303030),
      Color(0xff1f1f1f),
    ),
    SmbTheme(
      'deep-ocean',
      '深海靜謐',
      true,
      Color(0xff0f172a),
      Color(0xff1e293b),
      Color(0xff38bdf8),
      Color(0xfffacc15),
      Color(0xfff1f5f9),
      Color(0xff94a3b8),
      Color(0xffff8a80),
      Color(0xff4ade80),
      Color(0xff1b2b47),
      Color(0xff162338),
    ),
    SmbTheme(
      'midnight-forest',
      '森林暗夜',
      true,
      Color(0xff051814),
      Color(0xff112520),
      Color(0xff66d9a6),
      Color(0xffffd54f),
      Color(0xffe0f2f1),
      Color(0xff9dc5be),
      Color(0xffff8a80),
      Color(0xff66d9a6),
      Color(0xff14312a),
      Color(0xff0f2923),
    ),
    SmbTheme(
      'morning-dew',
      '晨露青禾',
      false,
      Color(0xfff0f9ff),
      Color(0xffffffff),
      Color(0xff14b8a6),
      Color(0xff84cc16),
      Color(0xff334155),
      Color(0xff64748b),
      Color(0xffdc2626),
      Color(0xff16a34a),
      Color(0xffffffff),
      Color(0xffffffff),
    ),
    SmbTheme(
      'sunny-harvest',
      '日暖豐收',
      false,
      Color(0xfffefce8),
      Color(0xffffffff),
      Color(0xfff59e0b),
      Color(0xff10b981),
      Color(0xff1f2937),
      Color(0xff6b7280),
      Color(0xffdc2626),
      Color(0xff16a34a),
      Color(0xffffffff),
      Color(0xffffffff),
    ),
    SmbTheme(
      'modern-mint',
      '科技森綠',
      false,
      Color(0xfff3f4f6),
      Color(0xffffffff),
      Color(0xff0ea5e9),
      Color(0xff22c55e),
      Color(0xff111827),
      Color(0xff6b7280),
      Color(0xffdc2626),
      Color(0xff16a34a),
      Color(0xffffffff),
      Color(0xffffffff),
    ),
  ];

  static SmbTheme named(String id) => all.firstWhere((t) => t.id == id, orElse: () => all.first);

  /// A scheme with the user's own colours and corner radius laid over it.
  static SmbTheme resolve(String id, ThemeCustom custom) {
    final base = named(id);
    var dark = base.dark;
    var bg = base.bg, card = base.card, text = base.text;
    var muted = base.muted, danger = base.danger, ok = base.ok, button = base.button, input = base.input;
    if (custom.card != null) card = Color(0xff000000 | custom.card!);
    if (custom.text != null) text = Color(0xff000000 | custom.text!);
    final value = custom.bg;
    if (value != null) {
      bg = Color(0xff000000 | value);
      dark = 0.299 * ((value >> 16) & 0xff) + 0.587 * ((value >> 8) & 0xff) + 0.114 * (value & 0xff) < 128;
      // A background of the other darkness needs that darkness's colours for what was not set.
      if (dark != base.dark) {
        final other = dark ? all.first : named('modern-mint');
        if (custom.card == null) card = other.card;
        if (custom.text == null) text = other.text;
        (muted, danger, ok, button, input) = (other.muted, other.danger, other.ok, other.button, other.input);
      }
    }
    return SmbTheme(
      base.id,
      base.name,
      dark,
      bg,
      card,
      custom.primary == null ? base.primary : Color(0xff000000 | custom.primary!),
      base.secondary,
      text,
      muted,
      danger,
      ok,
      button,
      input,
      radius: custom.radius ?? base.radius,
    );
  }

  /// Text colour on top of [primary]: whichever of dark and white reads better.
  Color get onPrimary =>
      primary.computeLuminance() > 0.2 ? (dark ? bg : const Color(0xff111827)) : const Color(0xffffffff);

  static SmbTheme of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SmbThemeScope>()!.theme;

  ThemeData get data {
    final scheme = ColorScheme.fromSeed(seedColor: primary, brightness: dark ? Brightness.dark : Brightness.light)
        .copyWith(
          primary: primary,
          onPrimary: onPrimary,
          secondary: secondary,
          surface: card,
          onSurface: text,
          onSurfaceVariant: muted,
          error: danger,
          surfaceContainerHighest: button,
          surfaceContainerHigh: card,
          surfaceContainer: card,
          surfaceContainerLow: card,
        );
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
    return ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      splashFactory: InkRipple.splashFactory,
      // SwiftUI's `body`: what text and buttons without a font of their own are set in.
      textTheme: const TextTheme(
        bodyLarge: TextStyle(fontSize: 17, letterSpacing: 0),
        bodyMedium: TextStyle(fontSize: 17, letterSpacing: 0),
        labelLarge: TextStyle(fontSize: 17, letterSpacing: 0, fontWeight: FontWeight.w400),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        foregroundColor: text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: onPrimary,
        shape: const StadiumBorder(),
        elevation: 2,
      ),
      cardTheme: CardThemeData(color: card, elevation: 0, margin: EdgeInsets.zero, shape: shape),
      dialogTheme: DialogThemeData(backgroundColor: card, shape: shape),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: bg),
      dividerTheme: DividerThemeData(color: muted.withValues(alpha: 0.18), space: 1, thickness: 0.6),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: card,
        indicatorColor: primary.withValues(alpha: 0.18),
        elevation: 0,
      ),
      // A field is a card of its own, as in a grouped form.
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: card,
        hintStyle: TextStyle(color: muted.withValues(alpha: 0.6)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: button,
        contentTextStyle: TextStyle(color: text),
      ),
    );
  }
}

class SmbThemeScope extends InheritedWidget {
  const SmbThemeScope({super.key, required this.theme, required super.child});
  final SmbTheme theme;
  @override
  bool updateShouldNotify(SmbThemeScope old) => old.theme != theme;
}

/// What the user changed on top of a scheme; stored as JSON in the settings.
class ThemeCustom {
  ThemeCustom({this.primary, this.bg, this.card, this.text, this.radius, this.font});

  /// 0xRRGGBB.
  int? primary, bg, card, text;
  double? radius;

  /// 1 small … 4 extra large; null follows the system.
  int? font;

  static ThemeCustom decode(String raw) {
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return ThemeCustom(
        primary: (j['primary'] as num?)?.toInt(),
        bg: (j['bg'] as num?)?.toInt(),
        card: (j['card'] as num?)?.toInt(),
        text: (j['text'] as num?)?.toInt(),
        radius: (j['radius'] as num?)?.toDouble(),
        font: (j['font'] as num?)?.toInt(),
      );
    } catch (_) {
      return ThemeCustom();
    }
  }

  String encode() =>
      jsonEncode({'primary': ?primary, 'bg': ?bg, 'card': ?card, 'text': ?text, 'radius': ?radius, 'font': ?font});

  double? get textScale => switch (font) {
    1 => 0.9,
    2 => 1.05,
    3 => 1.15,
    4 => 1.3,
    _ => null,
  };
}
