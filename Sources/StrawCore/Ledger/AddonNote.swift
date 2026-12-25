import Foundation

/// SMB `addon-note.js`: add-on fees are summarised on one line of the note.
public enum AddonNote {
    public static let prefix = "【附加項目】"
    /// Also the lines earlier StrawMB versions wrote, in each display language.
    private static let prefixes = [prefix, "附加項目：", "Add-ons: ", "追加項目："]

    private static func isSummary(_ line: String) -> Bool {
        prefixes.contains { line.trimmingCharacters(in: .whitespaces).hasPrefix($0) }
    }

    /// The note without its add-on line.
    public static func strip(_ note: String) -> String {
        note.split(separator: "\n").map(String.init).filter { !isSummary($0) }.joined(separator: "\n")
    }

    /// The add-ons of a note, without the prefix.
    public static func summary(_ note: String) -> String {
        guard let line = note.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }).first(where: isSummary),
              let prefix = prefixes.first(where: { line.hasPrefix($0) }) else { return "" }
        return String(line.dropFirst(prefix.count))
    }

    /// Label and signed minor units of every add-on in a note.
    public static func items(_ note: String) -> [(label: String, minor: Int64)] {
        summary(note).split(separator: "、").compactMap { part in
            let text = part.trimmingCharacters(in: .whitespaces)
            guard let sign = text.lastIndex(where: { $0 == "+" || $0 == "-" }),
                  let value = Double(text[text.index(after: sign)...].replacingOccurrences(of: ",", with: "")) else { return nil }
            let label = text[..<sign].trimmingCharacters(in: .whitespaces)
            return label.isEmpty || value == 0 ? nil : (label, Int64(((text[sign] == "-" ? -value : value) * 100).rounded()))
        }
    }

    /// Net minor units the add-ons put on top of the entry.
    public static func deltaMinor(_ note: String) -> Int64 {
        guard let line = note.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) })
            .first(where: { line in prefixes.contains { line.hasPrefix($0) } }),
              let regex = try? NSRegularExpression(pattern: "([+-])(\\d[\\d,]*(?:\\.\\d+)?)(?=\\s*(?:、|,\\s|$))")
        else { return 0 }
        var total: Double = 0
        for match in regex.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
            guard let sign = Range(match.range(at: 1), in: line), let digits = Range(match.range(at: 2), in: line),
                  let value = Double(line[digits].replacingOccurrences(of: ",", with: "")) else { continue }
            total += line[sign] == "-" ? -value : value
        }
        return Int64((total * 100).rounded())
    }
}
