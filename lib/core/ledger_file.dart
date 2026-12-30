/// Reading and writing the single-file ledger.
///
/// Safety rule: only a missing file may be treated as "new install". A file that exists but cannot be
/// read or understood throws, so the caller never overwrites the user's data with an empty book.
library;

import 'dart:convert';
import 'dart:io';

import 'ledger_book.dart';

class LedgerLoadError implements Exception {
  LedgerLoadError(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract final class LedgerFile {
  /// Returns null only when there is no file at [path].
  static LedgerBook? load(String path) {
    if (FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) return null;
    final LedgerBook book;
    try {
      book = decode(File(path).readAsStringSync());
    } on LedgerLoadError {
      rethrow;
    } catch (e) {
      throw LedgerLoadError('帳本檔無法讀取：$e');
    }
    return book;
  }

  /// The same checks for a backup or a copy from another device.
  static LedgerBook decode(String text) {
    final LedgerBook book;
    try {
      final json = jsonDecode(text) as Map<String, dynamic>;
      final version = json['version'] as int;
      if (version > LedgerBook.currentVersion) {
        throw LedgerLoadError('帳本檔由較新版本的 App 建立（格式 $version），請先更新 App');
      }
      book = LedgerBook.fromJson(json);
    } on LedgerLoadError {
      rethrow;
    } catch (e) {
      throw LedgerLoadError('帳本檔無法讀取：$e');
    }
    if (book.ledgers.isEmpty) throw LedgerLoadError('帳本檔內沒有任何帳本');
    return book;
  }

  /// Written to a temporary file first and renamed, so a crash leaves the old file whole.
  static void save(LedgerBook book, String path) {
    File(path).parent.createSync(recursive: true);
    book.version = LedgerBook.currentVersion;
    writeAtomically(path, book.encode());
  }

  static void writeAtomically(String path, String text) {
    final temporary = File('$path.tmp')..writeAsStringSync(text, flush: true);
    temporary.renameSync(path);
  }
}
