import Foundation

/// Display languages (SMB ships zh-TW, en, ja). Source strings are Traditional Chinese.
enum AppLanguage: String, CaseIterable {
    case system, zh, en, ja

    static let key = "language"

    /// Own names, never translated.
    var title: String {
        switch self {
        case .system: return T("跟隨系統")
        case .zh: return "繁體中文"
        case .en: return "English"
        case .ja: return "日本語"
        }
    }

    /// The language in use: the chosen one, or the phone's (anything but Chinese or Japanese is English).
    static var current: AppLanguage {
        let chosen = AppLanguage(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .system
        guard chosen == .system else { return chosen }
        let preferred = Locale.preferredLanguages.first ?? ""
        return preferred.hasPrefix("zh") ? .zh : preferred.hasPrefix("ja") ? .ja : .en
    }

    static var locale: Locale {
        switch current {
        case .en: return Locale(identifier: "en_US")
        case .ja: return Locale(identifier: "ja_JP")
        default: return Locale(identifier: "zh_Hant_TW")
        }
    }
}

/// A source string with its interpolated values kept apart, so a translation can reorder them.
struct L10nKey: ExpressibleByStringInterpolation {
    var template: String
    var values: [String]

    init(stringLiteral value: String) {
        template = value
        values = []
    }

    init(stringInterpolation: Interpolation) {
        template = stringInterpolation.template
        values = stringInterpolation.values
    }

    struct Interpolation: StringInterpolationProtocol {
        var template = ""
        var values: [String] = []
        init(literalCapacity: Int, interpolationCount: Int) {}
        mutating func appendLiteral(_ literal: String) { template += literal }
        mutating func appendInterpolation<V>(_ value: V) {
            template += "{\(values.count)}"
            values.append(String(describing: value))
        }
    }
}

private enum L10n {
    static let table: [String: (en: String, ja: String)] = {
        var table: [String: (en: String, ja: String)] = [:]
        for line in translationRows.split(separator: "\n") {
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            if parts.count == 3 { table[parts[0]] = (parts[1], parts[2]) }
        }
        return table
    }()

    /// Templates that can recognise an already formatted message, most specific first.
    static let patterns: [(regex: NSRegularExpression, key: String)] = table.keys
        .filter { $0.contains("{0}") && $0.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) } }
        .sorted { ($0.count, $1) > ($1.count, $0) }
        .compactMap { key in
            var pattern = NSRegularExpression.escapedPattern(for: key)
            // A list template must not let one value swallow the next item.
            let value = key.contains("、") || key.hasSuffix(" {0}") ? "([^、，]+?)" : "(.+?)"
            for i in 0..<4 {
                pattern = pattern.replacingOccurrences(of: NSRegularExpression.escapedPattern(for: "{\(i)}"), with: value)
            }
            return (try? NSRegularExpression(pattern: "^" + pattern + "$")).map { ($0, key) }
        }

    static func translation(_ key: String) -> String? {
        switch AppLanguage.current {
        case .en: return table[key]?.en
        case .ja: return table[key]?.ja
        default: return nil
        }
    }

    static func fill(_ template: String, _ values: [String]) -> String {
        var out = template
        for (i, value) in values.enumerated() { out = out.replacingOccurrences(of: "{\(i)}", with: value) }
        return out
    }
}

/// Translates a string written in the app.
func T(_ key: L10nKey) -> String {
    L10n.fill(L10n.translation(key.template) ?? key.template, key.values)
}

/// Translates a message that arrives already formatted (errors and titles from StrawCore).
func L(_ text: String) -> String {
    if AppLanguage.current == .zh { return text }
    if let exact = L10n.translation(text) { return exact }
    let range = NSRange(text.startIndex..., in: text)
    for pattern in L10n.patterns {
        guard let match = pattern.regex.firstMatch(in: text, range: range) else { continue }
        let values = (1..<match.numberOfRanges).map { index -> String in
            let value = Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
            return L10n.translation(value) ?? value
        }
        return L10n.fill(L10n.translation(pattern.key) ?? pattern.key, values)
    }
    // Lists such as the import summary are joined from separate pieces.
    for separator in ["，", "、"] where text.contains(separator) {
        return text.components(separatedBy: separator).map(L).joined(separator: AppLanguage.current == .ja ? "、" : ", ")
    }
    return text
}

/// Short weekday names, starting on Sunday or on Monday.
func weekdayNames(sundayFirst: Bool) -> [String] {
    let names: [String]
    switch AppLanguage.current {
    case .en: names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    case .ja: names = ["日", "月", "火", "水", "木", "金", "土"]
    default: names = ["日", "一", "二", "三", "四", "五", "六"]
    }
    return sundayFirst ? names : Array(names[1...]) + [names[0]]
}
