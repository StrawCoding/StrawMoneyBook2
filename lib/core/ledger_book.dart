/// The whole local data set. Pure: UI and storage live elsewhere.
///
/// Feature areas are `part` files so they can share the private helpers.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'addon_note.dart';
import 'bank_parse.dart';
import 'category_model.dart';
import 'csv.dart';
import 'dates.dart';
import 'models.dart';
import 'money.dart';
import 'pending_imports.dart';
import 'smb_icons.dart';

export 'addon_note.dart';
export 'bank_parse.dart';
export 'category_model.dart';
export 'csv.dart';
export 'dates.dart';
export 'models.dart';
export 'money.dart';
export 'pending_imports.dart';

part 'ledger/accounts.dart';
part 'ledger/rules.dart';
part 'ledger/analysis.dart';
part 'ledger/audit.dart';
part 'ledger/budget.dart';
part 'ledger/claims.dart';
part 'ledger/imports.dart';
part 'ledger/loans.dart';
part 'ledger/manage.dart';
part 'ledger/recurring.dart';
part 'ledger/repair.dart';
part 'ledger/securities.dart';
part 'ledger/smb_import.dart';
part 'ledger/sync.dart';
part 'ledger/text_entry.dart';
part 'ledger/transfer.dart';

final _random = Random.secure();

