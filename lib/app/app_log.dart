/// A small rolling log the user can read and share when something goes wrong.
library;

import 'dart:io';

abstract final class AppLog {
  static File? _file;
  static const _limit = 200 * 1024;

  static void start(String directory) => _file = File('$directory/app.log');

  static void write(String message) {
    final file = _file;
    if (file == null) return;
    try {
      if (file.existsSync() && file.lengthSync() > _limit) {
        final text = file.readAsStringSync();
        file.writeAsStringSync(text.substring(text.length ~/ 2));
      }
      file.writeAsStringSync('${DateTime.now().toString().substring(0, 19)} $message\n', mode: FileMode.append);
    } catch (_) {
      // Logging must never break the app.
    }
  }

  static String read() {
    try {
      return _file?.readAsStringSync() ?? '';
    } catch (_) {
      return '';
    }
  }

  static void clear() {
    try {
      _file?.deleteSync();
    } catch (_) {}
  }
}
