import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:strawmoneybook2/app/translations.dart';
import 'package:strawmoneybook2/app/version.dart';

void main() {
  test('every string shown through T has English and Japanese', () {
    final known = {for (final row in translationRows.split('\n')) row.split('|').first.replaceAll(r'\n', '\n')};
    final missing = <String>{};
    final call = RegExp(r"\bT\(\s*'((?:[^'\\$]|\\.)*)'");
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      for (final m in call.allMatches(file.readAsStringSync())) {
        final text = m[1]!.replaceAll(r'\n', '\n').replaceAll(r"\'", "'");
        if (RegExp('[\u4e00-\u9fff]').hasMatch(text) && !known.contains(text)) missing.add(text);
      }
    }
    expect(missing, isEmpty, reason: missing.map((s) => s.replaceAll("\n", r"\n")).join("\n"));
  });

  test('the version shown is the one built', () {
    final version = RegExp(r'^version: ([\d.]+)', multiLine: true).firstMatch(File('pubspec.yaml').readAsStringSync());
    expect(version?[1], appVersion);
  });
}
