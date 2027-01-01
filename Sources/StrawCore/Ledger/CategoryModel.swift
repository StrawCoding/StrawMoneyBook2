import Foundation

/// A small multinomial naive Bayes classifier trained on the ledger's own categorised entries.
/// It runs on the device; retraining from the book is how corrections are learned.
public struct CategoryModel {
    public struct Guess: Equatable {
        public let categoryId: String
        /// 0…1, after softening: not a true probability, only for the threshold.
        public let confidence: Double
        /// How much of the text the category has seen: the share of its character pairs.
        public let coverage: Double
    }

    /// Below this the entry is better left uncategorised.
    public static let threshold = 0.3

    private var counts: [String: [String: Double]] = [:]
    private var totals: [String: Double] = [:]
    private var samples: [String: Int] = [:]
    private var vocabulary: Set<String> = []

    /// What is known about an entry when guessing: nothing here has to be present but the text.
    public struct Entry {
        public var text: String
        public var amountMinor: MinorAmount
        public var dayKey: String
        public var time: String?
        public var accountId: String
        /// Only for the reimbursable model, which is told the category already chosen.
        public var categoryId: String

        public init(text: String, amountMinor: MinorAmount, dayKey: String, time: String? = nil,
                    accountId: String = "", categoryId: String = "") {
            self.text = text
            self.amountMinor = amountMinor
            self.dayKey = dayKey
            self.time = time
            self.accountId = accountId
            self.categoryId = categoryId
        }
    }

    /// `weights`: how much each example teaches, 1 where not given.
    public init(_ examples: [(label: String, entry: Entry)], weights: [Double] = []) {
        for (index, example) in examples.enumerated() {
            let share = index < weights.count ? weights[index] : 1
            samples[example.label, default: 0] += 1
            for (feature, weight) in Self.features(example.entry) {
                counts[example.label, default: [:]][feature, default: 0] += weight * share
                totals[example.label, default: 0] += weight * share
                vocabulary.insert(feature)
            }
        }
    }

