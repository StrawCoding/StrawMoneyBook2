/// Settings and everything that talks to the device.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../core/ledger_book.dart';
import '../core/membership.dart';
import 'app_log.dart';
import '../core/sync_timing.dart';
import 'identity.dart';
import 'backup.dart';
import 'cloud_sync.dart';
import 'format.dart';
import 'keychain.dart';
import 'l10n.dart';
import 'pending.dart';
import 'rate_sync.dart';
import 'store.dart';
import 'sync/auto_sync.dart';
import 'sync/center.dart';
import 'sync/web.dart';
import 'theme.dart';

/// Preferences kept outside the ledger (same keys as the SwiftUI app where they existed).
class Settings extends ChangeNotifier {
  Settings(this.prefs) {
    _applyLanguage();
  }
  final SharedPreferences prefs;

  String string(String key, [String fallback = '']) => prefs.getString(key) ?? fallback;
  bool flag(String key, [bool fallback = false]) => prefs.getBool(key) ?? fallback;
  int integer(String key, [int fallback = 0]) => prefs.getInt(key) ?? fallback;

  /// Numbers the SwiftUI app may have stored as a double or an integer.
  double number(String key, [double fallback = 0]) => (prefs.get(key) as num?)?.toDouble() ?? fallback;

  void set(String key, Object? value) {
    switch (value) {
      case null:
        prefs.remove(key);
      case final String v:
        prefs.setString(key, v);
      case final bool v:
        prefs.setBool(key, v);
      case final int v:
        prefs.setInt(key, v);
      case final double v:
        prefs.setDouble(key, v);
      case final List<String> v:
        prefs.setStringList(key, v);
    }
    notifyListeners();
  }

  String get themeId => string('theme', SmbTheme.defaultId);
  ThemeCustom get themeCustom => ThemeCustom.decode(string('theme.custom'));
  SmbTheme get theme => SmbTheme.resolve(themeId, themeCustom);

  AppLanguage get language =>
      AppLanguage.values.where((l) => l.name == string('language')).firstOrNull ?? AppLanguage.system;
  set language(AppLanguage value) {
    set('language', value.name);
    _applyLanguage();
    notifyListeners();
  }

  void _applyLanguage() => AppLanguage.chosen = language;
}

/// The Swift side of the app: StoreKit, CloudKit, iCloud Drive and the widget.
class NativeBridge {
  static const _channel = MethodChannel('com.strawcoding.strawmoneybook2/native');

  /// Only iOS has the Swift side.
  bool get available => !kIsWeb && Platform.isIOS;

  /// Throws [CoreError] with the native message on failure.
  Future<R?> call<R>(String method, [Object? arguments]) async {
    if (!available) throw CoreError(T('這個功能只在 iPhone 上提供'));
    try {
      return await _channel.invokeMethod<R>(method, arguments);
    } on PlatformException catch (e) {
      throw CoreError(e.message ?? e.code);
    } on MissingPluginException {
      throw CoreError(T('這個功能只在 iPhone 上提供'));
    }
  }

  void onCall(Future<Object?> Function(MethodCall call) handler) => _channel.setMethodCallHandler(handler);
}

enum Plan { monthly, lifetime }

class StoreProduct {
  const StoreProduct(this.id, this.price);
  final String id, price;
}

/// App Store membership (StoreKit 2, on the Swift side).
class MembershipService extends ChangeNotifier {
  MembershipService(this.settings, this.native) {
    // Cached so limits are right before StoreKit answers.
    isMember = settings.flag('membership.member');
    plan = Plan.values.where((p) => p.name == settings.string('membership.plan')).firstOrNull;
    if (AppIdentity.current.membershipUnlocked) {
      isMember = true;
      plan = Plan.lifetime;
    }
  }
  final Settings settings;
  final NativeBridge native;

  static const monthlyId = 'com.strawcoding.strawmoneybook2.monthly';
  static const lifetimeId = 'com.strawcoding.strawmoneybook2.lifetime';

  bool isMember = false;
  Plan? plan;
  List<StoreProduct> products = [];
  bool trialEligible = false;
  bool busy = false;
  String? message;

  StoreProduct? product(String id) => products.where((p) => p.id == id).firstOrNull;

  void _apply(Map<Object?, Object?>? entitlement) {
    plan = Plan.values.where((p) => p.name == entitlement?['plan']).firstOrNull;
    isMember = plan != null;
    settings.set('membership.member', isMember);
    settings.set('membership.plan', plan?.name);
    notifyListeners();
  }

