import 'dart:math';

import 'dates.dart';

/// Cuts the days a sync asks for into pieces a website accepts. Pieces do not overlap.
abstract final class SyncRange {
  static List<DayRange> split(CivilDate start, CivilDate end, int days) {
    final out = <DayRange>[];
    var first = start.compareTo(end) <= 0 ? start : end;
    while (first.compareTo(end) <= 0) {
      final step = first.addDays(max(1, days) - 1);
      final last = step.compareTo(end) <= 0 ? step : end;
      out.add(DayRange(first, last));
      first = last.addDays(1);
    }
    return out;
  }

  /// One piece per calendar month.
  static List<DayRange> months(CivilDate start, CivilDate end) {
    final out = <DayRange>[];
    var first = start.compareTo(end) <= 0 ? start : end;
    while (first.compareTo(end) <= 0) {
      final monthEnd = CivilDate(first.year, first.month, CivilDate.daysIn(first.year, first.month));
      out.add(DayRange(first, monthEnd.compareTo(end) <= 0 ? monthEnd : end));
      first = monthEnd.addDays(1);
    }
    return out;
  }
}

/// Whether a sync source is run on opening the app. Times are seconds since the epoch.
abstract final class SyncThrottle {
  /// An hour after it last succeeded; after failures ten minutes, doubling up to six hours.
  static bool due({required num now, required num succeeded, required num tried, int failures = 0}) {
    final wait = min(600 * (1 << (failures - 1).clamp(0, 6)), 21600);
    return now - succeeded >= 3600 && now - tried >= wait;
  }
}

/// Names of backup files: one per backup run, stamped to the second.
abstract final class BackupFiles {
  static const defaultKeep = 3;
  /// What this app's files are called; others in the same folder are never listed or removed.
  static String prefix = 'StrawMB-';
  static bool _stamped(String name) =>
      name.startsWith(prefix) && RegExp(r'^\d{4}-\d{2}-\d{2}-\d{6}\.json$').hasMatch(name.substring(prefix.length));

  /// [stamp] is "yyyy-MM-dd-HHmmss".
  static String name(String stamp) => '$prefix$stamp.json';

  static String stamp(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)}-${two(t.hour)}${two(t.minute)}${two(t.second)}';
  }

  /// Backup files only, newest first. The "latest" copy from older versions goes last.
  static List<String> sorted(Iterable<String> names) {
    final all = names.toSet().where((n) => n.startsWith(prefix) && n.endsWith('.json')).toList();
    String stem(String n) => n.substring(0, n.length - 5);
    final latest = '${prefix}latest.json';
    final dated = all.where((n) => n != latest).toList()..sort((a, b) => stem(b).compareTo(stem(a)));
    return all.contains(latest) ? [...dated, latest] : dated;
  }

  /// Files to delete so that [keep] remain. Only stamped files are ever removed.
  static List<String> expired(Iterable<String> names, int keep) =>
      sorted(names).where(_stamped).skip(max(1, keep)).toList();
}
