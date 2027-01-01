/// The fetched lines, kept on this device until the user books or discards them.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/ledger_file.dart';
import '../core/pending_imports.dart';
import 'app_log.dart';

class PendingInbox extends ChangeNotifier {
  /// [path] is `pending.json` in Application Support, where the SwiftUI app kept it.
  PendingInbox(this.path) {
    _load();
  }
  final String path;
  var items = PendingImports();

  /// Whether the file has been read; until then it is never written over.
  var _loaded = false;

  bool get ready {
    if (!_loaded) _load();
    return _loaded;
  }

  /// Reads the file and adds what was gathered meanwhile. One that cannot be decoded is renamed
  /// and kept; one that cannot be read or renamed stays where it is.
  void _load() {
    final file = File(path);
    final List<int> bytes;
    try {
      if (!file.existsSync()) {
        _loaded = true;
        return;
      }
      bytes = file.readAsBytesSync();
    } catch (e) {
      AppLog.write('暫存清單讀不到，先不覆寫：$e');
      return;
    }
    try {
      final found = PendingImports.fromJson(jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>);
      items = found..merge(items);
    } catch (e) {
      try {
        file.renameSync('$path.broken-${DateTime.now().millisecondsSinceEpoch ~/ 1000}');
        AppLog.write('暫存清單無法解讀，已改名保留：$e');
      } catch (e) {
        AppLog.write('暫存清單無法解讀也無法改名，先不覆寫：$e');
        return;
      }
    }
    _loaded = true;
  }

  /// Changed since the file was last written.
  bool _unsaved = false;

  void _save() {
    if (!_loaded) return;
    try {
      LedgerFile.writeAtomically(path, jsonEncode(items.toJson()));
      _unsaved = false;
    } catch (e) {
      AppLog.write('暫存清單無法儲存：$e');
    }
  }

  /// False when the list could not be written, so what is in it is not yet safe.
  bool change(void Function(PendingImports draft) body) {
    final wasLoaded = _loaded;
    if (!_loaded) _load();
    final before = jsonEncode(items.toJson());
    final next = PendingImports.fromJson(jsonDecode(before) as Map<String, dynamic>);
    body(next);
    final changed = jsonEncode(next.toJson()) != before;
    if (changed) {
      items = next;
      _unsaved = true;
    }
    if (_loaded && _unsaved) _save();
    // Also what was held back while the file could not be read.
    if (changed || (!wasLoaded && _loaded)) notifyListeners();
    return _loaded && !_unsaved;
  }

  /// Everything goes, the lists set aside as unreadable included.
  void clear() {
    items = PendingImports();
    _loaded = true;
    _unsaved = true;
    _save();
    try {
      final file = File(path);
      for (final other in file.parent.listSync()) {
        if (other is File && other.path.startsWith('${file.path}.broken-')) other.deleteSync();
      }
    } catch (e) {
      AppLog.write('暫存清單備份無法刪除：$e');
    }
    notifyListeners();
  }
}