  /// Whether the App Store has anything to say about this app.
  bool get _sold => native.available && !AppIdentity.current.membershipUnlocked;

  Future<void> refresh() async {
    if (!_sold) return;
    try {
      _apply(await native.call<Map<Object?, Object?>>('store.entitlement'));
    } on CoreError catch (e) {
      AppLog.write('會員狀態：${e.message}');
    }
  }

  Future<void> loadProducts() async {
    if (!_sold) return;
    try {
      final result = await native.call<Map<Object?, Object?>>('store.products', [monthlyId, lifetimeId]);
      products = [
        for (final p in (result?['products'] as List? ?? const []))
          StoreProduct((p as Map)['id'] as String, p['price'] as String),
      ];
      trialEligible = result?['trialEligible'] == true;
      message = products.isEmpty ? T('目前讀不到商店價格，請稍後再試') : null;
    } on CoreError {
      message = T('目前無法連線 App Store，請稍後再試');
    }
    notifyListeners();
  }

  Future<void> _run(Future<void> Function() body) async {
    if (busy) return;
    busy = true;
    message = null;
    notifyListeners();
    try {
      await body();
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> buy(String id) => _run(() async {
    final wasMonthly = plan == Plan.monthly;
    try {
      final outcome = await native.call<String>('store.buy', id);
      if (outcome == 'success') {
        await refresh();
        message = id == lifetimeId ? T('已開通永久會員') : T('已開通 1 個月會員');
        // Buying once does not stop a subscription that is already running.
        if (id == lifetimeId && wasMonthly) message = T('已開通永久會員。月訂閱仍會續訂，請到「管理訂閱」取消。');
      } else {
        message = switch (outcome) {
          'cancelled' => T('你已取消購買'),
          'pending' => T('購買等待核准中'),
          _ => T('訂閱失敗'),
        };
      }
    } on CoreError catch (e) {
      message = T('訂閱失敗：{0}', [L(e.message)]);
    }
  });

  Future<void> restore() => _run(() async {
    try {
      await native.call<void>('store.restore');
      await refresh();
      message = isMember ? T('已完成恢復購買') : T('找不到可恢復的購買');
    } on CoreError {
      message = T('恢復購買失敗');
    }
  });

  Future<void> redeemCode() async {
    try {
      await native.call<void>('store.redeem');
    } on CoreError catch (e) {
      message = L(e.message);
      notifyListeners();
    }
  }

  int _aiUsed(String today) => settings.string('ai.day') == today ? settings.integer('ai.used') : 0;

  bool canUseAI(String today) => isMember || _aiUsed(today) < MembershipFeature.aiBookkeeping.freeLimit;

  /// Called once something was recognised; text with nothing in it costs no use.
  void countAI(String today) {
    if (isMember) return;
    final used = _aiUsed(today);
    settings.set('ai.day', today);
    settings.set('ai.used', used + 1);
  }
}

typedef CardDue = ({String id, String name, CivilDate due, String amount});

/// 記帳提醒與信用卡繳款提醒（本機通知）。
class Reminders {
  Reminders(this.settings);
  final Settings settings;
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;

  Future<void> _init() => _ready ??= () async {
    tz_data.initializeTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestSoundPermission: false,
          requestBadgePermission: false,
        ),
      ),
    );
  }();

  Future<bool> requestPermission() async {
    await _init();
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) return await ios.requestPermissions(alert: true, sound: true) ?? false;
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? false;
  }

  /// A notice right away; asks for permission the first time.
  Future<void> show(String title, String body) async {
    try {
      if (!await requestPermission()) return;
      await _plugin.show(
        id: 100000,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails('reminders', 'StrawMB'),
          iOS: DarwinNotificationDetails(),
        ),
      );
    } catch (e) {
      AppLog.write('通知失敗：$e');
    }
  }

  /// Replaces all pending reminders with what the current settings and data ask for.
  Future<void> refresh(List<CardDue> dues) async {
    final daily = settings.flag('reminder.daily'), card = settings.flag('reminder.card');
    try {
      await _init();
      // Delivered notices stay: the sync result must not vanish on the next refresh.
      await _plugin.cancelAllPendingNotifications();
      if (!daily && !card) return;
      var id = 0;
      final now = DateTime.now();
      // Instants are given in UTC, so no time zone database name is needed; refreshed on every launch.
      Future<void> add(String body, DateTime when, {bool repeats = false}) => _plugin.zonedSchedule(
        id: id++,
        title: 'StrawMB',
        body: body,
        scheduledDate: tz.TZDateTime.from(when, tz.UTC),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails('reminders', 'StrawMB'),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: repeats ? DateTimeComponents.time : null,
      );
      if (daily) {
        var when = DateTime(
          now.year,
          now.month,
          now.day,
          settings.integer('reminder.hour', 21),
          settings.integer('reminder.minute'),
        );
        if (!when.isAfter(now)) when = DateTime(when.year, when.month, when.day + 1, when.hour, when.minute);
        await add(T('記得記下今天的收支'), when, repeats: true);
      }
      if (card) {
        for (final c in dues) {
          final due = DateTime(c.due.year, c.due.month, c.due.day, 9);
          final before = DateTime(c.due.year, c.due.month, c.due.day - 1, 9);
          if (before.isAfter(now)) await add(T('{0} 明天繳款，尚未繳清 {1}', [c.name, c.amount]), before);
          if (due.isAfter(now)) await add(T('{0} 今天繳款，尚未繳清 {1}', [c.name, c.amount]), due);
        }
      }
    } catch (e) {
      AppLog.write('提醒設定失敗：$e');
    }
  }
}