    /// The likeliest category, whatever its confidence. nil when none of the words has been seen:
    /// amount and time alone are not enough to name a category.
    public func guess(_ entry: Entry) -> Guess? {
        let features = Self.features(entry).filter { vocabulary.contains($0.key) }
        let words = features.keys.filter { $0.hasPrefix("t:") }
        guard !words.isEmpty, samples.count > 1 else { return nil }
        let all = Double(samples.values.reduce(0, +))
        let size = Double(vocabulary.count)
        var scores: [String: Double] = [:]
        for (category, n) in samples {
            var score = log(Double(n) / all)
            for (feature, weight) in features {
                score += weight * log(((counts[category]?[feature] ?? 0) + 0.3) / ((totals[category] ?? 0) + 0.3 * size))
            }
            scores[category] = score
        }
        guard let best = scores.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) else { return nil }
        // The winner must have been seen with at least one of the words, more than once overall.
        guard (samples[best.key] ?? 0) >= 2, words.contains(where: {
            // A single shared character is no evidence; a pair is ("t:" and two characters).
            $0.count >= 4 && counts[best.key]?[$0] != nil
        }) else { return nil }
        // Naive Bayes is far too sure of itself when features overlap; dividing softens it.
        let temperature = max(1, features.values.reduce(0, +).squareRoot())
        let sum = scores.values.reduce(0) { $0 + exp(($1 - best.value) / temperature) }
        let pairs = Self.features(entry).keys.filter { $0.hasPrefix("t:") && $0.count >= 4 }
        let seen = pairs.filter { counts[best.key]?[$0] != nil }.count
        return Guess(categoryId: best.key, confidence: 1 / sum,
                     coverage: pairs.isEmpty ? 0 : Double(seen) / Double(pairs.count))
    }

    /// Company forms, trade words and card wording that nearly every invoice or bank line carries.
    private static let boilerplate = [
        "股份有限公司", "有限公司", "分公司", "企業社", "商行", "台灣", "臺灣", "實業", "國際", "事業", "企業", "科技",
        "流通", "集團",
        // Places and branches say where, not what.
        "台北", "臺北", "新北", "桃園", "台中", "臺中", "台南", "臺南", "高雄", "基隆", "新竹", "嘉義", "苗栗", "彰化",
        "南投", "雲林", "屏東", "宜蘭", "花蓮", "台東", "臺東", "澎湖", "金門", "門市", "分店", "分院", "分行", "分館",
        "簽帳扣款", "簽帳扣", "簽章金融卡交易", "刷卡消費", "金融卡", "簽章", "刷卡",
    ]

    static func withoutBoilerplate(_ text: String) -> String {
        boilerplate.reduce(text) { $0.replacingOccurrences(of: $1, with: " ") }
    }

    /// Words as character pairs (Chinese has no spaces), plus amount, date, time of day, account and category.
    static func features(_ entry: Entry) -> [String: Double] {
        let (text, amountMinor, dayKey, time) = (entry.text, entry.amountMinor, entry.dayKey, entry.time)
        var out: [String: Double] = [:]
        for part in withoutBoilerplate(text.lowercased()).split(whereSeparator: { !$0.isLetter }) {
            let characters = Array(part)
            for character in characters where !character.isASCII { out["t:\(character)", default: 0] += 0.5 }
            if characters.count == 1 { continue }
            for i in 0..<(characters.count - 1) { out["t:\(characters[i])\(characters[i + 1])", default: 0] += 1 }
        }
        let amount = abs(Double(amountMinor)) / 100
        if amount > 0 {
            out["a:\(Int((log2(amount)).rounded(.down)))"] = 1
            // The same exact price again and again: fares, subscriptions, a usual lunch.
            out["x:\(amountMinor.magnitude)"] = 0.5
        }
        if !entry.accountId.isEmpty { out["p:\(entry.accountId)"] = 0.5 }
        if !entry.categoryId.isEmpty { out["k:\(entry.categoryId)"] = 1 }
        if let day = CivilDate(dayKey: dayKey) {
            out["w:\(((day.dayNumber % 7) + 7) % 7)"] = 0.5
            out["m:\(min(2, (day.day - 1) / 10))"] = 0.5
        }
        if let time, let hour = Int(time.prefix(2)) { out["h:\(hour / 4)"] = 1 }
        return out
    }
}

extension LedgerBook {
    /// Trained on the ledger's entries of one kind whose category is still in use.
    public func categoryModel(ledgerId: String, kind: CategoryKind) -> CategoryModel {
        let usable = Set(categories.filter { $0.ledgerId == ledgerId && $0.kind == kind && $0.archived != true }.map(\.id))
        let examples = transactions.filter { $0.ledgerId == ledgerId && usable.contains($0.categoryId) }
        // A category sync chose and nobody has looked at may be its own earlier mistake.
        let guessed = Dictionary((importLog ?? []).filter { !$0.revoked && $0.confirmed != true }
            .map { ($0.id, $0.entry.categoryId) }, uniquingKeysWith: { a, _ in a })
        return CategoryModel(examples.map { tx in
            (tx.categoryId, CategoryModel.Entry(text: tx.note, amountMinor: tx.amountMinor, dayKey: tx.dayKey,
                                                time: tx.time, accountId: tx.accountId))
        }, weights: examples.map { guessed[$0.id] == $0.categoryId ? 0.5 : 1 })
    }

    /// Learns which expenses get claimed back, from those marked 可報銷 and those not.
    public func reimbursableModel(ledgerId: String) -> CategoryModel {
        CategoryModel(transactions.compactMap { tx in
            guard tx.ledgerId == ledgerId, tx.kind == .expense else { return nil }
            return (tx.isReimbursable == true ? "yes" : "no",
                    CategoryModel.Entry(text: tx.note, amountMinor: tx.amountMinor, dayKey: tx.dayKey, time: tx.time,
                                        accountId: tx.accountId, categoryId: tx.categoryId))
        })
    }
}

extension CategoryModel {
    /// Marking an entry wrongly is worse than missing one, so this asks for much more than a category does.
    public func saysReimbursable(_ entry: Entry) -> Bool {
        guard let guess = guess(entry) else { return false }
        return guess.categoryId == "yes" && guess.confidence >= 0.8
    }
}
