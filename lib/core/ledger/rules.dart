part of '../ledger_book.dart';

extension AutoRuleMatch on AutoRule {
  static String compact(String text) => text.toLowerCase().replaceAll(RegExp(r'\s'), '');

  static final _or = RegExp(r'\s*(?:\bor\b|\|\||\||或者|或)\s*', caseSensitive: false);
  static final _and = RegExp(r'\s*(?:\band\b|&&|&|且|並且|并且|和|與)\s*', caseSensitive: false);

  /// Where the keyword expression matched and how much of it; null when it does not.
  ({int index, int score})? match(String compactText) => matchKeyword(keyword, compactText);

  static ({int index, int score})? matchKeyword(String keyword, String compactText) {
    ({int index, int score})? best;
    for (final group in keyword.split(_or)) {
      final tokens = group.split(_and).map(compact).where((t) => t.isNotEmpty).toList();
      final places = [
        for (final t in tokens)
          if (compactText.contains(t)) compactText.indexOf(t)
      ];
      if (tokens.isEmpty || places.length != tokens.length) continue;
      final index = places.reduce(min);
      final score = tokens.fold(0, (a, t) => a + t.length);
      if (best == null || index < best.index || (index == best.index && score > best.score)) {
        best = (index: index, score: score);
      }
    }
    return best;
  }
}

extension ImportRuleMatch on ImportRule {
  /// Every condition that is set must hold.
  bool matches(String text, int amount, String dayKey, String? time) {
    if (keyword.isNotEmpty && AutoRuleMatch.matchKeyword(keyword, AutoRuleMatch.compact(text)) == null) return false;
    if (minMinor != null && amount < minMinor!) return false;
    if (maxMinor != null && amount > maxMinor!) return false;
    if (fromTime != null || toTime != null) {
      if (time == null) return false;
      final from = fromTime ?? '00:00', to = toTime ?? '23:59';
      final after = time.compareTo(from) >= 0, before = time.compareTo(to) <= 0;
      if (!(from.compareTo(to) <= 0 ? after && before : after || before)) return false;
    }
    final days = weekdays;
    if (days != null && days.isNotEmpty) {
      final day = CivilDate.tryParse(dayKey);
      if (day == null || !days.contains(day.weekday)) return false;
    }
    return true;
  }
}

extension Rules on LedgerBook {
  void saveRule(AutoRule rule) {
    rule.keyword = LedgerBook.cleanName(rule.keyword);
    final transfer = rule.type == TransactionKind.transfer;
    if (transfer) rule.categoryId = '';
    if (rule.categoryId.isNotEmpty) {
      final c = categories.where((c) => c.id == rule.categoryId && c.ledgerId == rule.ledgerId).firstOrNull;
      if (c == null) throw CoreError('找不到分類');
      final type = rule.type;
      if (type != null && (c.kind == CategoryKind.income) != (type == TransactionKind.income)) {
        throw CoreError('分類為${c.kind.name}，不可用於${type.name}交易');
      }
    }
    final own = {for (final a in accountsOf(rule.ledgerId)) a.id};
    for (final id in [rule.accountId, rule.peerAccountId].nonNulls) {
      if (!own.contains(id)) throw CoreError('找不到帳戶');
    }
    if (!transfer) rule.peerAccountId = null;
    if (rule.type != null && rule.type != TransactionKind.expense) rule.reimbursable = null;
    final amount = rule.amountMinor;
    if (amount != null) {
      if (amount > LedgerBook.maxAmountMinor) throw CoreError('金額超過上限');
      if (amount <= 0) rule.amountMinor = null;
    }
    rule.addons = rule.addons?.where((a) => a.name.isNotEmpty && a.amountMinor > 0).toList();
    final i = autoRules.indexWhere((r) => r.id == rule.id);
    if (i >= 0) {
      autoRules[i] = rule;
    } else {
      autoRules.add(rule);
    }
  }

  void deleteRule(String id) => autoRules.removeWhere((r) => r.id == id);

