import Foundation

// SMB `ai-bookkeeping-history.js`: guess the category from how similar notes were booked before.

enum TextHistory {
    static func compact(_ text: String) -> String { text.lowercased().filter { !$0.isWhitespace } }

    /// Latin words and Chinese bigrams (plus short runs as a whole).
    static func tokens(_ text: String) -> Set<String> {
        var out = Set<String>()
        var run: [Character] = []
        var latin = false
        func flush() {
            if latin {
                if run.count >= 2, !run.allSatisfy(\.isNumber) { out.insert(String(run)) }
            } else if !run.isEmpty {
                if run.count <= 6 { out.insert(String(run)) }
                if run.count >= 2 { for i in 0...(run.count - 2) { out.insert(String(run[i...(i + 1)])) } }
            }
            run = []
        }
        for c in text.lowercased() {
            let isLatin = c.isASCII && (c.isLetter || c.isNumber)
            let isHan = c.unicodeScalars.allSatisfy { (0x4E00...0x9FFF).contains($0.value) }
            if !isLatin && !isHan { flush(); continue }
            if isLatin != latin { flush() }
            latin = isLatin
            run.append(c)
        }
        flush()
        return out
    }

    static func recency(_ dayKey: String, today: CivilDate) -> Double {
        guard let day = CivilDate(dayKey: dayKey) else { return 0.7 }
        var days = 0
        var cursor = day
        while cursor < today && days < 400 { cursor = cursor.adding(days: 1); days += 1 }
        return max(0.35, exp(-Double(days) / 240))
    }

    /// `history` is newest first.
    static func category(for text: String, history: [Transaction], allowed: Set<String>, today: CivilDate) -> String? {
        let input = compact(text), inputTokens = tokens(text)
        guard !input.isEmpty else { return nil }
        let past = history.filter { allowed.contains($0.categoryId) && !$0.note.isEmpty }.prefix(240)

        // A closely matching recent note wins outright.
        var best: (score: Double, category: String)?
        for tx in past.prefix(60) {
            let note = compact(tx.note)
            var score = note == input ? 260.0 : (note.contains(input) || input.contains(note)) ? 190 : 0
            score += Double(inputTokens.intersection(tokens(tx.note)).count) * 42
            score += (recency(tx.dayKey, today: today) * 35).rounded()
            if score >= 80, score > (best?.score ?? 0) { best = (score, tx.categoryId) }
        }
        if let best { return best.category }

        // Otherwise weigh which category the words have belonged to.
        var weights: [String: [String: Double]] = [:]
        var samples: [String: Double] = [:]
        var frequency: [String: Int] = [:]
        for tx in past {
            let weight = recency(tx.dayKey, today: today)
            samples[tx.categoryId, default: 0] += weight
            for token in tokens(tx.note) {
                weights[tx.categoryId, default: [:]][token, default: 0] += weight
                frequency[token, default: 0] += 1
            }
        }
        var learned: (score: Double, category: String)?
        for (category, words) in weights.sorted(by: { $0.key < $1.key }) {
            let magnitude = words.values.reduce(0, +)
            var score = 0.0, overlap = false
            for token in inputTokens {
                guard let weight = words[token] else { continue }
                overlap = true
                score += weight * (log(Double(1 + weights.count) / Double(1 + (frequency[token] ?? 0))) + 1)
            }
            guard overlap, magnitude > 0 else { continue }
            let total = score / (magnitude.squareRoot() + 1) + log1p(samples[category] ?? 0) * 0.08
            if total > (learned?.score ?? 0) { learned = (total, category) }
        }
        return learned?.category
    }
}
