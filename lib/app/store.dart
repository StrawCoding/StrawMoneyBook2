/// App-layer owner of `LedgerBook`. Persists the whole book as one JSON file.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/ledger_book.dart';
import '../core/ledger_file.dart';
import '../core/membership.dart';
import 'app_log.dart';
import 'l10n.dart';

class BookStore extends ChangeNotifier {
  /// [directory] holds the ledger and its safety copies.
  BookStore(this.directory, {bool Function()? isMember}) : _isMember = isMember ?? (() => false) {
    today = CivilDate.fromDateTime(DateTime.now());
    try {
      final loaded = LedgerFile.load(_path('ledger.json'));
      if (loaded != null) {
        book = loaded;
        activeLedgerId = loaded.ledgers.first.id;
        _runDue();
      }
      // First launch: nothing is written until the welcome steps finish.
    } catch (e) {
      loadFailure = L('$e');
    }
  }

  final String directory;
  final bool Function() _isMember;

  LedgerBook book = LedgerBook();
  String activeLedgerId = '';

  /// The last failure, taken by whoever shows it.
  String? lastError;

  /// A success message waiting to be shown.
  String? notice;

  /// Set when an existing file could not be loaded. Nothing is written while this is set.
  String? loadFailure;

  /// Drives the current budget period; refreshed on foreground and at midnight.
  late CivilDate today;

  /// Told after every change that reached the disk.
  final List<VoidCallback> onSaved = [];

  /// Around a restore: sync has to stop before the book is replaced, so that the older contents
  /// are never pushed as changes, and forget its progress afterwards.
  void Function()? willReplace;
  void Function(Set<String> ledgerIds)? didReplace;

  String _path(String name) => '$directory/$name';

  bool get needsSetup => book.ledgers.isEmpty && loadFailure == null;

  Ledger? get activeLedger => book.ledger(activeLedgerId);
  String get activeLedgerName => activeLedger?.name ?? '';
  int? get activePayDay => activeLedger?.payDay;

  String takeError() {
    final message = lastError ?? T('操作失敗');
    lastError = null;
    return message;
  }

  void report(String message) {
    lastError = message;
    AppLog.write('錯誤：$message');
    notifyListeners();
  }

  void announce(String message) {
    notice = message;
    notifyListeners();
  }

  void selectLedger(String id) {
    activeLedgerId = id;
    notifyListeners();
  }

  /// Runs a change on a copy and commits it only after it has been saved.
  bool _mutate(void Function(LedgerBook draft) change, {bool unlimited = false}) {
    if (loadFailure != null) return false;
    final copy = book.clone();
    try {
      change(copy);
    } on CoreError catch (e) {
      report(L(e.message));
      return false;
    } catch (e, s) {
      AppLog.write('$e\n$s');
      report(T('操作失敗'));
      return false;
    }
    if (!unlimited && !_isMember()) {
      final feature = book.exceededLimit(copy);
      if (feature != null) {
        report(L(feature.limitMessage) + T('。可到「設定 → 會員權益」升級。'));
        return false;
      }
    }
    return _commit(copy);
  }

  bool _commit(LedgerBook next) {
    try {
      LedgerFile.save(next, _path('ledger.json'));
    } catch (e) {
      report(T('儲存失敗：{0}', [L('$e')]));
      return false;
    }
    book = next;
    if (book.ledger(activeLedgerId) == null) activeLedgerId = book.ledgers.firstOrNull?.id ?? '';
    notifyListeners();
    for (final listener in onSaved) {
      listener();
    }
    return true;
  }

  /// Runs a command on the book, then books anything that became due.
  bool run(void Function(LedgerBook book) change, {bool unlimited = false}) {
    final ok = _mutate(change, unlimited: unlimited);
    if (ok) _runDue();
    return ok;
  }

  /// Records due subscriptions and automatic deposits; saves only when something changed.
  void _runDue() {
    if (loadFailure != null || book.ledgers.isEmpty) return;
    final copy = book.clone();
    final before = copy.encode();
    try {
      copy.upgradeDefaults();
      copy.runDue(today);
    } on CoreError catch (e) {
      report(L(e.message));
      return;
    }
    if (copy.encode() == before) return;
    _commit(copy);
  }

  void refreshToday() {
    final now = CivilDate.fromDateTime(DateTime.now());
    if (now != today) {
      today = now;
      notifyListeners();
    }
    _runDue();
  }

  /// The first ledger and account, with SMB's default categories and add-on items.
  bool completeSetup({
    required String ledger,
    required String group,
    required String account,
    required String currency,
  }) {
    var id = '';
    final ok = _mutate((b) {
      final added = b.addLedger(ledger);
      id = added.id;
      final profile = AccountProfile(name: account, group: group.isEmpty ? T('現金') : group)..currency = currency;
      b.saveAccount(added.id, profile);
      b.seedDefaults(added.id);
      b.renameSeeded(added.id, L);
    });
    if (ok) selectLedger(id);
    return ok;
  }

