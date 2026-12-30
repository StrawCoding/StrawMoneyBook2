part of '../ledger_book.dart';

/// One entry understood from free text. The user reviews it before it is saved.
class TextDraft {
  TextDraft({
    required this.id,
    required this.kind,
    required this.amountMinor,
    required this.dayKey,
    required this.accountId,
    this.peerAccountId,
    this.categoryId = '',
    this.note = '',
    this.includeInBudget = true,
    this.includeInAnalysis = true,
    this.isReimbursable = false,
  });
  final String id;
  TransactionKind kind;
  int amountMinor;
  String dayKey, accountId, categoryId, note;
  String? peerAccountId;
  bool includeInBudget, includeInAnalysis, isReimbursable;
}

/// SMB `ai-bookkeeping-history.js`: guess the category from how similar notes were booked before.
abstract final class _TextHistory {
  static String compact(String text) => text.toLowerCase().replaceAll(RegExp(r'\s'), '');

  /// Latin words and Chinese bigrams (plus short runs as a whole).
  static Set<String> tokens(String text) {
    final out = <String>{};
    final runs = RegExp(r'[a-z0-9]+|[\u4E00-\u9FFF]+').allMatches(text.toLowerCase()).map((m) => m[0]!);
    for (final run in runs) {
      if (run.codeUnitAt(0) < 128) {
        if (run.length >= 2 && int.tryParse(run) == null) out.add(run);
        continue;
      }
      if (run.length <= 6) out.add(run);
      for (var i = 0; i + 1 < run.length; i++) {
        out.add(run.substring(i, i + 2));
      }
    }
    return out;
  }

  static double recency(String dayKey, CivilDate today) {
    final day = CivilDate.tryParse(dayKey);
    if (day == null) return 0.7;
    final days = (today.dayNumber - day.dayNumber).clamp(0, 400);
    return max(0.35, exp(-days / 240));
  }

  /// [history] is newest first.
  static String? category(String text, List<Transaction> history, Set<String> allowed, CivilDate today) {
    final input = compact(text), inputTokens = tokens(text);
    if (input.isEmpty) return null;
    final past = history.where((t) => allowed.contains(t.categoryId) && t.note.isNotEmpty).take(240).toList();
    // A closely matching recent note wins outright.
    String? best;
    var bestScore = 0.0;
    for (final tx in past.take(60)) {
      final note = compact(tx.note);
      var score = note == input ? 260.0 : (note.contains(input) || input.contains(note) ? 190.0 : 0.0);
      score += inputTokens.intersection(tokens(tx.note)).length * 42;
      score += (recency(tx.dayKey, today) * 35).round();
      if (score >= 80 && score > bestScore) {
        best = tx.categoryId;
        bestScore = score;
      }
    }
    if (best != null) return best;

    // Otherwise weigh which category the words have belonged to.
    final weights = <String, Map<String, double>>{};
    final samples = <String, double>{};
    final frequency = <String, int>{};
    for (final tx in past) {
      final weight = recency(tx.dayKey, today);
      samples[tx.categoryId] = (samples[tx.categoryId] ?? 0) + weight;
      for (final token in tokens(tx.note)) {
        final row = weights[tx.categoryId] ??= {};
        row[token] = (row[token] ?? 0) + weight;
        frequency[token] = (frequency[token] ?? 0) + 1;
      }
    }
    var learnedScore = 0.0;
    for (final id in weights.keys.toList()..sort()) {
      final words = weights[id]!;
      final magnitude = words.values.fold(0.0, (a, b) => a + b);
      var score = 0.0, overlap = false;
      for (final token in inputTokens) {
        final weight = words[token];
        if (weight == null) continue;
        overlap = true;
        score += weight * (log((1 + weights.length) / (1 + (frequency[token] ?? 0))) + 1);
      }
      if (!overlap || magnitude <= 0) continue;
      final total = score / (sqrt(magnitude) + 1) + log(1 + (samples[id] ?? 0)) * 0.08;
      if (total > learnedScore) {
        best = id;
        learnedScore = total;
      }
    }
    return best;
  }
}

