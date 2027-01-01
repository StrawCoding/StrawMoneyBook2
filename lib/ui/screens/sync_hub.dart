/// 同步與匯入: what waits for confirmation, each source, and the settings.
library;

import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../app/sync/bank.dart';
import '../../app/sync/custom_bank.dart';
import '../../app/sync/invoice.dart';
import '../../app/sync/transit.dart';
import '../../app/sync/web.dart';
import '../../core/ledger_book.dart';
import '../scope.dart';
import '../widgets/kit.dart';
import '../widgets/report.dart';
import 'membership.dart';
import 'pending.dart';
import 'sync_forms.dart';

class SyncHubScreen extends StatefulWidget {
  const SyncHubScreen({super.key});

  @override
  State<SyncHubScreen> createState() => _SyncHubScreenState();
}

class _SyncHubScreenState extends State<SyncHubScreen> {
  Future<void> _open(Widget page) async {
    await context.push(page);
    if (mounted) setState(() {});
  }

  Future<void> _addBank() async {
    final added = await context.push<bool>(const AddBankForm(), dialog: true);
    if (added == true && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final sync = context.services.sync;
    Widget row(String title, String icon, Widget page, {String? value}) =>
        LinkRow(value: value, onTap: () => _open(page), child: FaLabel(title, icon));
    return ListenableBuilder(
      listenable: sync.pending,
      builder: (context, _) => SmbPage(
        title: T('同步與匯入'),
        children: [
          SmbSection(
            children: [
              row(T('待匯入清單'), 'fa-receipt', const PendingScreen(), value: '${sync.pending.items.count}'),
              row(T('匯入紀錄'), 'fa-clock-rotate-left', const ImportLogScreen()),
            ],
          ),
          SmbSection(
            title: T('銀行'),
            children: [
              row(T('華南銀行'), 'fa-building-columns', const BankScreen()),
              for (final bank in sync.state.customBanks)
                SwipeActions(
                  key: ValueKey(bank.id),
                  actions: [(T('刪除'), () => _removeBank(bank), destructive: true)],
                  child: row(bank.name, 'fa-building-columns', CustomBankScreen(bank)),
                ),
              ButtonRow(T('新增銀行'), onPressed: _addBank),
            ],
          ),
          SmbSection(title: T('發票'), children: [row(T('電子發票'), 'fa-receipt', const InvoiceScreen())]),
          SmbSection(
            title: T('電子票證'),
            children: [for (final card in TransitCard.values) row(card.title, 'fa-credit-card', TransitScreen(card))],
          ),
          SmbSection(children: [row(T('自動登入與同步設定'), 'fa-gear', const AutomationScreen())]),
        ],
      ),
    );
  }

  Future<void> _removeBank(CustomBank bank) async {
    final sync = context.services.sync;
    await sync.vault.delete('bank-${bank.id}');
    sync.state.customBanks = [
      for (final b in sync.state.customBanks)
        if (b.id != bank.id) b,
    ];
    sync.state.set('bank.custom.${bank.id}', null);
    if (mounted) setState(() {});
  }
}

class AddBankForm extends StatefulWidget {
  const AddBankForm({super.key});

  @override
  State<AddBankForm> createState() => _AddBankFormState();
}

class _AddBankFormState extends State<AddBankForm> {
  final _name = TextEditingController(), _url = TextEditingController(text: 'https://');

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: T('新增銀行'),
    onSave: () {
      final state = context.services.sync.state;
      final bank = CustomBank(id: newId(), name: _name.text.trim(), url: _url.text.trim(), steps: []);
      if (bank.name.isEmpty) return T('請輸入銀行名稱');
      if (bank.domain == null) return T('請輸入以 https:// 開頭的網路銀行網址');
      state.customBanks = [...state.customBanks, bank];
      return null;
    },
    builder: (context) => [
      Field(T('銀行名稱'), _name),
      Field(T('網路銀行登入網址'), _url, url: true),
      Text(T('請確認是銀行的官方網址。帳密只會填入這個網域的頁面。'), style: TextStyle(color: context.smb.muted, fontSize: 13)),
    ],
  );
}

/// Members who signed the terms see [child]; everyone else is told what is missing.
class SyncGate extends StatefulWidget {
  const SyncGate({super.key, required this.title, required this.locked, required this.builder});
  final String title, locked;