  /// The rule matching earliest in the text, then the one matching the most characters.
  AutoRule? matchingRule(String text, String ledgerId) {
    final compact = AutoRuleMatch.compact(text);
    (AutoRule, int, int)? best;
    for (final rule in autoRules.where((r) => r.ledgerId == ledgerId)) {
      final found = rule.match(compact);
      if (found == null) continue;
      if (best == null || found.index < best.$2 || (found.index == best.$2 && found.score > best.$3)) {
        best = (rule, found.index, found.score);
      }
    }
    return best?.$1;
  }

  void saveImportRule(ImportRule rule) {
    rule.keyword = rule.keyword.trim();
    if (!categories.any((c) => c.id == rule.categoryId && c.ledgerId == rule.ledgerId)) throw CoreError('找不到分類');
    if (rule.minMinor != null && rule.maxMinor != null && rule.minMinor! > rule.maxMinor!) {
      throw CoreError('最低金額不能大於最高金額');
    }
    final i = importRules.indexWhere((r) => r.id == rule.id);
    if (i >= 0) {
      importRules[i] = rule;
    } else {
      importRules.add(rule);
    }
  }

  void deleteImportRule(String id) => importRules.removeWhere((r) => r.id == id);

  /// Moves a rule one place up among its ledger's rules; earlier rules win.
  void raiseImportRule(String id) {
    final i = importRules.indexWhere((r) => r.id == id);
    if (i < 0) return;
    for (var j = i - 1; j >= 0; j--) {
      if (importRules[j].ledgerId == importRules[i].ledgerId) {
        final a = importRules[i];
        importRules[i] = importRules[j];
        importRules[j] = a;
        return;
      }
    }
  }

  /// Trained on the ledger's entries of one kind whose category is still in use.
  CategoryModel categoryModel(String ledgerId, CategoryKind kind) {
    final usable = {
      for (final c in categoriesOf(ledgerId, kind))
        if (c.archived != true) c.id
    };
    return CategoryModel([
      for (final t in transactions)
        if (t.ledgerId == ledgerId && usable.contains(t.categoryId))
          (
            t.categoryId,
            ModelEntry(
                text: t.note,
                amountMinor: t.amountMinor,
                dayKey: t.dayKey,
                time: t.time,
                accountId: t.accountId)
          )
    ]);
  }

  /// Learns which expenses get claimed back.
  CategoryModel reimbursableModel(String ledgerId) => CategoryModel([
        for (final t in transactions)
          if (t.ledgerId == ledgerId && t.kind == TransactionKind.expense)
            (
              t.isReimbursable == true ? 'yes' : 'no',
              ModelEntry(
                  text: t.note,
                  amountMinor: t.amountMinor,
                  dayKey: t.dayKey,
                  time: t.time,
                  accountId: t.accountId,
                  categoryId: t.categoryId)
            )
      ]);

  /// The first import rule that fits; otherwise a keyword rule; otherwise what [model] is
  /// confident of; otherwise the shipped model; otherwise null.
  String? importCategory(String ledgerId, CategoryKind kind, int amountMinor, String text, String dayKey, String? time,
      {String accountId = '', CategoryModel? model}) {
    bool usable(String id) => categories
        .any((c) => c.id == id && c.ledgerId == ledgerId && c.kind == kind && c.archived != true);
    final amount = amountMinor.abs();
    for (final rule in importRules.where((r) => r.ledgerId == ledgerId)) {
      if (usable(rule.categoryId) && rule.matches(text, amount, dayKey, time)) return rule.categoryId;
    }
    final keyword = matchingRule(text, ledgerId)?.categoryId;
    if (keyword != null && usable(keyword)) return keyword;
    if (model == null) return null;
    final guess = model.guess(ModelEntry(
        text: text, amountMinor: amountMinor, dayKey: dayKey, time: time, accountId: accountId));
    if (guess != null && guess.confidence >= CategoryModel.threshold && usable(guess.categoryId)) {
      return guess.categoryId;
    }
    return SeedModel.category(text, kind, categoriesOf(ledgerId));
  }
}
