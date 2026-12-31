/// Runs the page scripts in node against a made-up page.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:strawmoneybook2/app/sync/scripts.dart';

bool get _hasNode {
  try {
    return Process.runSync('node', ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

void main() {
  test('the card statement scripts', () {
    final directory = Directory.systemTemp.createTempSync('smb-js');
    addTearDown(() => directory.deleteSync(recursive: true));
    final scripts = File('${directory.path}/scripts.json')
      ..writeAsStringSync(
        jsonEncode({'card': cardScript, 'busy': hostBusyScript, 'send': bankSendScript, 'tables': tablesScript}),
      );
    final result = Process.runSync('node', ['test/scripts_test.js', scripts.path]);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
  }, skip: _hasNode ? false : 'node is not installed');
}