  /// Is given what to call when the agreement has been taken back.
  final Widget Function(BuildContext context, VoidCallback revoked) builder;

  @override
  State<SyncGate> createState() => _SyncGateState();
}

class _SyncGateState extends State<SyncGate> {
  @override
  Widget build(BuildContext context) {
    final services = context.services;
    return ListenableBuilder(
      listenable: services.membership,
      builder: (context, _) {
        if (!services.membership.isMember) {
          return Scaffold(
            appBar: SmbNavBar(title: widget.title),
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  Text(widget.locked),
                  TextLink(T('會員權益'), onTap: () => context.push(const MembershipScreen())),
                ],
              ),
            ),
          );
        }
        if (!services.sync.consent.signed) {
          return Scaffold(
            appBar: SmbNavBar(title: widget.title),
            body: SafeArea(top: false, bottom: false, child: ConsentView(done: () => setState(() {}))),
          );
        }
        return widget.builder(context, () {
          if (mounted) setState(() {});
        });
      },
    );
  }
}

/// Ticks a portal every 1.5 seconds while its screen is up, keeps background sync away, and asks the
/// one-time question about guessing categories.
mixin PortalHost<W extends StatefulWidget> on State<W> {
  Timer? _timer;
  var _hosting = false;
  late final void Function() _release;

  String get holdName;

  /// Whether this source guesses categories, and so asks about it once.
  bool get asksLearning => false;
  Future<void> tick();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hosting) return;
    _hosting = true;
    final background = context.services.background;
    background.hold(holdName);
    _release = () => background.release(holdName);
    _timer = Timer.periodic(const Duration(milliseconds: 1500), (_) => tick());
    WidgetsBinding.instance.addPostFrameCallback((_) => _askLearning());
  }

  Future<void> _askLearning() async {
    if (!mounted || !asksLearning) return;
    final settings = context.services.settings;
    if (settings.flag('auto.learn.asked', false)) return;
    settings.set('auto.learn.asked', true);
    final on = await ask(
      context,
      T('自動判斷分類'),
      message: T('先用內建的預訓練模型猜分類，之後依您自己的記帳習慣訓練。只在本機運算，資料不上傳。可隨時在「自動登入與同步設定」更改。'),
      action: T('開啟'),
      cancel: T('不使用'),
    );
    settings.set('auto.learn', on);
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (_hosting) _release();
    super.dispose();
  }
}

/// The website, always laid out so that its scripts keep running, with [cover] over it.
class PortalStack extends StatelessWidget {
  const PortalStack(this.web, {super.key, this.cover});
  final PortalWeb web;
  final Widget? cover;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ExcludeSemantics(
        excluding: cover != null,
        child: WebViewWidget(controller: web.controller),
      ),
      if (cover != null) ColoredBox(color: Theme.of(context).scaffoldBackgroundColor, child: cover),
    ],
  );
}

/// What covers the website while it works by itself: the picture code, the state and the way out.
class PortalCover extends StatelessWidget {
  const PortalCover({
    super.key,
    required this.status,
    required this.finished,
    required this.hasLogin,
    required this.setUpLogin,
    required this.reload,
    required this.start,
    required this.earliest,
    required this.setStart,
    required this.needsStart,
    required this.confirmStart,
    this.captcha,
    this.submit,
  });
  final String status;
  final String? captcha;
  final bool finished, hasLogin, needsStart;
  final VoidCallback setUpLogin, reload, confirmStart;
  final ValueChanged<String>? submit;
  final DateTime start, earliest;
  final ValueChanged<DateTime> setStart;