class AppLock extends ChangeNotifier {
  AppLock(this.settings) : locked = settings.flag('lock.enabled');
  final Settings settings;
  bool locked;
  bool _asking = false;

  void lockIfEnabled() {
    if (!settings.flag('lock.enabled') || _asking) return;
    locked = true;
    notifyListeners();
  }

  Future<void> unlock() async {
    if (!locked || _asking) return;
    _asking = true;
    try {
      final auth = LocalAuthentication();
      // Without a device passcode there is nothing to verify against; do not lock the user out.
      if (!await auth.isDeviceSupported() || await auth.authenticate(localizedReason: T('解鎖 StrawMB'))) {
        locked = false;
      }
    } on LocalAuthException catch (e) {
      if (e.code == LocalAuthExceptionCode.noCredentialsSet) locked = false;
    } catch (e) {
      AppLog.write('解鎖失敗：$e');
    } finally {
      _asking = false;
      notifyListeners();
    }
  }
}

class Services {
  Services(this.settings, this.directory, [NativeBridge? bridge]) : native = bridge ?? NativeBridge() {
    BackupFiles.prefix = AppIdentity.current.backupPrefix;
    auditScheme = AppIdentity.current.urlScheme;
    membership = MembershipService(settings, native);
    reminders = Reminders(settings);
    lock = AppLock(settings);
    keychain = Keychain(native);
    backups = BackupService(settings, native, keychain);
    pending = PendingInbox('${File(directory).parent.path}/pending.json');
    sync = SyncCenter(File(directory).parent.path, native, keychain, settings, pending);
    background = BackgroundSync(sync, reminders.show);
    cloud = CloudSync(directory, settings, native, isMember: () => membership.isMember);
  }
  final Settings settings;
  final String directory;
  final NativeBridge native;
  late final MembershipService membership;
  late final Reminders reminders;
  late final AppLock lock;
  late final Keychain keychain;
  late final BackupService backups;
  late final CloudSync cloud;
  late final PendingInbox pending;
  late final SyncCenter sync;
  late final BackgroundSync background;

  /// Before the services are made: what the membership rule needs to know about this install.
  static Future<void> identify(NativeBridge native) async {
    try {
      if (native.available) AppIdentity.bundleId = await native.call<String>('app.bundleId') ?? '';
    } on CoreError catch (e) {
      AppLog.write('讀不到 bundle id：${e.message}');
    }
  }

  /// Once, after the store exists.
  void attach(BookStore store) {
    // A share accepted before buying shows up as soon as the membership starts.
    var member = membership.isMember;
    membership.addListener(() {
      if (member == membership.isMember) return;
      member = membership.isMember;
      if (member) cloud.sync(store);
    });
    store.willReplace = cloud.disableAll;
    store.didReplace = (ledgers) {
      cloud.forget(ledgers);
      sync.forgetProgress();
    };
    if (native.available) {
      native.onCall((call) async {
        if (call.method == 'cloud.shareAccepted') {
          await membership.refresh();
          await cloud.accepted(store);
        }
        if (call.method == 'cloud.shareFailed') store.report(T('加入共享帳本失敗：{0}', ['${call.arguments}']));
        if (call.method == 'store.changed') await membership.refresh();
        return null;
      });
    }
  }

