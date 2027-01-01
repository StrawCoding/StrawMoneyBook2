/// The app shell: theme, language, lifecycle, lock and first-run steps.
library;

import 'dart:async';

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalCupertinoLocalizations, GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../app/services.dart';
import '../app/store.dart';
import 'scope.dart';
import 'screens/audit.dart';
import 'screens/entry.dart';
import 'screens/onboarding.dart';
import 'screens/root.dart';
import 'widgets/kit.dart';

class SmbApp extends StatefulWidget {
  const SmbApp({super.key, required this.services, required this.store, this.links});
  final Services services;
  final BookStore store;
  final Stream<Uri>? links;

  @override
  State<SmbApp> createState() => _SmbAppState();
}

class _SmbAppState extends State<SmbApp> with WidgetsBindingObserver {
  final _navigator = GlobalKey<NavigatorState>();
  Timer? _afterChange, _midnight;
  StreamSubscription<Uri>? _links;
  Uri? _pendingLink;
  bool _showingMessage = false;

  /// Hides the figures from the app switcher when the app lock is on. iOS takes its picture after
  /// Flutter has stopped drawing, so this has to happen as soon as the app is no longer in front.
  bool _hidden = false;

  Services get services => widget.services;
  BookStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    store.addListener(_showMessages);
    store.onSaved.add(_changed);
    services.lock.addListener(_onUnlock);
    _links = widget.links?.listen((uri) {
      _pendingLink = uri;
      _openLink();
    });
    _midnight = Timer.periodic(const Duration(minutes: 1), (_) {
      final now = DateTime.now();
      if (now.hour == 0 && now.minute == 0) store.refreshToday();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _becameActive();
      _showMessages();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    store.removeListener(_showMessages);
    store.onSaved.remove(_changed);
    services.lock.removeListener(_onUnlock);
    _links?.cancel();
    _afterChange?.cancel();
    _midnight?.cancel();
    super.dispose();
  }

  /// Follow-up work waits until the book has been quiet for a moment.
  void _changed() {
    _afterChange?.cancel();
    _afterChange = Timer(const Duration(seconds: 5), () {
      if (store.needsSetup) return;
      unawaited(services.afterChange(store));
    });
  }

  void _becameActive() {
    store.refreshToday();
    if (store.loadFailure != null) return;
    unawaited(services.lock.unlock());
    unawaited(services.membership.refresh());
    if (store.needsSetup) return;
    unawaited(services.onActive(store));
    unawaited(services.updateWidget(store.book, store.activeLedgerId, store.today));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final hide = state != AppLifecycleState.resumed && services.settings.flag('lock.enabled');
    if (hide != _hidden) setState(() => _hidden = hide);
    if (state == AppLifecycleState.resumed) {
      _becameActive();
    } else if (state == AppLifecycleState.paused) {
      // A half-done sign-in must not be picked up hours later.
      services.background.cancel();
      if (store.loadFailure == null && !store.needsSetup) {
        unawaited(services.updateWidget(store.book, store.activeLedgerId, store.today));
        unawaited(services.reminders.refresh(services.cardDues(store.book, store.today)));
      }
      services.lock.lockIfEnabled();
      if (services.lock.locked) unawaited(closeSystemPopups());
    }
  }

  @override
  void didChangePlatformBrightness() => setState(() {});

  void _onUnlock() {
    if (services.lock.locked) return;
    if (!store.needsSetup && store.loadFailure == null) unawaited(services.startBackground(store));
    _openLink();
  }

  void _openLink() {
    final uri = _pendingLink;
    final navigator = _navigator.currentState;
    if (uri == null || navigator == null || services.lock.locked || store.needsSetup || store.loadFailure != null) {
      return;
    }
    _pendingLink = null;
    if (uri.host == 'add') {
      navigator.popUntil((r) => r.isFirst);
      homeRequests.value++;
      navigator.push(SheetRoute<void>((_) => const EntryScreen()));
    } else if (uri.host == 'audit') {
      if (navigator.canPop()) {
        store.report(T('請先關閉目前的畫面，再點一次連結，或到「功能 → AI 查帳」貼上。'));
      } else {
        navigator.push(SheetRoute<void>((_) => AuditReviewScreen('$uri')));
      }
    }
  }

  /// Errors and notices nobody showed inline become a dialog.
  void _showMessages() {
    if (store.lastError == null && store.notice == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final context = _navigator.currentContext;
      if (context == null || _showingMessage) return;
      final error = store.lastError, notice = store.notice;
      if (error == null && notice == null) return;
      _showingMessage = true;
      store.lastError = null;
      store.notice = null;
      await alert(context, error != null ? T('錯誤') : notice!, error);
      _showingMessage = false;
      _showMessages();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  Widget build(BuildContext context) => AppScope(
    services: services,
    store: store,
    child: ListenableBuilder(
      listenable: services.settings,
      builder: (context, _) {
        final theme = services.settings.theme;
        final scale = services.settings.themeCustom.textScale;
        return MaterialApp(
          // A new language rebuilds every screen.
          key: ValueKey(services.settings.language),
          navigatorKey: _navigator,
          title: 'StrawMB',
          debugShowCheckedModeBanner: false,
          theme: theme.data,
          locale: AppLanguage.locale,
          supportedLocales: [AppLanguage.locale],
          localizationsDelegates: const [
            ...GlobalMaterialLocalizations.delegates,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, child) {
            final media = MediaQuery.of(context);
            // No `AppBar` here to set it: the clock and battery follow the theme, not the phone.
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: theme.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
              child: SmbThemeScope(
                theme: theme,
                child: MediaQuery(
                  data: scale == null ? media : media.copyWith(textScaler: TextScaler.linear(scale)),
                  child: ListenableBuilder(
                    listenable: services.lock,
                    builder: (context, _) => Stack(
                      children: [
                        // The website of a background sync, hidden behind the app so that it keeps running.
                        ListenableBuilder(
                          listenable: services.background,
                          builder: (context, _) => switch (services.background.web) {
                            null => const SizedBox.shrink(),
                            final web => Positioned.fill(
                              child: IgnorePointer(
                                child: ExcludeSemantics(child: WebViewWidget(controller: web.controller)),
                              ),
                            ),
                          },
                        ),
                        // Kept in the tree while locked so that a half-written entry survives.
                        ColoredBox(
                          color: theme.data.scaffoldBackgroundColor,
                          child: ExcludeSemantics(excluding: services.lock.locked, child: child!),
                        ),
                        if (services.lock.locked) const Positioned.fill(child: _LockScreen()),
                        if (_hidden && !services.lock.locked)
                          Positioned.fill(child: ColoredBox(color: theme.data.scaffoldBackgroundColor)),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
          home: const _Home(),
        );
      },
    ),
  );
}

class _Home extends StatefulWidget {
  const _Home();

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  @override
  Widget build(BuildContext context) {
    final store = context.store;
    if (store.loadFailure != null) return _LoadFailure(store.loadFailure!);
    if (store.needsSetup) return const WelcomeScreen();
    return ListenableBuilder(
      listenable: context.services.settings,
      builder: (context, _) =>
          context.services.settings.flag('intro.pending') ? const IntroScreen() : const RootScreen(),
    );
  }
}

class _LoadFailure extends StatelessWidget {
  const _LoadFailure(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            spacing: 12,
            children: [
              Text(
                T('無法開啟帳本'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              ),
              Text(message, textAlign: TextAlign.center),
              Text(
                T('原始帳本檔沒有被修改。請先不要刪除 App，更新版本後再試一次。'),
                textAlign: TextAlign.center,
                style: TextStyle(color: context.smb.muted),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _LockScreen extends StatelessWidget {
  const _LockScreen();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.smb.bg,
    child: Material(
      type: MaterialType.transparency,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            Icon(CupertinoIcons.lock_fill, size: 34, color: context.smb.text),
            TextLink(T('解鎖'), onTap: context.services.lock.unlock),
          ],
        ),
      ),
    ),
  );
}
