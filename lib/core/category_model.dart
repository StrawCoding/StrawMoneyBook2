/// Small multinomial naive Bayes over the ledger's own categorised entries, plus the shipped seed model.
library;

import 'dart:math';

import 'dates.dart';
import 'models.dart';

/// What is known about an entry when guessing.
class ModelEntry {
  const ModelEntry({
    required this.text,
    this.amountMinor = 0,
    this.dayKey = '',
    this.time,
    this.accountId = '',
    this.categoryId = '',
  });
  final String text, dayKey, accountId;
  final int amountMinor;
  final String? time;

  /// Only for the reimbursable model, which is told the category already chosen.
  final String categoryId;
}

class ModelGuess {
  const ModelGuess(this.categoryId, this.confidence);
  final String categoryId;

  /// 0…1 after softening; only for the threshold.
  final double confidence;
}

final _letters = RegExp(r'\p{L}+', unicode: true);

class CategoryModel {
  CategoryModel(Iterable<(String, ModelEntry)> examples) {
    for (final (label, entry) in examples) {
      _samples[label] = (_samples[label] ?? 0) + 1;
      features(entry).forEach((feature, weight) {
        final row = _counts[label] ??= {};
        row[feature] = (row[feature] ?? 0) + weight;
        _totals[label] = (_totals[label] ?? 0) + weight;
        _vocabulary.add(feature);
      });
    }
  }

  /// Below this the entry is better left uncategorised.
  static const threshold = 0.3;

  final _counts = <String, Map<String, double>>{};
  final _totals = <String, double>{};
  final _samples = <String, int>{};
  final _vocabulary = <String>{};

  /// null when none of the words has been seen: amount and time alone cannot name a category.
  ModelGuess? guess(ModelEntry entry) {
    final found = features(entry)..removeWhere((k, _) => !_vocabulary.contains(k));
    final words = found.keys.where((k) => k.startsWith('t:')).toList();
    if (words.isEmpty || _samples.length <= 1) return null;
    final all = _samples.values.fold(0, (a, b) => a + b);
    final size = _vocabulary.length;
    final scores = <String, double>{};
    _samples.forEach((category, n) {
      var score = log(n / all);
      found.forEach((feature, weight) {
        score += weight * log(((_counts[category]?[feature] ?? 0) + 0.3) / ((_totals[category] ?? 0) + 0.3 * size));
      });
      scores[category] = score;
    });
    // Highest score; ties go to the smallest id.
    final best = scores.entries.reduce(
      (a, b) => b.value > a.value || (b.value == a.value && b.key.compareTo(a.key) < 0) ? b : a,
    );
    if ((_samples[best.key] ?? 0) < 2 || !words.any((w) => _counts[best.key]?[w] != null)) return null;
    final temperature = max(1.0, sqrt(found.values.fold(0.0, (a, b) => a + b)));
    final sum = scores.values.fold(0.0, (a, s) => a + exp((s - best.value) / temperature));
    return ModelGuess(best.key, 1 / sum);
  }

  /// Marking an entry wrongly is worse than missing one, so this asks for much more.
  bool saysReimbursable(ModelEntry entry) {
    final g = guess(entry);
    return g != null && g.categoryId == 'yes' && g.confidence >= 0.8;
  }

  /// Words as character pairs, plus amount, date, time of day, account and category.
  static Map<String, double> features(ModelEntry e) {
    final out = <String, double>{};
    void add(String key, double v) => out[key] = (out[key] ?? 0) + v;
    for (final part in _letters.allMatches(e.text.toLowerCase())) {
      final chars = part[0]!.runes.map(String.fromCharCode).toList();
      for (final c in chars) {
        if (c.codeUnitAt(0) > 127) add('t:$c', 0.5);
      }
      for (var i = 0; i < chars.length - 1; i++) {
        add('t:${chars[i]}${chars[i + 1]}', 1);
      }
    }
    final amount = e.amountMinor.abs() / 100;
    if (amount > 0) {
      out['a:${(log(amount) / ln2).floor()}'] = 1;
      out['x:${e.amountMinor.abs()}'] = 0.5;
    }
    if (e.accountId.isNotEmpty) out['p:${e.accountId}'] = 0.5;
    if (e.categoryId.isNotEmpty) out['k:${e.categoryId}'] = 1;
    final day = CivilDate.tryParse(e.dayKey);
    if (day != null) {
      out['w:${day.dayNumber % 7}'] = 0.5;
      out['m:${min(2, (day.day - 1) ~/ 10)}'] = 0.5;
    }
    final time = e.time;
    final hour = time == null ? null : int.tryParse(time.substring(0, min(2, time.length)));
    if (hour != null) out['h:${hour ~/ 4}'] = 1;
    return out;
  }
}