  @override
  Widget build(BuildContext context) {
    final waiting = context.services.sync.pending.items.count;
    final theme = context.smb;
    final small = TextStyle(color: theme.muted, fontSize: 13);
    final startRow = StartDateRow(start: start, earliest: earliest, onChanged: setStart);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          spacing: 16,
          children: [
            if (!hasLogin && !needsStart) ...[
              Text(T('先儲存帳密，之後只需要輸入驗證碼。'), textAlign: TextAlign.center),
              PrimaryButton(T('自動登入設定'), onPressed: setUpLogin),
            ] else if (needsStart) ...[
              Text(T('從哪一天開始查詢？'), style: const TextStyle(fontWeight: FontWeight.w600)),
              startRow,
              PrimaryButton(T('開始同步'), onPressed: confirmStart),
              Text(T('之後預設從上次同步的時間接著查，也可以再改。'), textAlign: TextAlign.center, style: small),
            ] else if (captcha != null) ...[
              startRow,
              CodeEntry(picture: captcha!, submit: submit ?? (_) {}, label: T('登入並同步')),
              Text(T('登入失敗時會換一張驗證碼。'), textAlign: TextAlign.center, style: small),
            ] else ...[
              startRow,
              if (finished) ...[
                Icon(CupertinoIcons.checkmark_circle_fill, size: 34, color: theme.ok),
                if (waiting > 0) TextLink(T('確認待匯入（{0}）', [waiting]), onTap: () => context.push(const PendingScreen())),
                TextLink(T('匯入紀錄'), onTap: () => context.push(const ImportLogScreen())),
              ] else
                const SmbSpinner(),
              Text(
                status,
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.muted),
              ),
            ],
            if (hasLogin) TextLink(T('重新連線'), size: 13, onTap: reload),
            const Divider(),
            const _SettingsLink(),
          ],
        ),
      ),
    );
  }
}

class _SettingsLink extends StatelessWidget {
  const _SettingsLink();

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: () => context.push(const AutomationScreen()),
      child: FaLabel(T('自動登入與同步設定'), 'fa-gear', color: context.smb.primary),
    ),
  );
}

class StartDateRow extends StatelessWidget {
  const StartDateRow({super.key, required this.start, required this.earliest, required this.onChanged});
  final DateTime start, earliest;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 280),
    child: Row(
      children: [
        Expanded(child: Text(T('起始日期'))),
        DateChip(
          DateChip.day(context, CivilDate.fromDateTime(start)),
          onTap: (chip) async {
            void apply(CivilDate day) => onChanged(day.toDateTime());
            final day = await pickDay(
              chip,
              CivilDate.fromDateTime(start),
              first: earliest,
              last: DateTime.now(),
              onChanged: apply,
            );
            if (day != null) apply(day);
          },
        ),
      ],
    ),
  );
}

Widget _status(BuildContext context, String text, {Color? color}) => Padding(
  padding: const EdgeInsets.all(8),
  child: Text(
    text,
    textAlign: TextAlign.center,
    style: TextStyle(color: color ?? context.smb.muted, fontSize: 13),
  ),
);

/// 華南銀行
class BankScreen extends StatelessWidget {
  const BankScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      SyncGate(title: T('華南銀行'), locked: T('銀行明細僅限會員使用'), builder: (_, revoked) => _BankPortalView(revoked));
}

class _BankPortalView extends StatefulWidget {
  const _BankPortalView(this.revoked);
  final VoidCallback revoked;

  @override
  State<_BankPortalView> createState() => _BankPortalViewState();
}

class _BankPortalViewState extends State<_BankPortalView> with PortalHost {
  BankPortal? _portal;
  final _web = GlobalKey();
  var _showPage = false, _asking = false;

  @override
  String get holdName => 'bank';

  @override
  bool get asksLearning => true;

  @override
  Future<void> tick() async {
    final portal = _portal;
    // Not while a form of this screen is up.
    if (portal == null || !mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    // The sync settings can also be changed from the button over the website.
    portal.restartIfChanged();
    await portal.tick();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_portal != null) return;
    _portal = BankPortal(
      context.services.sync,
      context.store,
      onConfirm: (message) async => mounted && await confirm(context, message, action: T('確定')),
    )..addListener(_changed);
    context.services.sync.consent.upload();
  }

  /// Questions the portal raises are asked as soon as this screen is on top.
  Future<void> _changed() async {
    final portal = _portal!;
    if (!mounted || _asking || !(portal.needsMapping || portal.preview != null)) return;
    _asking = true;
    if (portal.needsMapping) {
      await context.push(BankMappingForm(portal), dialog: true);
      portal.cancelMapping();
    } else {
      await context.push(BankImportForm(portal.preview!), dialog: true);
      portal.closePreview();
    }
    _asking = false;
  }

  @override
  void dispose() {
    _portal?.dispose();
    super.dispose();
  }

  Future<void> _open(Widget page) async {
    await context.push(page, dialog: true);
    if (mounted) setState(() => _portal!.restartIfChanged());
  }