/// Upper-case UUID v4, the same shape Swift's `UUID().uuidString` wrote.
String newId() {
  final b = List<int>.generate(16, (_) => _random.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((v) => v.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// Optional details of a transaction (SMB quick-add "附加資訊").
class TransactionExtras {
  const TransactionExtras({
    this.time,
    this.note = '',
    this.includeInBudget = true,
    this.includeInAnalysis = true,
    this.isReimbursable = false,
  });
  final String? time;
  final String note;
  final bool includeInBudget, includeInAnalysis, isReimbursable;
}

/// Editable account fields.
class AccountProfile {
  AccountProfile({
    this.name = '',
    this.kind = AccountKind.cash,
    this.group = '',
    this.openingMinor = 0,
    this.includeInAssets = true,
    this.includeInGroupStatistics = true,
    this.creditLimitMinor,
    this.closeDay,
    this.dueDay,
    this.currency = 'TWD',
    this.icon = '',
  });

  factory AccountProfile.of(Account a) => AccountProfile(
    name: a.name,
    kind: a.accountKind,
    group: a.group ?? '',
    openingMinor: a.accountKind == AccountKind.credit ? -a.openingMinor : a.openingMinor,
    includeInAssets: a.countsInAssets,
    includeInGroupStatistics: a.countsInGroup,
    creditLimitMinor: a.creditLimitMinor,
    closeDay: a.closeDay,
    dueDay: a.dueDay,
    currency: a.currencyCode,
    icon: a.icon ?? '',
  );

  String name;
  AccountKind kind;
  String group;

  /// Cash: starting balance. Credit: current debt, as a positive number.
  int openingMinor;
  bool includeInAssets, includeInGroupStatistics;
  int? creditLimitMinor, closeDay, dueDay;
  String currency, icon;
}

/// Editable category fields. The kind is fixed once created.
class CategoryProfile {
  CategoryProfile({
    this.name = '',
    this.kind = CategoryKind.expense,
    this.group = '',
    this.icon,
    this.defaultReimbursable = false,
    this.defaultInBudget = true,
    this.defaultInAnalysis = true,
  });

  factory CategoryProfile.of(LedgerCategory c) => CategoryProfile(
    name: c.name,
    kind: c.kind,
    group: c.group ?? '',
    icon: c.icon,
    defaultReimbursable: c.defaultReimbursable ?? false,
    defaultInBudget: c.defaultInBudget ?? true,
    defaultInAnalysis: c.defaultInAnalysis ?? true,
  );

  String name;
  CategoryKind kind;
  String group;
  String? icon;
  bool defaultReimbursable, defaultInBudget, defaultInAnalysis;
}

class PeriodSummary {
  const PeriodSummary(this.incomeMinor, this.expenseMinor);
  final int incomeMinor;

  /// Positive magnitude.
  final int expenseMinor;
  int get netMinor => satAdd(incomeMinor, satNeg(expenseMinor));
}

/// SMB `seed.service.js` zh-TW defaults.
const defaultCategories = <(String, CategoryKind, String, String)>[
  ('飲食', CategoryKind.expense, '飲食', 'fa-utensils'),
  ('早餐', CategoryKind.expense, '飲食', 'fa-mug-hot'),
  ('午餐', CategoryKind.expense, '飲食', 'fa-burger'),
  ('晚餐', CategoryKind.expense, '飲食', 'fa-bowl-food'),
  ('文具', CategoryKind.expense, '教育', 'fa-wand-magic-sparkles'),
  ('書本', CategoryKind.expense, '教育', 'fa-book-open'),
  ('學費', CategoryKind.expense, '教育', 'fa-graduation-cap'),
  ('購物', CategoryKind.expense, '購物', 'fa-cart-shopping'),
  ('娛樂', CategoryKind.expense, '購物', 'fa-gamepad'),
  ('生活用品', CategoryKind.expense, '購物', 'fa-lightbulb'),
  ('電子工具', CategoryKind.expense, '購物', 'fa-laptop'),
  ('交通', CategoryKind.expense, '其他', 'fa-train-subway'),
  ('醫療', CategoryKind.expense, '其他', 'fa-briefcase-medical'),
  ('請客', CategoryKind.expense, '其他', 'fa-users'),
  ('薪資', CategoryKind.income, '收入', 'fa-sack-dollar'),
  ('零用錢', CategoryKind.income, '收入', 'fa-hand-holding-dollar'),
];

const defaultAddons = <(String, bool)>[
  ('優惠', true),
  ('手續費', false),
  ('運費', false),
  ('稅金', false),
  ('四捨五入調整', false),
  ('折價券', true),
];

class LedgerBook {
  LedgerBook();

  static const currentVersion = 7;

  /// Largest single amount: 100,000,000,000.00.
  static const maxAmountMinor = 10000000000000;
  static const baseCurrency = 'TWD';

  int version = currentVersion;
  List<Ledger> ledgers = [];
  List<Account> accounts = [];
  List<LedgerCategory> categories = [];
  List<Transaction> transactions = [];
  List<BudgetItem> budgetItems = [];
  List<Subscription> subscriptions = [];
  List<SavingsJar> jars = [];
  List<Loan> loans = [];
  List<ClaimSheet> claims = [];
  List<Advance> advances = [];
  List<Reimbursement> reimbursements = [];
  List<Holding> holdings = [];
  List<BudgetPool> budgetPools = [];
  List<BudgetSaveRule> budgetSaveRules = [];
  List<AddonTemplate> addons = [];
  List<AutoRule> autoRules = [];
  List<ImportRule> importRules = [];
  List<ImportRecord> importLog = [];
  Map<String, double> rates = {};
  bool securitiesCostMode = false;

  /// Carrier invoice numbers already booked.
  List<String> importedInvoices = [];

  /// Settled auto-saves follow later corrections.
  bool budgetSaveFollowsChanges = false;

  factory LedgerBook.fromJson(Json j) {
    List<T> list<T>(String key, T Function(Json) f) =>
        ((j[key] as List?) ?? const []).map((e) => f(e as Json)).toList();
    return LedgerBook()
      ..version = (j['version'] as num).toInt()
      ..ledgers = ((j['ledgers'] as List)).map((e) => Ledger.fromJson(e)).toList()
      ..accounts = ((j['accounts'] as List)).map((e) => Account.fromJson(e)).toList()
      ..categories = ((j['categories'] as List)).map((e) => LedgerCategory.fromJson(e)).toList()
      ..transactions = ((j['transactions'] as List)).map((e) => Transaction.fromJson(e)).toList()
      ..budgetItems = list('budgetItems', BudgetItem.fromJson)
      ..subscriptions = list('subscriptions', Subscription.fromJson)
      ..jars = list('jars', SavingsJar.fromJson)
      ..loans = list('loans', Loan.fromJson)
      ..claims = list('claims', ClaimSheet.fromJson)
      ..advances = list('advances', Advance.fromJson)
      ..reimbursements = list('reimbursements', Reimbursement.fromJson)
      ..holdings = list('holdings', Holding.fromJson)
      ..budgetPools = list('budgetPools', BudgetPool.fromJson)
      ..budgetSaveRules = list('budgetSaveRules', BudgetSaveRule.fromJson)
      ..addons = list('addons', AddonTemplate.fromJson)
      ..autoRules = list('autoRules', AutoRule.fromJson)
      ..importRules = list('importRules', ImportRule.fromJson)
      ..importLog = list('importLog', ImportRecord.fromJson)
      ..rates = ((j['rates'] as Map?) ?? const {}).map((k, v) => MapEntry(k as String, (v as num).toDouble()))
      ..securitiesCostMode = j['securitiesCostMode'] ?? false
      ..importedInvoices = ((j['importedInvoices'] as List?) ?? const []).cast<String>().toList()
      ..budgetSaveFollowsChanges = j['budgetSaveFollowsChanges'] ?? false;
  }

  Json toJson() {
    final j = <String, dynamic>{
      'version': version,
      'ledgers': ledgers.map((e) => e.toJson()).toList(),
      'accounts': accounts.map((e) => e.toJson()).toList(),
      'categories': categories.map((e) => e.toJson()).toList(),
      'transactions': transactions.map((e) => e.toJson()).toList(),
    };
    void put(String key, List<dynamic> list) {
      if (list.isNotEmpty) j[key] = list;
    }

    put('budgetItems', budgetItems.map((e) => e.toJson()).toList());
    put('subscriptions', subscriptions.map((e) => e.toJson()).toList());
    put('jars', jars.map((e) => e.toJson()).toList());
    put('loans', loans.map((e) => e.toJson()).toList());
    put('claims', claims.map((e) => e.toJson()).toList());
    put('advances', advances.map((e) => e.toJson()).toList());
    put('reimbursements', reimbursements.map((e) => e.toJson()).toList());
    put('holdings', holdings.map((e) => e.toJson()).toList());
    put('budgetPools', budgetPools.map((e) => e.toJson()).toList());
    put('budgetSaveRules', budgetSaveRules.map((e) => e.toJson()).toList());
    put('addons', addons.map((e) => e.toJson()).toList());
    put('autoRules', autoRules.map((e) => e.toJson()).toList());
    put('importRules', importRules.map((e) => e.toJson()).toList());
    put('importLog', importLog.map((e) => e.toJson()).toList());
    if (rates.isNotEmpty) j['rates'] = {...rates};
    if (securitiesCostMode) j['securitiesCostMode'] = true;
    put('importedInvoices', importedInvoices.toList());
    if (budgetSaveFollowsChanges) j['budgetSaveFollowsChanges'] = true;
    return j;
  }

  /// Deep copy.
  LedgerBook clone() => LedgerBook.fromJson(toJson());

  String encode() => jsonEncode(toJson());

  /// Runs [change] on a copy and keeps it only when nothing throws.
  T atomic<T>(T Function(LedgerBook draft) change) {
    final draft = clone();
    final result = change(draft);
    adopt(draft);
    return result;
  }

  /// Takes over another book's contents.
  void adopt(LedgerBook o) {
    version = o.version;
    ledgers = o.ledgers;
    accounts = o.accounts;
    categories = o.categories;
    transactions = o.transactions;
    budgetItems = o.budgetItems;
    subscriptions = o.subscriptions;
    jars = o.jars;
    loans = o.loans;
    claims = o.claims;
    advances = o.advances;
    reimbursements = o.reimbursements;
    holdings = o.holdings;
    budgetPools = o.budgetPools;
    budgetSaveRules = o.budgetSaveRules;
    addons = o.addons;
    autoRules = o.autoRules;
    importRules = o.importRules;
    importLog = o.importLog;
    rates = o.rates;
    securitiesCostMode = o.securitiesCostMode;
    importedInvoices = o.importedInvoices;
    budgetSaveFollowsChanges = o.budgetSaveFollowsChanges;
  }

  // ---- lookups

  Ledger? ledger(String id) => ledgers.where((l) => l.id == id).firstOrNull;
  Account? account(String? id) => accounts.where((a) => a.id == id).firstOrNull;
  LedgerCategory? category(String? id) => categories.where((c) => c.id == id).firstOrNull;
  Transaction? transaction(String? id) => transactions.where((t) => t.id == id).firstOrNull;
  List<Account> accountsOf(String ledgerId) => accounts.where((a) => a.ledgerId == ledgerId).toList();
  List<LedgerCategory> categoriesOf(String ledgerId, [CategoryKind? kind]) =>
      categories.where((c) => c.ledgerId == ledgerId && (kind == null || c.kind == kind)).toList();

  // ---- ledgers, accounts, categories

  static String cleanName(String raw) {
    final name = raw.trim();
    if (name.isEmpty) throw CoreError('名稱不可為空');
    return name;
  }

  static String? cleanText(String? raw) {
    final text = (raw ?? '').trim();
    return text.isEmpty ? null : text;
  }

  void _requireLedger(String id) {
    if (ledger(id) == null) throw CoreError('找不到帳本');
  }

  Account _requireAccount(String id, String ledgerId) {
    final a = account(id);
    if (a == null) throw CoreError('找不到帳戶');
    if (a.ledgerId != ledgerId) throw CoreError('帳戶 不屬於此帳本');
    return a;
  }

  LedgerCategory _requireCategory(String id, String ledgerId) {
    final c = category(id);
    if (c == null) throw CoreError('找不到分類');
    if (c.ledgerId != ledgerId) throw CoreError('分類 不屬於此帳本');
    return c;
  }

  Ledger addLedger(String name, {String? id}) {
    final l = Ledger(id: id ?? newId(), name: cleanName(name));
    ledgers.add(l);
    return l;
  }

  void renameLedger(String id, String name) {
    _requireLedger(id);
    ledger(id)!.name = cleanName(name);
  }

  Account addAccount(String ledgerId, String name, {int openingMinor = 0, String? id}) {
    _requireLedger(ledgerId);
    final a = Account(id: id ?? newId(), ledgerId: ledgerId, name: cleanName(name), openingMinor: openingMinor);
    accounts.add(a);
    return a;
  }

  /// Creates the account, or updates it when [id] already exists.
  Account saveAccount(String ledgerId, AccountProfile p, {String? id}) {
    final accountId = id ?? newId();
    _requireLedger(ledgerId);
    final name = cleanName(p.name);
    for (final day in [p.closeDay, p.dueDay].nonNulls) {
      if (day < 1 || day > 31) throw CoreError('發薪日需介於 1 到 31，目前為 $day');
    }
    final credit = p.kind == AccountKind.credit;
    final limit = p.creditLimitMinor ?? 0;
    if (p.openingMinor.abs() > maxAmountMinor || limit < 0 || limit > maxAmountMinor) {
      throw CoreError('金額超過上限');
    }
    final group = p.group.trim();
    final code = p.currency.toUpperCase();
    if (code.length != 3) throw CoreError('幣別格式錯誤');
    final next = Account(
      id: accountId,
      ledgerId: ledgerId,
      name: name,
      openingMinor: credit ? -p.openingMinor : p.openingMinor,
      kind: p.kind,
      group: credit || group.isEmpty ? null : group,
      includeInAssets: p.includeInAssets,
      includeInGroupStatistics: p.includeInGroupStatistics,
      creditLimitMinor: credit ? p.creditLimitMinor : null,
      closeDay: credit ? p.closeDay : null,
      dueDay: credit ? p.dueDay : null,
      icon: p.icon.isEmpty ? null : p.icon,
      currency: code == baseCurrency ? null : code,
    );
    final old = account(accountId);
    if (old != null &&
        old.currencyCode != code &&
        transactions.any((t) => t.accountId == accountId || t.peerAccountId == accountId)) {
      throw CoreError('已有交易的帳戶不能改幣別');
    }
    final i = accounts.indexWhere((a) => a.id == accountId);
    if (i >= 0) {
      if (accounts[i].ledgerId != ledgerId) throw CoreError('帳戶 不屬於此帳本');
      next.archived = accounts[i].archived;
      accounts[i] = next;
    } else {
      accounts.add(next);
    }
    return next;
  }

  /// Archived accounts keep their history but leave lists and pickers.
  /// Restoring with [today] drops the subscription charges missed while archived.
  void setAccountArchived(bool archived, String accountId, {CivilDate? today}) {
    final a = account(accountId);
    if (a == null) throw CoreError('找不到帳戶');
    if (!archived && a.isArchived && today != null) {
      for (final s in subscriptions.where((s) => s.accountId == accountId)) {
        _skip(s.rule, today);
      }
    }
    a.archived = archived;
  }

  LedgerCategory addCategory(String ledgerId, String name, CategoryKind kind, {String? id, String? icon}) {
    _requireLedger(ledgerId);
    final c = LedgerCategory(id: id ?? newId(), ledgerId: ledgerId, name: cleanName(name), kind: kind, icon: icon);
    categories.add(c);
    return c;
  }

  LedgerCategory saveCategory(String ledgerId, CategoryProfile p, {String? id}) {
    final categoryId = id ?? newId();
    _requireLedger(ledgerId);
    final group = p.group.trim();
    final next = LedgerCategory(
      id: categoryId,
      ledgerId: ledgerId,
      name: cleanName(p.name),
      kind: p.kind,
      icon: p.icon,
      group: group.isEmpty ? null : group,
      defaultReimbursable: p.kind == CategoryKind.expense && p.defaultReimbursable,
      defaultInBudget: p.defaultInBudget,
      defaultInAnalysis: p.defaultInAnalysis,
    );
    final i = categories.indexWhere((c) => c.id == categoryId);
    if (i >= 0) {
      final old = categories[i];
      if (old.ledgerId != ledgerId) throw CoreError('分類 不屬於此帳本');
      if (old.kind != p.kind) throw CoreError('分類為${old.kind.name}，不可用於${p.kind.name}交易');
      next.archived = old.archived;
      next.deleted = old.deleted;
      categories[i] = next;
    } else {
      categories.add(next);
    }
    return next;
  }

  void setCategoryArchived(bool archived, String categoryId) {
    final c = category(categoryId);
    if (c == null) throw CoreError('找不到分類');
    c.archived = archived;
  }

  /// null = calendar months. With [today], current budgets move to the new period when it has none.
  void setPayDay(int? payDay, String ledgerId, {CivilDate? today}) {
    final l = ledger(ledgerId);
    if (l == null) throw CoreError('找不到帳本');
    if (payDay != null && (payDay < 1 || payDay > 31)) throw CoreError('發薪日需介於 1 到 31，目前為 $payDay');
    final old = l.payDay;
    l.payDay = payDay;
    if (today == null || old == payDay) return;
    final source = periodKeyFor(today, old);
    final target = periodKeyFor(today, payDay);
    if (budgetItemsOf(ledgerId, target).isEmpty && budgetPoolsOf(ledgerId, target).isEmpty) {
      copyBudget(ledgerId, source, target);
    }
  }

  static String periodKeyFor(CivilDate day, int? payDay) => PayCycle.containing(day, payDay).key;

  /// Budget period containing [today] for this ledger.
  DayRange? periodOf(String ledgerId, CivilDate today) {
    final l = ledger(ledgerId);
    return l == null ? null : PayCycle.containing(today, l.payDay).range;
  }

  // ---- transactions

  /// Adds an expense or income; [amountMajor] is the typed value.
  Transaction addTransaction({
    required String ledgerId,
    required String accountId,
    required String categoryId,
    required CategoryKind kind,
    required double amountMajor,
    required String dayKey,
    String note = '',
    String? id,
  }) {
    final tx = _makeTransaction(
      id ?? newId(),
      ledgerId,
      kind == CategoryKind.income ? TransactionKind.income : TransactionKind.expense,
      accountId,
      null,
      categoryId,
      amountMajor,
      dayKey,
      TransactionExtras(note: note),
      false,
    );
    transactions.add(tx);
    return tx;
  }

  /// Adds any kind, or replaces the transaction with the same id, keeping its place.
  Transaction saveTransaction({
    String? id,
    required String ledgerId,
    required TransactionKind kind,
    required String accountId,
    String? peerAccountId,
    String categoryId = '',
    required double amountMajor,
    required String dayKey,
    TransactionExtras extras = const TransactionExtras(),
    bool allowNoCategory = false,
  }) {
    final txId = id ?? newId();
    final tx = _makeTransaction(
      txId,
      ledgerId,
      kind,
      accountId,
      peerAccountId,
      categoryId,
      amountMajor,
      dayKey,
      extras,
      allowNoCategory,
    );
    _requireUnmanaged(txId);
    final old = transaction(txId);
    if (old != null) {
      // Fields the form does not carry.
      tx.refundOf = old.refundOf;
      if (old.kind == tx.kind && old.peerAccountId == tx.peerAccountId) tx.statementClose = old.statementClose;
      final refunded = refundOfEntry(txId);
      if (refunded != null && (tx.kind != old.kind || satAbs(tx.amountMinor) < satAbs(refunded.amountMinor))) {
        throw CoreError('這筆交易已有退款，金額不可小於退款金額，也不能改類型');
      }
    }
    final i = transactions.indexWhere((t) => t.id == txId);
    if (i >= 0) {
      if (transactions[i].ledgerId != ledgerId) throw CoreError('交易 不屬於此帳本');
      transactions[i] = tx;
    } else {
      transactions.add(tx);
    }
    return tx;
  }

  Transaction _makeTransaction(
    String id,
    String ledgerId,
    TransactionKind kind,
    String accountId,
    String? peerAccountId,
    String categoryId,
    double amountMajor,
    String dayKey,
    TransactionExtras extras,
    bool allowNoCategory,
  ) {
    _requireLedger(ledgerId);
    _requireAccount(accountId, ledgerId);
    if (kind == TransactionKind.adjust) throw CoreError('此類交易由借貸、請款或證券產生');
    if (kind != TransactionKind.transfer && jars.any((j) => j.id == accountId)) {
      throw CoreError('存錢罐僅支援存入與提取，請使用轉帳');
    }
    String? peer;
    var usedCategory = '';
    if (kind == TransactionKind.transfer) {
      if (peerAccountId == null || peerAccountId.isEmpty) throw CoreError('找不到轉入帳戶');
      _requireAccount(peerAccountId, ledgerId);
      if (peerAccountId == accountId) throw CoreError('轉出與轉入帳戶不可相同');
      peer = peerAccountId;
    } else if (!(allowNoCategory && categoryId.isEmpty)) {
      final c = _requireCategory(categoryId, ledgerId);
      if (c.kind.name != kind.name) throw CoreError('分類為${c.kind.name}，不可用於${kind.name}交易');
      usedCategory = categoryId;
    }
    if (CivilDate.tryParse(dayKey) == null) throw CoreError('日期格式錯誤：$dayKey');
    final magnitude = Minor.assertPositive(Minor.fromMajor(amountMajor));
    if (magnitude > maxAmountMinor) throw CoreError('金額超過上限');
    final tx = Transaction(
      id: id,
      ledgerId: ledgerId,
      accountId: accountId,
      categoryId: usedCategory,
      kind: kind,
      amountMinor: kind == TransactionKind.transfer ? magnitude : Posting.signedIncomeExpense(kind.name, magnitude),
      dayKey: dayKey,
      note: extras.note,
      time: extras.time,
      peerAccountId: peer,
      includeInBudget: extras.includeInBudget,
      includeInAnalysis: extras.includeInAnalysis,
      isReimbursable: kind == TransactionKind.expense && extras.isReimbursable,
    );
    _applyRates(tx);
    return tx;
  }

  void _applyRates(Transaction tx) {
    String currency(String id) => account(id)?.currencyCode ?? baseCurrency;
    double required(String code) {
      final v = rateOf(code);
      if (v == null) throw CoreError('請先到設定填寫 $code 匯率');
      return v;
    }

    final source = currency(tx.accountId);
    final old = transactions.where((t) => t.id == tx.id && t.accountId == tx.accountId).firstOrNull;
    if (source != baseCurrency) tx.rate = old?.rate ?? required(source);
    final peer = tx.peerAccountId;
    if (tx.kind == TransactionKind.transfer && peer != null && currency(peer) != source) {
      if (old != null && old.peerAccountId == peer && old.amountMinor == tx.amountMinor) {
        tx.peerAmountMinor = old.peerAmountMinor;
      } else {
        tx.peerAmountMinor = Minor.normalize(tx.amountMinor * (tx.rate ?? 1) / required(currency(peer)));
      }
    }
  }

  /// Entries created by loans, claims or securities (or on a claim sheet) change only there.
  bool isManaged(String id) =>
      transactions.any(
        (t) => t.id == id && (t.kind == TransactionKind.adjust || t.id.startsWith('int-') || t.id.startsWith('pnl-')),
      ) ||
      claims.any((c) => c.transactionIds.contains(id)) ||
      reimbursements.any((r) => r.id == id && r.settled);

  void _requireUnmanaged(String id) {
    if (isManaged(id)) throw CoreError('這筆交易由借貸、請款單、證券或匯入調整管理，不能在這裡修改');
  }

  void deleteTransaction(String id) {
    // Refunds are read-only but removable, and go away with their source.
    if (!transactions.any((t) => t.id == id && t.refundSourceId != null)) _requireUnmanaged(id);
    final i = transactions.indexWhere((t) => t.id == id);
    if (i < 0) throw CoreError('找不到交易');
    final removed = transactions.removeAt(i);
    transactions.removeWhere((t) => t.refundSourceId == id);
    _rememberRemovedImport(removed);
  }

  void _removeTransaction(String id) => transactions.removeWhere((t) => t.id == id);

  // ---- queries

  /// Account balance = opening + all its transactions.
  int? balance(String accountId) {
    final a = account(accountId);
    if (a == null) return null;
    var total = a.openingMinor;
    for (final tx in transactions) {
      if (tx.kind == TransactionKind.transfer) {
        if (tx.accountId == accountId) {
          total = satAdd(total, satNeg(tx.amountMinor));
        } else if (tx.peerAccountId == accountId) {
          total = satAdd(total, tx.peerAmountMinor ?? tx.amountMinor);
        }
      } else if (tx.accountId == accountId) {
        total = satAdd(total, tx.amountMinor);
      }
    }
    return total;
  }

  /// Balances of every account in one pass, for lists.
  Map<String, int> balances() {
    final out = {for (final a in accounts) a.id: a.openingMinor};
    void add(String? id, int v) {
      final old = out[id];
      if (old != null) out[id!] = satAdd(old, v);
    }

    for (final tx in transactions) {
      if (tx.kind == TransactionKind.transfer) {
        add(tx.accountId, satNeg(tx.amountMinor));
        if (tx.peerAccountId != tx.accountId) add(tx.peerAccountId, tx.peerAmountMinor ?? tx.amountMinor);
      } else {
        add(tx.accountId, tx.amountMinor);
      }
    }
    return out;
  }

  /// Newest day first, then latest time; ties go to the most recently added.
  List<Transaction> transactionsIn(String ledgerId, DayRange range) {
    final rows = <(int, Transaction)>[];
    for (var i = 0; i < transactions.length; i++) {
      final t = transactions[i];
      if (t.ledgerId == ledgerId && range.contains(t.dayKey)) rows.add((i, t));
    }
    rows.sort((a, b) => _order(b, a));
    return [for (final r in rows) r.$2];
  }

  static int _order((int, Transaction) a, (int, Transaction) b) {
    var c = a.$2.dayKey.compareTo(b.$2.dayKey);
    if (c == 0) c = (a.$2.time ?? '').compareTo(b.$2.time ?? '');
    return c != 0 ? c : a.$1.compareTo(b.$1);
  }

  PeriodSummary summary(String ledgerId, DayRange range) =>
      homeTotals(transactions.where((t) => t.ledgerId == ledgerId && range.contains(t.dayKey)).toList());

  /// [rows] must already have refunds taken off. [countingAll] also adds entries left out of
  /// the statistics, as the calendar does.
  static PeriodSummary totals(Iterable<Transaction> rows, {bool countingAll = false}) {
    var income = 0, expense = 0;
    for (final t in rows) {
      if (!t.kind.isFlow || !(countingAll || (t.includeInAnalysis != false && !t.isLoanEntry))) continue;
      final amount = t.baseMinor;
      if (amount >= 0) {
        income = satAdd(income, amount);
      } else {
        expense = satAdd(expense, satNeg(amount));
      }
    }
    return PeriodSummary(income, expense);
  }

  // ---- seeding

  /// Adds whichever default categories and add-on items the ledger does not have by name.
  void seedDefaults(String ledgerId, {bool seedCategories = true}) {
    if (seedCategories) {
      for (final (name, kind, group, icon) in defaultCategories) {
        if (!categories.any((c) => c.ledgerId == ledgerId && c.name == name && c.kind == kind)) {
          categories.add(
            LedgerCategory(id: newId(), ledgerId: ledgerId, name: name, kind: kind, icon: icon, group: group),
          );
        }
      }
    }
    if (!addons.any((a) => a.ledgerId == ledgerId)) {
      addons.addAll([
        for (final (name, minus) in defaultAddons)
          AddonTemplate(id: newId(), ledgerId: ledgerId, name: name, isMinus: minus),
      ]);
    }
  }

  /// Renames the seeded rows of a new ledger into the display language.
  void renameSeeded(String ledgerId, String Function(String) translate) {
    for (final c in categories.where((c) => c.ledgerId == ledgerId)) {
      c.name = translate(c.name);
      if (c.group != null) c.group = translate(c.group!);
    }
    for (final a in addons.where((a) => a.ledgerId == ledgerId)) {
      a.name = translate(a.name);
    }
  }

  /// Runs once for files written before format 7.
  void upgradeDefaults() {
    if (version >= 7) return;
    for (final l in ledgers) {
      final own = categoriesOf(l.id);
      final firstBuild =
          own.any((c) => c.name == '餐飲' && c.icon == null) && own.any((c) => c.name == '薪水' && c.icon == null);
      seedDefaults(l.id, seedCategories: own.isEmpty || firstBuild);
    }
    version = currentVersion;
  }

  /// Finds a category by name, creating it when missing.
  String _ensureCategory(String ledgerId, String name, CategoryKind kind, String icon) {
    final found = categories
        .where((c) => c.ledgerId == ledgerId && c.name == name && c.kind == kind && c.deleted != true)
        .firstOrNull;
    if (found != null) return found.id;
    final c = LedgerCategory(
      id: newId(),
      ledgerId: ledgerId,
      name: name,
      kind: kind,
      icon: icon,
      group: kind == CategoryKind.income ? '收入' : '其他',
    );
    categories.add(c);
    return c.id;
  }
}