  bool addLedger(String name) {
    var id = '';
    final ok = _mutate((b) {
      final added = b.addLedger(name);
      id = added.id;
      b.addAccount(added.id, T('現金'));
      b.seedDefaults(added.id);
      b.renameSeeded(added.id, L);
    });
    if (ok) selectLedger(id);
    return ok;
  }

  static CoreError get _closedStatement => CoreError('已結帳的信用卡交易不可修改或刪除');

  bool saveTransaction({
    String? id,
    required TransactionKind kind,
    required String accountId,
    String? peerAccountId,
    String categoryId = '',
    required double amountMajor,
    required String dayKey,
    required TransactionExtras extras,
  }) => _mutate((b) {
    if (id != null && b.isInClosedStatement(id, today)) throw _closedStatement;
    b.saveTransaction(
      id: id,
      ledgerId: activeLedgerId,
      kind: kind,
      accountId: accountId,
      peerAccountId: peerAccountId,
      categoryId: categoryId,
      amountMajor: amountMajor,
      dayKey: dayKey,
      extras: extras,
    );
  });

  bool deleteTransaction(String id) => _mutate((b) {
    if (b.isInClosedStatement(id, today)) throw _closedStatement;
    b.deleteTransaction(id);
  });

  /// Returns how many were skipped, or null when nothing was saved.
  int? deleteTransactions(Set<String> ids) {
    var skipped = 0;
    final ok = _mutate((b) {
      final open = ids.where((id) => !b.isInClosedStatement(id, today)).toSet();
      skipped = ids.length - open.length + b.deleteTransactions(open);
    });
    return ok ? skipped : null;
  }

  int? recategorize(Set<String> ids, String categoryId) {
    var skipped = 0;
    final ok = _mutate((b) {
      final open = ids.where((id) => !b.isInClosedStatement(id, today)).toSet();
      skipped = ids.length - open.length + b.recategorize(open, categoryId);
    });
    return ok ? skipped : null;
  }

  bool setArchivedAccount(bool archived, String accountId) {
    // What fell due before archiving is recorded first.
    refreshToday();
    return _mutate((b) => b.setAccountArchived(archived, accountId, today: today));
  }

  /// Merged contents from another device; never limited, since sync is a member feature.
  bool applySync(Map<String, String> items, String ledgerId) {
    final mine = book.syncItems(ledgerId);
    if (items.length == mine.length && items.entries.every((e) => LedgerSync.same(e.value, mine[e.key]))) return true;
    // Saving when nothing changed would start the next sync, without end.
    try {
      if ((book.clone()..applySync(items, ledgerId)).encode() == book.encode()) return true;
    } catch (_) {
      // Reported by the real attempt below.
    }
    return _mutate((b) => b.applySync(items, ledgerId), unlimited: true);
  }

  /// Imports may add the first data of a new install without hitting the free limits.
  T? attempt<T>(T Function(LedgerBook book) change, {bool unlimited = false}) {
    T? result;
    final ok = run((b) => result = change(b), unlimited: unlimited);
    return ok ? result : null;
  }

  // ---- queries used by screens

  int money(Account a) => book.balance(a.id) ?? a.openingMinor;
  int balanceOf(String accountId) => book.balance(accountId) ?? 0;

  /// Balance converted to TWD at the current rate, for totals.
  int baseBalance(Account a) {
    final value = money(a);
    final rate = book.rateOf(a.currencyCode);
    if (rate == null || rate == 1) return value;
    final converted = value * rate;
    return converted.isFinite && converted.abs() < 9e18 ? jsRound(converted).toInt() : value;
  }

  List<Account> get activeAccounts =>
      book.orderedAccounts(activeLedgerId).where((a) => a.archived != true && a.deleted != true).toList();
  List<Account> get archivedAccounts =>
      book.accountsOf(activeLedgerId).where((a) => a.archived == true && a.deleted != true).toList();
  List<LedgerCategory> categories(CategoryKind kind) =>
      book.categoriesOf(activeLedgerId, kind).where((c) => c.archived != true && c.deleted != true).toList();
  List<LedgerCategory> archivedCategories(CategoryKind kind) =>
      book.categoriesOf(activeLedgerId, kind).where((c) => c.archived == true && c.deleted != true).toList();

  List<Loan> get loans => book.loans.where((v) => v.ledgerId == activeLedgerId).toList();
  List<ClaimSheet> get claims => book.claims.where((v) => v.ledgerId == activeLedgerId).toList();
  List<Holding> get holdings => book.holdings.where((v) => v.ledgerId == activeLedgerId).toList();
  List<Subscription> get subscriptions => book.subscriptions.where((v) => v.ledgerId == activeLedgerId).toList();
  List<AddonTemplate> get addons => book.addons.where((v) => v.ledgerId == activeLedgerId).toList();
  List<AutoRule> get rules => book.autoRules.where((v) => v.ledgerId == activeLedgerId).toList();
  List<SavingsJar> get jars {
    final active = {for (final a in activeAccounts) a.id};
    return book.jars.where((j) => j.ledgerId == activeLedgerId && active.contains(j.id)).toList();
  }

  String categoryName(String id) {
    if (id.startsWith(addonSharePrefix)) return id.substring(addonSharePrefix.length);
    return book.category(id)?.name ?? T('未分類');
  }