  /// A moment after the data last changed.
  Future<void> afterChange(BookStore store) async {
    await updateWidget(store.book, store.activeLedgerId, store.today);
    await reminders.refresh(cardDues(store.book, store.today));
    await cloud.sync(store);
    await backups.runDue(store, changed: true);
  }

  /// On launch and on returning to the app. Each step reports its own failures.
  Future<void> onActive(BookStore store) async {
    await membership.refresh();
    await updateWidget(store.book, store.activeLedgerId, store.today);
    await reminders.refresh(cardDues(store.book, store.today));
    final rateError = await syncRates(store, settings);
    if (rateError != null) AppLog.write('匯率同步：$rateError');
    await cloud.sync(store);
    await backups.runDue(store);
    await sync.consent.upload();
    await startBackground(store);
  }

  /// Not behind the lock screen or the introduction.
  Future<void> startBackground(BookStore store) async {
    if (lock.locked || settings.flag('intro.pending')) return;
    await background.start(store, isMember: membership.isMember);
  }

  /// Removes everything this app keeps on the phone. Cloud backups and synced copies are left alone.
  Future<void> eraseAll(BookStore store) async {
    // Sync stops first, so the empty book is never read as deletions.
    cloud.disableAll();
    cloud.forget(const {});
    background.cancel();
    // Each on its own, so that one failure does not leave the rest behind.
    Future<void> step(String what, Future<void> Function() body) async {
      try {
        await body();
      } catch (e) {
        AppLog.write('清除$what：$e');
      }
    }

    await step('帳密', sync.vault.deleteAll);
    await step('Google 授權', () => backups.google.signOut().timeout(const Duration(seconds: 10)));
    await step('鑰匙圈', keychain.deleteAll);
    await step('網頁資料', PortalWeb.wipe);
    await step('匯出暫存檔', () async {
      final temporary = await getTemporaryDirectory();
      for (final file in temporary.listSync().whereType<File>()) {
        file.deleteSync();
      }
    });
    pending.clear();
    sync.state.removeWhere((_) => true);
    sync.consent.record = null;
    await settings.prefs.clear();
    // Old settings, the old log and the widget's figures, which only the Swift side can reach.
    if (native.available) await step('舊資料', () => native.call<void>('legacy.erase'));
    await reminders.refresh(const []);
    AppLog.clear();
    store.reset();
    settings.language = AppLanguage.system;
  }

  /// Hands today's figures to the home screen widget.
  Future<void> updateWidget(LedgerBook book, String ledgerId, CivilDate today) async {
    final ledger = book.ledger(ledgerId);
    if (!native.available || ledger == null) return;
    final payDay = ledger.payDay;
    final metrics = book.dailyBudget(ledgerId, LedgerBook.periodKeyFor(today, payDay), today);
    int spent(HomeFilterMode mode) => book.summary(ledgerId, HomeFeed.range(mode, today, payDay)).expenseMinor;
    try {
      await native.call<void>('widget.save', {
        'day': '$today',
        'todayExpenseMinor': spent(HomeFilterMode.day),
        'periodExpenseMinor': spent(HomeFilterMode.month),
        if (metrics.plannedMinor > 0) 'remainMinor': metrics.remainMinor,
        'todayLabel': T('今日支出'),
        'periodLabel': T('本期支出'),
        'remainLabel': T('今日可花'),
        'addLabel': T('記一筆'),
      });
    } on CoreError catch (e) {
      AppLog.write('小工具：${e.message}');
    }
  }

  /// Every ledger: a refresh replaces all reminders, whichever ledger is open.
  List<CardDue> cardDues(LedgerBook book, CivilDate today) => [
    for (final ledger in book.ledgers)
      for (final a in book.accountsOf(ledger.id))
        if (a.accountKind == AccountKind.credit && a.archived != true && a.deleted != true)
          if (book.cardStatus(a.id, today) case final status?)
            if (status.remainingMinor > 0 && status.dueDay != null)
              (id: a.id, name: a.name, due: status.dueDay!, amount: MoneyFormat.text(status.remainingMinor)),
  ];
}
