/// Whether this is the separate test app or the shipping one. The native half of the same choice is
/// `ios/Flutter/AppIdentity.xcconfig`; a test keeps the two in step.
library;

class AppIdentity {
  const AppIdentity._({required this.test, required this.urlScheme, required this.backupPrefix});

  /// Installs beside the shipping app and never touches its data or cloud copies.
  static const testApp = AppIdentity._(test: true, urlScheme: 'strawmb2test', backupPrefix: 'StrawMBTest-');
  static const shipping = AppIdentity._(test: false, urlScheme: 'strawmb2', backupPrefix: 'StrawMB-');

  /// Change this line (and the xcconfig) to ship as the real app.
  static AppIdentity current = testApp;

  final bool test;
  final String urlScheme;

  /// Backup files are only listed, replaced and deleted under this prefix, so that a folder shared
  /// with the shipping app is safe.
  final String backupPrefix;

  /// The bundle id the app really runs under, asked from iOS at launch; "" when unknown.
  static String bundleId = '';

  /// The test app's bundle id, as built or as an installer renames it: xtool puts `XTL-<team>.`
  /// in front, sideloading tools append `.<10-character Team ID>`.
  static final _testBundle = RegExp(r'^(XTL-[0-9A-Z]+\.)?com\.strawcoding\.strawmoneybook2\.test(\.[A-Z0-9]{10})?$');

  /// The App Store sells nothing to the test app, so member features are simply open there. Only
  /// under its own bundle id: a build that ships under another one never gives them away.
  bool get membershipUnlocked => test && _testBundle.hasMatch(bundleId);

  /// The test app has no Google client of its own, and the shipping app's would reach its backups.
  bool get googleDrive => !test;
}
