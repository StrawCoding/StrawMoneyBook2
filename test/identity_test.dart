/// The test app and the shipping app must never share an identifier, a cloud copy or a backup file.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:strawmoneybook2/app/identity.dart';
import 'package:strawmoneybook2/core/sync_timing.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  final config = {
    for (final m in RegExp(r'^(\w+) = (.+)$', multiLine: true).allMatches(_read('ios/Flutter/AppIdentity.xcconfig')))
      m[1]!: m[2]!.trim(),
  };

  test('the Dart and native halves choose the same app', () {
    final identity = AppIdentity.current;
    final suffix = identity.test ? '.test' : '';
    expect(config['SMB_BUNDLE_ID'], 'com.strawcoding.strawmoneybook2$suffix');
    expect(config['SMB_ICLOUD_CONTAINER'], 'iCloud.com.strawcoding.strawmoneybook2$suffix');
    expect(config['SMB_URL_SCHEME'], identity.urlScheme);
    expect(_read('ios/Runner/Info.plist'), contains('<key>${config['SMB_ICLOUD_CONTAINER']}</key>'));
    for (final file in ['ios/Flutter/Debug.xcconfig', 'ios/Flutter/Release.xcconfig']) {
      expect(_read(file), contains('#include "AppIdentity.xcconfig"'));
    }
  });

  test('no iOS file names the shipping identifiers on its own', () {
    for (final file in [
      'ios/Runner/Runner.entitlements',
      'ios/Widget/Widget.entitlements',
      'ios/Widget/SMBWidget.swift',
      'ios/Widget/Info.plist',
    ]) {
      final text = _read(file);
      expect(text, isNot(contains('A6W46KPS62')), reason: file);
      expect(text, isNot(contains('iCloud.com.strawcoding')), reason: file);
      expect(text, isNot(contains(r'$(AppIdentifierPrefix)com.')), reason: file);
      expect(text, isNot(contains('"strawmb2://')), reason: file);
    }
    final native = _read('ios/Runner/Native.swift');
    expect(native, isNot(contains('"iCloud.com.')));
    expect(native, isNot(contains('A6W46KPS62')));
    expect(
      _read('ios/Runner.xcodeproj/project.pbxproj'),
      isNot(contains('PRODUCT_BUNDLE_IDENTIFIER = com.strawcoding.strawmoneybook2;')),
    );
  });

  test('a folder shared with the shipping app is left alone', () {
    addTearDown(() => BackupFiles.prefix = AppIdentity.shipping.backupPrefix);
    const theirs = ['StrawMB-2026-12-01-000000.json', 'StrawMB-latest.json'];
    const ours = ['StrawMBTest-2026-12-02-000000.json', 'StrawMBTest-2026-12-03-000000.json'];
    BackupFiles.prefix = AppIdentity.testApp.backupPrefix;
    expect(BackupFiles.sorted([...theirs, ...ours]), ours.reversed);
    expect(BackupFiles.expired([...theirs, ...ours], 1), [ours.first]);
    expect(BackupFiles.name('x'), 'StrawMBTest-x.json');
    BackupFiles.prefix = AppIdentity.shipping.backupPrefix;
    expect(BackupFiles.sorted([...theirs, ...ours]), theirs);
  });
}