/// The model shipped with the app, trained on a hand-written list of common Taiwanese words.
abstract final class SeedModel {
  static const _concepts = <(String, CategoryKind, List<String>, String)>[
    (
      'food',
      CategoryKind.expense,
      ['飲食', '餐飲', '伙食', '午餐', '食物'],
      '麥當勞 肯德基 摩斯漢堡 漢堡王 必勝客 達美樂 星巴克 路易莎 咖啡 早餐 早午餐 便當 自助餐 小吃 麵店 牛肉麵 火鍋 燒肉 壽司 爭鮮 拉麵 水餃 鍋貼 八方雲集 五十嵐 清心福全 可不可 迷客夏 手搖 飲料 餐廳 食堂 美食 麵包 foodpanda ubereats',
    ),
    (
      'transit',
      CategoryKind.expense,
      ['交通', '交通費', '車資'],
      '台鐵 臺鐵 高鐵 捷運 公車 客運 悠遊卡加值 一卡通 加油 中油 台塑石油 停車 停車場 計程車 車隊 車票 youbike uber gogoro 換電 通行費',
    ),
    ('daily', CategoryKind.expense, ['生活用品', '日用品', '購物'], '全聯 家樂福 大潤發 愛買 美廉社 寶雅 屈臣氏 康是美 大創 超市 量販 五金 百貨行 好市多'),
    ('shopping', CategoryKind.expense, ['購物', '生活用品'], '蝦皮 露天 momo購物 博客來購物 百貨公司 新光三越 遠東百貨 服飾 鞋店 uniqlo net服飾 淘寶 酷澎'),
    ('electronics', CategoryKind.expense, ['電子工具', '3C', '電子產品', '購物'], '燦坤 全國電子 順發 光華商場 電腦 手機配件 耳機 apple store'),
    (
      'fun',
      CategoryKind.expense,
      ['娛樂', '休閒'],
      '威秀影城 秀泰影城 國賓影城 電影 ktv 好樂迪 錢櫃 steam 遊戲 netflix spotify youtube premium nintendo playstation',
    ),
    ('medical', CategoryKind.expense, ['醫療', '醫藥', '保健'], '醫院 診所 牙醫 眼科 藥局 藥房 掛號費 健保'),
    ('books', CategoryKind.expense, ['書本', '文具', '教育', '學習'], '金石堂 誠品書店 墊腳石 書局 書店 文具 影印 參考書 補習班'),
    ('salary', CategoryKind.income, ['薪資', '薪水'], '薪資 薪水 薪資轉帳 工資 打工'),
  ];

  static final _models = {for (final kind in CategoryKind.values) kind: _train(kind)};

  static CategoryModel _train(CategoryKind kind) {
    final examples = <(String, ModelEntry)>[
      for (final (name, k, _, words) in _concepts)
        if (k == kind)
          for (final word in words.split(' ')) (name, ModelEntry(text: word)),
    ];
    // A classifier needs something to choose against.
    if (examples.map((e) => e.$1).toSet().length == 1) {
      examples.addAll([
        for (final t in ['轉帳 提款', '手續費 利息']) ('none', ModelEntry(text: t)),
      ]);
    }
    return CategoryModel(examples);
  }

  /// The user's category the shipped model picks, if one goes by a fitting name. A single shared
  /// character is not enough: some known word has to appear.
  static String? category(String text, CategoryKind kind, Iterable<LedgerCategory> categories) {
    final lower = text.toLowerCase();
    final known = _concepts.where((c) => c.$2 == kind && c.$4.split(' ').any(lower.contains)).toList();
    if (known.isEmpty) return null;
    final guess = _models[kind]!.guess(ModelEntry(text: text))?.categoryId;
    final name = known.any((c) => c.$1 == guess) ? guess : known.first.$1;
    final concept = _concepts.firstWhere((c) => c.$1 == name && c.$2 == kind);
    for (final wanted in concept.$3) {
      final found = categories.where((c) => c.kind == kind && c.archived != true && c.name == wanted).firstOrNull;
      if (found != null) return found.id;
    }
    return null;
  }
}
