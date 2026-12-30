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
    try {
      items = PendingImports.fromJson(jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>);
    } catch (_) {
      items = PendingImports();
    }
  }
  final String path;
  late PendingImports items;

  void change(void Function(PendingImports draft) body) {
    final before = jsonEncode(items.toJson());
    final next = PendingImports.fromJson(jsonDecode(before) as Map<String, dynamic>);
    body(next);
    final after = jsonEncode(next.toJson());
    if (after == before) return;
    items = next;
    try {
      LedgerFile.writeAtomically(path, after);
    } catch (e) {
      AppLog.write('暫存清單無法儲存：$e');
    }
    notifyListeners();
  }

  void clear() => change((d) {
    d.bank = [];
    d.invoices = [];
    d.discarded = [];
  });
}