const _reimbursableNo = r'不(?:可|需|用)?報[銷修]|自費|non[-\s]?reimbursable|not reimbursable|personal expense|立替不可|精算不可';
const _reimbursableYes = r'報[銷修]|報帳|請款|墊付|\breimburs(?:e|able)\b|expense claim|立替|精算';
const _budgetNo = r'不計入預算|不算預算|不記預算|不列預算|不走預算|預算外|exclude from budget|not in budget|budget excluded|予算に?含めない';
const _budgetYes = r'計入預算|算進預算|記入預算|納入預算|列入預算|include in budget|count toward budget|budget included|予算に?含める';
const _analysisNo =
    r'不計入收支|不計收支|不記收支|不計入分析|不算分析|收支外|分析外|exclude from analysis|exclude from reports?|not in analysis|分析に?含めない';
const _analysisYes = r'計入收支|記錄收支|計入分析|算進分析|列入收支|列入分析|include in analysis|include in reports?|analyze this|分析に?含める';

const _incomeWords = ['收入', '薪水', '薪資', '獎金', '零用錢', '收到', '中獎', '退款', '退費', '退稅', '退貨', '還我'];
const _categoryKeywords = <(String, List<String>)>[
  ('早餐', ['早餐', '蛋餅', '早點']),
  ('午餐', ['午餐', '便當', '中餐']),
  ('晚餐', ['晚餐', '宵夜']),
  ('飲食', ['飲料', '咖啡', '奶茶', '麵', '飯', '吃']),
  ('交通', ['公車', '捷運', '火車', '高鐵', '計程車', '加油', '停車']),
  ('娛樂', ['電影', '遊戲', '唱歌']),
  ('醫療', ['看醫生', '掛號', '藥']),
  ('文具', ['筆', '文具']),
  ('書本', ['書', '講義']),
  ('薪資', ['薪水', '薪資']),
  ('零用錢', ['零用錢']),
];

/// nil when the line says nothing about it. The "no" words are checked first: they contain the "yes" ones.
bool? _said(String text, String no, String yes) {
  if (RegExp(no, caseSensitive: false).hasMatch(text)) return false;
  return RegExp(yes, caseSensitive: false).hasMatch(text) ? true : null;
}

/// The text without the category and the words that set reimbursable, budget and analysis.
String _leftover(String text, List<String> names) {
  var out = text;
  for (final words in const [_reimbursableNo, _reimbursableYes, _budgetNo, _budgetYes, _analysisNo, _analysisYes]) {
    out = out.replaceAll(RegExp('(?:可以|可|需要|需|要)?(?:$words)', caseSensitive: false), ' ');
  }
  for (final name in names.toList()..sort((a, b) => b.length.compareTo(a.length))) {
    if (name.isNotEmpty) out = out.replaceAll(name, ' ');
  }
  final edges = RegExp(r'^[,，、:：()（）\[\]【】]+|[,，、:：()（）\[\]【】]+$');
  return out.split(RegExp(r'\s+')).map((s) => s.replaceAll(edges, '')).where((s) => s.isNotEmpty).join(' ');
}

/// The amount in a line: one written with a currency wins, counts such as "2杯" come last,
/// otherwise the last number. 百/千/萬/k/w scale the number before them.
({double value, int start, int end})? _amountIn(String text) {
  const operand = r'\d+(?:,\d{3})*(?:\.\d+)?\s*[百千萬万kKwW]?';
  final regex = RegExp('($operand(?:\\s*[+*×÷-]\\s*$operand)*)\\s*(元|塊|圓)?(\\s*[杯個份張本支瓶件次人顆包盒碗])?');
  final matches = regex.allMatches(text).toList();
  if (matches.isEmpty) return null;
  final best =
      matches.where((m) => m[2] != null).lastOrNull ?? matches.where((m) => m[3] == null).lastOrNull ?? matches.last;
  var source = best[1]!.replaceAll(',', '');
  const units = {'百': 100, '千': 1000, 'k': 1000, 'K': 1000, '萬': 10000, '万': 10000, 'w': 10000, 'W': 10000};
  units.forEach((unit, scale) {
    source = source.replaceAllMapped(
      RegExp('(\\d+(?:\\.\\d+)?)\\s*$unit'),
      (m) => (double.parse(m[1]!) * scale).toStringAsFixed(2),
    );
  });
  final value = AmountExpression.evaluate(AmountExpression.normalizeSource(source));
  return value == null ? null : (value: value.toDouble(), start: best.start, end: best.end);
}