  String categoryIcon(String id) =>
      id.startsWith(addonSharePrefix) ? 'fa-receipt' : book.category(id)?.icon ?? 'fa-tag';

  String accountName(String? id) => book.account(id)?.name ?? '';

  /// Row title: entries without a category show their note.
  String titleOf(Transaction tx) {
    if (tx.kind == TransactionKind.transfer) return T('轉帳');
    return tx.categoryId.isEmpty ? tx.note : categoryName(tx.categoryId);
  }

  /// The account under a transaction's amount; both sides for a transfer.
  String accountLabel(Transaction tx) => tx.kind == TransactionKind.transfer
      ? '${accountName(tx.accountId)} → ${accountName(tx.peerAccountId)}'
      : accountName(tx.accountId);

  ({String key, DayRange range}) budgetPeriod(CivilDate day) =>
      (key: LedgerBook.periodKeyFor(day, activePayDay), range: HomeFeed.range(HomeFilterMode.month, day, activePayDay));

  // ---- whole-file operations

  String backupText() => book.encode();

  /// Replaces the book with a full backup. The old file is kept beside it.
  bool restore(String text) {
    try {
      final restored = LedgerFile.decode(text);
      if (book.ledgers.isNotEmpty) LedgerFile.writeAtomically(_path('before-restore.json'), book.encode());
      willReplace?.call();
      LedgerFile.save(restored, _path('ledger.json'));
      book = restored;
      didReplace?.call({for (final l in restored.ledgers) l.id});
      loadFailure = null;
      activeLedgerId = restored.ledgers.first.id;
      _runDue();
      announce(T('備份還原成功'));
      return true;
    } catch (e) {
      report(T('還原失敗：{0}', [L('$e')]));
      return false;
    }
  }

  /// Moving over from SMB into an empty book is never limited; adding another book on top is.
  ImportReport? importSMB(String json) {
    final report = attempt((b) => b.importSMBBackup(json), unlimited: book.transactions.isEmpty);
    if (report != null && book.ledger(activeLedgerId) == null) selectLedger(book.ledgers.firstOrNull?.id ?? '');
    return report;
  }

  ImportReport? importCSV(String text) => attempt((b) => b.importCSV(text, activeLedgerId));

  static RepairReport _repair(LedgerBook book, String text, bool csv, String ledgerId) =>
      csv ? book.repairCSV(text, ledgerId) : book.repairSMBBackup(text, into: ledgerId);

  /// What a repair import would put back, without changing anything. Throws [CoreError].
  RepairReport previewRepair(String text, {required bool csv}) => _repair(book.clone(), text, csv, activeLedgerId);

  bool repairFrom(String text, {required bool csv}) {
    final ledgerId = activeLedgerId;
    return repairImport((b) => _repair(b, text, csv, ledgerId));
  }

  bool repairImport(void Function(LedgerBook book) repair) {
    try {
      LedgerFile.writeAtomically(_path('before-repair.json'), book.encode());
    } catch (e) {
      report(T('儲存失敗：{0}', [L('$e')]));
      return false;
    }
    return run(repair, unlimited: true);
  }

  bool _canUndo(String name) => File(_path(name)).existsSync();
  bool get canUndoRepair => _canUndo('before-repair.json');
  bool get canUndoAudit => _canUndo('before-audit.json');

  bool _undo(String name, String message) {
    final file = File(_path(name));
    if (!file.existsSync() || !restore(file.readAsStringSync())) return false;
    file.deleteSync();
    announce(message);
    return true;
  }

  bool undoRepair() => _undo('before-repair.json', T('已復原到修復匯入前'));
  bool undoAudit() => _undo('before-audit.json', T('已復原到套用查帳前'));

  /// Writes the ticked AI audit changes, keeping the book from before for undo.
  bool applyAudit(AuditPlan plan, Set<int> picked) {
    // Kept aside until the change is in, so a failed try does not cost the earlier way back.
    final kept = File(_path('before-audit.json.new'));
    try {
      kept.writeAsStringSync(book.encode(), flush: true);
    } catch (e) {
      report(T('儲存失敗：{0}', [L('$e')]));
      return false;
    }
    final ok = run((b) => b.applyAudit(plan, picked, today));
    if (ok) {
      kept.renameSync(_path('before-audit.json'));
      if (book.ledger(plan.session.ledgerId) != null) selectLedger(plan.session.ledgerId);
    } else if (kept.existsSync()) {
      kept.deleteSync();
    }
    return ok;
  }

  /// Side files (waiting imports, audit sessions…) live next to the ledger.
  Map<String, dynamic>? readSide(String name) {
    try {
      return jsonDecode(File(_path(name)).readAsStringSync()) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  void writeSide(String name, Map<String, dynamic> json) {
    try {
      LedgerFile.writeAtomically(_path(name), jsonEncode(json));
    } catch (e) {
      AppLog.write('無法寫入 $name：$e');
    }
  }

  /// Deletes the ledger files and starts over, as on a fresh install.
  void reset() {
    final dir = Directory(directory);
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    book = LedgerBook();
    activeLedgerId = '';
    loadFailure = null;
    notifyListeners();
  }
}
