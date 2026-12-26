import Foundation

/// A small multinomial naive Bayes classifier trained on the ledger's own categorised entries.
/// It runs on the device; retraining from the book is how corrections are learned.
public struct CategoryModel {
    public struct Guess: Equatable {
        public let categoryId: String
        /// 0…1, after softening: not a true probability, only for the threshold.
        public let confidence: Double
    }

    /// Below this the entry is better left uncategorised.
    public static let threshold = 0.3

    private var counts: [String: [String: Double]] = [:]
    private var totals: [String: Double] = [:]
    private var samples: [String: Int] = [:]
    private var vocabulary: Set<String> = []

    public init(_ examples: [(categoryId: String, text: String, amountMinor: MinorAmount, dayKey: String, time: String?)]) {
        for example in examples {
            samples[example.categoryId, default: 0] += 1
            for (feature, weight) in Self.features(example.text, example.amountMinor, example.dayKey, example.time) {
                counts[example.categoryId, default: [:]][feature, default: 0] += weight
                totals[example.categoryId, default: 0] += weight
                vocabulary.insert(feature)
            }
        }
    }

    /// The likeliest category, whatever its confidence. nil when none of the words has been seen:
    /// amount and time alone are not enough to name a category.
    public func guess(text: String, amountMinor: MinorAmount, dayKey: String, time: String?) -> Guess? {
        let features = Self.features(text, amountMinor, dayKey, time).filter { vocabulary.contains($0.key) }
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
        guard (samples[best.key] ?? 0) >= 2, words.contains(where: { counts[best.key]?[$0] != nil }) else { return nil }
        // Naive Bayes is far too sure of itself when features overlap; dividing softens it.
        let temperature = max(1, features.values.reduce(0, +).squareRoot())
        let sum = scores.values.reduce(0) { $0 + exp(($1 - best.value) / temperature) }
        return Guess(categoryId: best.key, confidence: 1 / sum)
    }

    /// Words as character pairs (Chinese has no spaces), plus coarse amount, weekday and time of day.
    static func features(_ text: String, _ amountMinor: MinorAmount, _ dayKey: String, _ time: String?) -> [String: Double] {
        var out: [String: Double] = [:]
        for part in text.lowercased().split(whereSeparator: { !$0.isLetter }) {
            let characters = Array(part)
            for character in characters where !character.isASCII { out["t:\(character)", default: 0] += 0.5 }
            if characters.count == 1 { continue }
            for i in 0..<(characters.count - 1) { out["t:\(characters[i])\(characters[i + 1])", default: 0] += 1 }
        }
        let amount = abs(Double(amountMinor)) / 100
        if amount > 0 { out["a:\(Int((log2(amount)).rounded(.down)))"] = 1 }
        if let day = CivilDate(dayKey: dayKey) {
            out["w:\(((day.dayNumber % 7) + 7) % 7)"] = 0.5
        }
        if let time, let hour = Int(time.prefix(2)) { out["h:\(hour / 4)"] = 1 }
        return out
    }
}

extension LedgerBook {
    /// Trained on the ledger's entries of one kind whose category is still in use.
    public func categoryModel(ledgerId: String, kind: CategoryKind) -> CategoryModel {
        let usable = Set(categories.filter { $0.ledgerId == ledgerId && $0.kind == kind && $0.archived != true }.map(\.id))
        return CategoryModel(transactions.compactMap { tx in
            guard tx.ledgerId == ledgerId, usable.contains(tx.categoryId) else { return nil }
            return (tx.categoryId, tx.note, tx.amountMinor, tx.dayKey, tx.time)
        })
    }
}