extension TextEntry on LedgerBook {
  /// Offline rule parser for text bookkeeping. Each line or "；"-separated part becomes at most one
  /// draft; parts without an amount are dropped.
  List<TextDraft> parseEntries(String text, String ledgerId, CivilDate today) => [
    for (final part in text.split(RegExp(r'[\n;；。]'))) ?_parseEntry(part, ledgerId, today),
  ];

  TextDraft? _parseEntry(String raw, String ledgerId, CivilDate today) {
    var text = raw.trim();
    if (text.isEmpty) return null;
    final original = text;

    RegExpMatch? take(String pattern) {
      final m = RegExp(pattern).firstMatch(text);
      if (m != null) text = text.replaceRange(m.start, m.end, ' ');
      return m;
    }

    CivilDate? date(int y, String month, String day) =>
        CivilDate.tryParse('${y.toString().padLeft(4, '0')}-${month.padLeft(2, '0')}-${day.padLeft(2, '0')}');

    take(r'\d{1,2}[:：]\d{2}');
    var day = today;
    RegExpMatch? m;
    if ((m = take(r'(\d{4})年(\d{1,2})月(\d{1,2})(?:日|號)?')) != null ||
        (m = take(r'(\d{4})[-/](\d{1,2})[-/](\d{1,2})')) != null) {
      day = date(int.parse(m![1]!), m[2]!, m[3]!) ?? today;
    } else if ((m = take(r'(\d{1,2})(?:月|/)(\d{1,2})(?:日|號)?')) != null) {
      day = date(today.year, m![1]!, m[2]!) ?? today;
    } else if (take('大後天') != null) {
      day = today.addDays(3);
    } else if (take('後天') != null) {
      day = today.addDays(2);
    } else if (take('明天|明日') != null) {
      day = today.addDays(1);
    } else if (take('前天') != null) {
      day = today.addDays(-2);
    } else if (take('昨天|昨日|昨晚') != null) {
      day = today.addDays(-1);
    } else {
      take('今天|今日');
    }

    // Account names are removed before looking for the amount, so "玉山2號" is not read as money.
    final active = accounts.where((a) => a.ledgerId == ledgerId && a.archived != true && a.deleted != true).toList();
    final found = <(int, Account)>[];
    for (final a in active.toList()..sort((a, b) => b.name.length.compareTo(a.name.length))) {
      final at = a.name.isEmpty ? -1 : text.indexOf(a.name);
      if (at >= 0) {
        found.add((at, a));
        text = text.replaceRange(at, at + a.name.length, ' ' * a.name.length);
      }
    }
    found.sort((a, b) => a.$1.compareTo(b.$1));

    final rule = matchingRule(original, ledgerId);
    int? parsed;
    final amount = _amountIn(text);
    if (amount != null && amount.value > 0 && amount.value <= LedgerBook.maxAmountMinor / 100) {
      final value = jsRound(amount.value * 100).toInt();
      if (value != 0) {
        parsed = value;
        text = text.replaceRange(amount.start, amount.end, ' ');
      }
    }
    final minor = parsed ?? rule?.amountMinor;
    if (minor == null || minor > LedgerBook.maxAmountMinor) return null;
    final activeIds = {for (final a in active) a.id};
    String? usable(String? id) => id != null && activeIds.contains(id) ? id : null;

    if ((found.length >= 2 && original.contains('轉')) || rule?.type == TransactionKind.transfer) {
      final from = found.firstOrNull?.$2.id ?? usable(rule?.accountId);
      final to = found.skip(1).firstOrNull?.$2.id ?? usable(rule?.peerAccountId);
      if (from == null || to == null || from == to) return null;
      return TextDraft(
        id: newId(),
        kind: TransactionKind.transfer,
        amountMinor: minor,
        dayKey: day.toString(),
        accountId: from,
        peerAccountId: to,
        note: rule?.note ?? _leftover(text.replaceAll(RegExp('[從转轉]|到'), ' '), const []),
      );
    }

    final kind = rule?.type ?? (_incomeWords.any(original.contains) ? TransactionKind.income : TransactionKind.expense);
    final wanted = kind == TransactionKind.income ? CategoryKind.income : CategoryKind.expense;
    final options = categories
        .where((c) => c.ledgerId == ledgerId && c.kind == wanted && c.archived != true && c.deleted != true)
        .toList();
    final note = text.replaceAll(RegExp('[元塊]'), ' ').split(RegExp(r'\s+')).where((s) => s.isNotEmpty).join(' ');
    final history = transactions.where((t) => t.ledgerId == ledgerId && t.kind == kind).toList().reversed.toList();

    var category = options.where((c) => c.id == rule?.categoryId).firstOrNull;
    if (category == null) {
      for (final c in options.where((c) => original.contains(c.name))) {
        if (category == null || c.name.length > category.name.length) category = c;
      }
    }
    if (category == null && note.isNotEmpty) {
      final id = _TextHistory.category(note, history, {for (final c in options) c.id}, today);
      category = options.where((c) => c.id == id).firstOrNull;
    }
    if (category == null) {
      for (final (name, words) in _categoryKeywords) {
        if (words.any(original.contains)) category = options.where((c) => c.name == name).firstOrNull;
        if (category != null) break;
      }
    }
    category ??= options.where((c) => c.name == '其他').firstOrNull ?? options.firstOrNull;
    if (category == null) return null;
    final categoryId = category.id;

    final accountId =
        found.firstOrNull?.$2.id ??
        usable(rule?.accountId) ??
        history.where((t) => t.categoryId == categoryId && activeIds.contains(t.accountId)).firstOrNull?.accountId ??
        active.firstOrNull?.id;
    if (accountId == null) return null;
    var total = minor;
    // What was read into a field is not repeated in the note.
    final profile = CategoryProfile.of(category);
    final kept = _leftover(note, [category.name, profile.group]);
    var lines = kept;
    final extra = rule?.note;
    if (extra != null && extra.isNotEmpty && !kept.contains(extra)) lines = kept.isEmpty ? extra : '$extra $kept';
    final addons = rule?.addons;
    if (addons != null && addons.isNotEmpty) {
      total = addons.fold(total, (sum, a) => sum + (a.isMinus ? -a.amountMinor : a.amountMinor));
      if (total <= 0 || total > LedgerBook.maxAmountMinor) return null;
      final summary =
          AddonNote.prefix +
          addons.map((a) => '${a.name}${a.isMinus ? '-' : '+'}${(a.amountMinor / 100).toStringAsFixed(2)}').join('、');
      lines = lines.isEmpty ? summary : '$lines\n$summary';
    }
    // Words in the line win over the category and the rule.
    final reimbursable =
        kind == TransactionKind.expense &&
        (_said(original, _reimbursableNo, _reimbursableYes) ??
            (profile.defaultReimbursable || rule?.reimbursable == true));
    return TextDraft(
      id: newId(),
      kind: kind,
      amountMinor: total,
      dayKey: day.toString(),
      accountId: accountId,
      categoryId: categoryId,
      note: lines,
      includeInBudget: _said(original, _budgetNo, _budgetYes) ?? (profile.defaultInBudget && !reimbursable),
      includeInAnalysis: _said(original, _analysisNo, _analysisYes) ?? (profile.defaultInAnalysis && !reimbursable),
      isReimbursable: reimbursable,
    );
  }
}
