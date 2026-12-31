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

  /// The App Store sells nothing to the test app, so member features are simply open there. Only
  /// under a `.test` bundle id: a build that ships under another one never gives them away.
  bool get membershipUnlocked => test && bundleId.endsWith('.test');

  /// The test app has no Google client of its own, and the shipping app's would reach its backups.
  bool get googleDrive => !test;
}