  @override
  Widget build(BuildContext context) {
    final portal = _portal!;
    final sync = context.services.sync;
    return ListenableBuilder(
      listenable: portal,
      builder: (context, _) {
        // The website shows only when asked for, or when automatic sync is off and it must be used by hand.
        final hidden = sync.automation.sync && !_showPage;
        final checking = hidden && portal.verifying && !portal.needsStart;
        // Kept on screen underneath so that its scripts keep running; the same one in both places.
        final page = PortalStack(
          key: _web,
          portal.web,
          cover: !hidden || checking
              ? null
              : PortalCover(
                  status: portal.status,
                  finished: portal.finished,
                  hasLogin: sync.automation.login && sync.vault.has('hncb'),
                  setUpLogin: () => _open(LoginForm(site: 'hncb', fields: huaNanFields)),
                  reload: portal.reload,
                  start: portal.start,
                  earliest: BankPortal.earliest,
                  setStart: (day) => portal.start = day,
                  needsStart: portal.needsStart,
                  confirmStart: portal.confirmStart,
                ),
        );
        return Scaffold(
          appBar: SmbNavBar(
            title: T('華南銀行'),
            actions: [
              MoreMenu([
                (T('自動登入設定'), () => _open(LoginForm(site: 'hncb', fields: huaNanFields))),
                (_showPage ? T('隱藏網頁') : T('顯示網頁（疑難排解）'), () => setState(() => _showPage = !_showPage)),
                (T('重設帳戶對應'), portal.resetMapping),
                (T('刷卡查詢期別'), () => _open(const CardRangeScreen(sheet: true))),
                (
                  T('匯出簽署紀錄'),
                  () {
                    final text = sync.consent.export();
                    if (text != null) shareBytes(context, 'StrawMB-consent.txt', utf8.encode(text));
                  },
                ),
                (
                  T('撤回同意'),
                  () async {
                    if (!await confirm(context, T('撤回同意'), action: T('撤回並刪除已存帳密'))) return;
                    await sync.vault.deleteAll();
                    await sync.consent.revoke();
                    widget.revoked();
                  },
                ),
              ]),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                if (!hidden) _status(context, portal.status),
                if (portal.needsConfirm) ...[
                  _status(context, T('上次登入沒有成功。請確認帳密後再送出。'), color: context.smb.danger),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: TextLink(T('用已儲存的帳密登入'), onTap: portal.confirmLogin),
                  ),
                ],
                if (checking) ...[
                  const Spacer(),
                  StartDateRow(
                    start: portal.start,
                    earliest: BankPortal.earliest,
                    onChanged: (day) => setState(() => portal.start = day),
                  ),
                  const SizedBox(height: 12),
                  Text(T('請勾選下方的驗證'), style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  SizedBox(height: 90, child: page),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: PrimaryButton(T('登入並同步'), onPressed: portal.verified ? portal.submit : null),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: TextLink(T('重新連線'), size: 13, onTap: portal.reload),
                  ),
                  const Spacer(),
                  const Padding(padding: EdgeInsets.all(16), child: _SettingsLink()),
                ] else
                  Expanded(child: page),
                if (!hidden)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextLink(T('擷取本頁明細'), onTap: portal.scrapeByHand),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 電子發票
class InvoiceScreen extends StatelessWidget {
  const InvoiceScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      SyncGate(title: T('電子發票'), locked: T('載具同步僅限會員使用'), builder: (_, _) => const _InvoiceView());
}

class _InvoiceView extends StatefulWidget {
  const _InvoiceView();

  @override
  State<_InvoiceView> createState() => _InvoiceViewState();
}

class _InvoiceViewState extends State<_InvoiceView> with PortalHost {
  InvoicePortal? _portal;
  var _showPage = false, _booked = false;

  @override
  String get holdName => 'invoice';

  @override
  bool get asksLearning => true;

  @override
  Future<void> tick() async {
    final portal = _portal;
    if (portal == null || !mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    await portal.tick();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _portal ??= InvoicePortal(context.services.sync)..addListener(_changed);
  }

  /// A finished run is booked (when asked to) and the rest kept for later.
  void _changed() {
    final portal = _portal!;
    if (!portal.finished) {
      _booked = false;
      return;
    }
    if (_booked || !mounted) return;
    _booked = true;
    final store = context.store;
    portal.autoImport(store);
    final kept = context.services.sync.pending.change((d) => d.addInvoices(portal.invoices, store.book));
    if (!kept) {
      portal.status = T('待匯入清單無法儲存，下次同步會再試');
    } else if (portal.incomplete) {
      portal.status = T('部分月份沒有查到回應，下次會再查');
    } else {
      portal.markSynced();
    }
  }

  @override
  void dispose() {
    _portal?.dispose();
    super.dispose();
  }

  Future<void> _open(Widget page) async {
    await context.push(page, dialog: true);
    if (mounted) setState(() => _portal!.restartIfChanged());
  }

  @override
  Widget build(BuildContext context) {
    final portal = _portal!;
    final sync = context.services.sync;
    final login = LoginForm(site: 'einvoice', fields: invoiceFields);
    return ListenableBuilder(
      listenable: portal,
      builder: (context, _) {
        final hidden = sync.automation.sync && !_showPage && !portal.needsHelp;
        return Scaffold(
          appBar: SmbNavBar(
            title: T('電子發票'),
            actions: [
              MoreMenu([
                (T('自動登入設定'), () => _open(login)),
                (_showPage ? T('隱藏網頁') : T('顯示網頁（疑難排解）'), () => setState(() => _showPage = !_showPage)),
                (T('自動登入與同步設定'), () => _open(const AutomationScreen())),
              ]),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                if (portal.needsConfirm)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: TextLink(T('用已儲存的帳密登入'), onTap: portal.confirmLogin),
                  ),
                if (!hidden) _status(context, portal.status),
                Expanded(
                  child: PortalStack(
                    portal.web,
                    cover: !hidden
                        ? null
                        : PortalCover(
                            status: portal.status,
                            captcha: portal.captcha,
                            submit: portal.submit,
                            finished: portal.finished,
                            hasLogin: sync.automation.login && sync.vault.has('einvoice'),
                            setUpLogin: () => _open(login),
                            reload: portal.reload,
                            start: portal.start,
                            earliest: InvoicePortal.earliest,
                            setStart: (day) => portal.start = day,
                            needsStart: portal.needsStart,
                            confirmStart: portal.confirmStart,
                          ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: TextLink(
                    T('匯入查到的發票（{0}）', [portal.invoices.length]),
                    onTap: portal.invoices.isEmpty
                        ? null
                        : () => context.push(InvoiceImportForm(portal.invoices), dialog: true),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 電子票證
class TransitScreen extends StatelessWidget {
  const TransitScreen(this.card, {super.key});
  final TransitCard card;

  @override
  Widget build(BuildContext context) =>
      SyncGate(title: card.title, locked: T('電子票證同步僅限會員使用'), builder: (_, _) => _TransitView(card));
}

class _TransitView extends StatefulWidget {
  const _TransitView(this.card);
  final TransitCard card;

  @override
  State<_TransitView> createState() => _TransitViewState();
}

class _TransitViewState extends State<_TransitView> with PortalHost {
  TransitPortal? _portal;
  var _showPage = false;

  @override
  String get holdName => 'card';

  @override
  Future<void> tick() async {
    final portal = _portal;
    if (portal == null || !mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    await portal.tick();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _portal ??= TransitPortal(context.services.sync, widget.card);
  }

  @override
  void dispose() {
    _portal?.dispose();
    super.dispose();
  }

  Future<void> _settings() async {
    final card = widget.card;
    await context.push(LoginForm(site: card.name, fields: card.fields, optional: card.optionalFields), dialog: true);
    if (mounted) await _portal!.reload();
  }

  Widget _cover(BuildContext context, TransitPortal portal) {
    final sync = context.services.sync;
    final card = widget.card;
    if (!sync.vault.has(card.name)) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 16,
            children: [
              Text(T('先儲存卡片資料，之後自動查詢。'), textAlign: TextAlign.center),
              PrimaryButton(T('卡片資料設定'), onPressed: _settings),
            ],
          ),
        ),
      );
    }
    return SmbList(
      form: true,
      children: [
        if (portal.picture case final picture?)
          CodeEntry(picture: picture, submit: portal.submit, label: T('查詢'), form: true),
        if (portal.note case final note?) Text(note, style: TextStyle(color: context.smb.muted)),
        if (portal.rows.isEmpty) ...[
          if (portal.answered) Text(T('沒有查到可匯入的紀錄')) else if (portal.picture == null) ProgressRow(text: T('查詢中…')),
        ] else ...[
          SmbSection(
            children: [
              ButtonRow(
                T('匯入查到的紀錄（{0}）', [portal.rows.length]),
                onPressed: () => context.push(
                  BankImportForm(
                    ImportPreview(portal.rows, accountId: sync.state.string(card.accountKey) ?? '', card: card),
                  ),
                  dialog: true,
                ),
              ),
            ],
          ),
          SmbSection(
            children: [
              for (final row in portal.rows)
                EntryRow(
                  title: row.summary,
                  detail: row.dayKey,
                  amount: MoneyFormat.text(row.amountMinor, signed: true),
                  amountColor: row.amountMinor < 0 ? context.smb.danger : context.smb.ok,
                ),
            ],
          ),
        ],
        Text(T('官網約三天前的交易才查得到。'), style: TextStyle(color: context.smb.muted, fontSize: 13)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final portal = _portal!;
    return ListenableBuilder(
      listenable: portal,
      builder: (context, _) {
        final covered = !_showPage && !portal.waitingTap;
        return Scaffold(
          appBar: SmbNavBar(
            title: widget.card.title,
            actions: [
              MoreMenu([
                (T('卡片資料設定'), _settings),
                (T('重新查詢'), portal.reload),
                (_showPage ? T('隱藏網頁') : T('顯示網頁（疑難排解）'), () => setState(() => _showPage = !_showPage)),
              ]),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                if (portal.waitingTap && !_showPage)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(T('請按下方的查詢'), style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                Expanded(child: PortalStack(portal.web, cover: covered ? _cover(context, portal) : null)),
                if (_showPage)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextLink(T('擷取本頁明細'), onTap: portal.scrapeByHand),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A bank the user added.
class CustomBankScreen extends StatelessWidget {
  const CustomBankScreen(this.bank, {super.key});
  final CustomBank bank;

  @override
  Widget build(BuildContext context) =>
      SyncGate(title: bank.name, locked: T('銀行明細僅限會員使用'), builder: (_, _) => _CustomBankView(bank));
}

class _CustomBankView extends StatefulWidget {
  const _CustomBankView(this.bank);
  final CustomBank bank;

  @override
  State<_CustomBankView> createState() => _CustomBankViewState();
}

class _CustomBankViewState extends State<_CustomBankView> with PortalHost {
  CustomPortal? _portal;

  @override
  String get holdName => 'custom';

  @override
  Future<void> tick() async {
    final portal = _portal;
    if (portal == null || !mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    await portal.tick();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _portal ??= CustomPortal(context.services.sync, widget.bank);
  }

  @override
  void dispose() {
    _portal?.dispose();
    super.dispose();
  }

  Future<void> _settings() async {
    await context.push(LoginForm(site: 'bank-${widget.bank.id}', fields: huaNanFields), dialog: true);
    if (mounted) await _portal!.reload();
  }

  Future<void> _report() async {
    final text = await _portal!.report();
    if (mounted) await context.push(ReportTextScreen(text), dialog: true);
  }

  @override
  Widget build(BuildContext context) {
    final portal = _portal!;
    final state = context.services.sync.state;
    final key = 'bank.custom.${widget.bank.id}';
    return ListenableBuilder(
      listenable: portal,
      builder: (context, _) {
        return Scaffold(
          appBar: SmbNavBar(
            title: widget.bank.name,
            actions: [
              MoreMenu([(T('自動登入設定'), _settings), (T('忘記查詢步驟'), portal.forgetSteps), (T('重新連線'), portal.reload)]),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                _status(context, portal.status),
                Expanded(child: PortalStack(portal.web)),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    spacing: 12,
                    children: [
                      Flexible(child: TextLink(T('回報給開發者'), onTap: _report)),
                      Flexible(
                        child: TextLink(
                          T('匯入查到的紀錄（{0}）', [portal.rows.length]),
                          onTap: portal.rows.isEmpty
                              ? null
                              : () => context.push(
                                  BankImportForm(
                                    ImportPreview(portal.rows, accountId: state.string(key) ?? '', remember: key),
                                  ),
                                  dialog: true,
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class ReportTextScreen extends StatelessWidget {
  const ReportTextScreen(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: SmbNavBar(
      title: T('回報內容'),
      actions: [
        TextButton(
          onPressed: () => shareBytes(context, 'StrawMB-bank-report.txt', utf8.encode(text)),
          child: Text(T('分享')),
        ),
      ],
    ),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: SelectableText(text, style: const TextStyle(fontSize: 12, fontFamily: 'monospace')),
      ),
    ),
  );
}
