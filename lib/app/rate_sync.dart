/// SMB `exchange-rate.service.js` with its default provider (open.er-api.com), at most once per interval.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/ledger_book.dart';
import 'l10n.dart';
import 'services.dart';
import 'store.dart';

const currencyCodes = ['TWD', 'USD', 'JPY', 'EUR', 'CNY', 'HKD', 'KRW', 'GBP'];

Future<Map<String, double>> fetchRates() async {
  final response = await http
      .get(Uri.parse('https://open.er-api.com/v6/latest/USD'))
      .timeout(const Duration(seconds: 20));
  final json = response.statusCode == 200 ? jsonDecode(response.body) : null;
  final raw = json is Map ? json['rates'] : null;
  final units = <String, double>{
    if (raw is Map)
      for (final e in raw.entries)
        if (e.value is num) e.key as String: (e.value as num).toDouble(),
  };
  final rates = Accounts.twdRates(units, currencyCodes);
  if (rates.isEmpty) throw CoreError(T('匯率來源沒有回應資料'));
  return rates;
}

/// Automatic runs only when some account uses a foreign currency and the last one is old enough.
/// Returns an error message when the download or save fails.
Future<String?> syncRates(BookStore store, Settings settings, {bool force = false}) async {
  if (!force) {
    final interval = settings.integer('rates.interval', 1).clamp(1, 24);
    final age = DateTime.now().millisecondsSinceEpoch / 1000 - settings.number('rates.last');
    if (!settings.flag('rates.auto', true) ||
        !store.book.accounts.any((a) => a.currencyCode != 'TWD') ||
        age < interval * 3600) {
      return null;
    }
  }
  try {
    final rates = await fetchRates();
    final changed = {
      for (final e in rates.entries)
        if (store.book.rates[e.key] != e.value) e.key: e.value,
    };
    if (changed.isNotEmpty) {
      final ok = store.run((b) {
        for (final e in changed.entries) {
          b.setRate(e.key, e.value);
        }
      });
      if (!ok) return store.takeError();
    }
    settings.set('rates.last', DateTime.now().millisecondsSinceEpoch / 1000);
    return null;
  } catch (e) {
    return L(e is CoreError ? e.message : '$e');
  }
}
