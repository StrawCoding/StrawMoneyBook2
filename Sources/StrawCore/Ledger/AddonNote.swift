import Foundation

/// SMB `addon-note.js`: add-on fees are summarised on one line of the note.
public enum AddonNote {
    public static let prefix = "【附加項目】"
    /// Also the lines earlier StrawMB versions wrote, in each display language.
    private static let prefixes = [prefix, "附加項目：", "Add-ons: ", "追加項目："]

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
