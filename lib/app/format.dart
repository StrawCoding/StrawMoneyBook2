/// Display formatting only. Storage and math stay in integer minor units.
library;

import '../core/ledger_book.dart';
import 'l10n.dart';

abstract final class MoneyFormat {
  /// Decimals only when there are any: 120, 120.50.
  static String text(int minor, {bool signed = false}) {
    final size = minor == int64Min ? int64Max : minor.abs();
    final whole = (size ~/ 100).toString();
    final grouped = StringBuffer();
    for (var i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) grouped.write(',');
      grouped.write(whole[i]);
    }
    final cents = size % 100;
    final body = cents == 0 ? '$grouped' : '$grouped.${cents.toString().padLeft(2, '0')}';
    final sign = minor < 0 ? '-' : (signed && minor > 0 ? '+' : '');
    return '$sign$body';
  }

  /// For putting an amount back into a text field.
  static String editable(int minor) => text(minor.abs()).replaceAll(',', '');
}

/// A positive amount typed by hand, or null.
/// A typed amount, which may be a sum like "100+20"; null when it is not a positive number.
int? positiveMinor(String text) {
  final value = AmountExpression.evaluate(AmountExpression.normalizeSource(text.replaceAll(',', '')));
  if (value == null || !value.isFinite || value <= 0 || value > LedgerBook.maxAmountMinor / 100) return null;
  final minor = jsRound(value * 100).toInt();
  return minor > 0 ? minor : null;
}

int? signedMinor(String text) {
  final value = double.tryParse(text.replaceAll(',', '').trim());
  if (value == null || !value.isFinite || value.abs() > LedgerBook.maxAmountMinor / 100) return null;
  return jsRound(value * 100).toInt();
}

abstract final class DayKeys {
  static CivilDate today() => CivilDate.fromDateTime(DateTime.now());
  static DateTime date(CivilDate day) => DateTime(day.year, day.month, day.day, 12);
  static String time(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  /// Calendar months read "2027 年 2 月"; pay cycles show their exact span.
  static String title(DayRange range, {required bool payCycle}) =>
      payCycle ? '${range.start} ~ ${range.end}' : T('{0} 年 {1} 月', [range.start.year, range.start.month]);
}
