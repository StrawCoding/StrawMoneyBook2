import Foundation

/// Where a line sits in the upright image: 0…1 on both axes, origin at the top left.
public struct OCRRect: Equatable, Sendable {
    public var x, y, width, height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public struct OCRLine: Equatable, Sendable {
    public var text: String
    /// 0…1 as the recogniser reports it. Good for ranking and thresholds, not a probability of being right.
    public var confidence: Double
    public var box: OCRRect

    public init(text: String, confidence: Double, box: OCRRect) {
        self.text = text
        self.confidence = min(1, max(0, confidence))
        self.box = box
    }
}

public struct OCRResult: Equatable, Sendable {
    /// Top to bottom, then left to right.
    public let lines: [OCRLine]

    public init(lines: [OCRLine]) {
        self.lines = Self.readingOrder(lines)
    }

    public var text: String { lines.map(\.text).joined(separator: "\n") }

    /// Mean confidence weighted by characters, so a stray mark counts less than a sentence. 0 when empty.
    public var confidence: Double {
        let weight = lines.reduce(0) { $0 + $1.text.count }
        guard weight > 0 else { return 0 }
        return lines.reduce(0) { $0 + $1.confidence * Double($1.text.count) } / Double(weight)
    }

    public func filtered(minimumConfidence: Double) -> OCRResult {
        OCRResult(lines: lines.filter { $0.confidence >= minimumConfidence })
    }

    /// Lines whose vertical centres are within half a line height form one row.
    static func readingOrder(_ lines: [OCRLine]) -> [OCRLine] {
        func middle(_ line: OCRLine) -> Double { line.box.y + line.box.height / 2 }
        var rows: [[OCRLine]] = []
        for line in lines.sorted(by: { middle($0) < middle($1) }) {
            if let first = rows.last?.first, abs(middle(line) - middle(first)) < min(line.box.height, first.box.height) / 2 {
                rows[rows.count - 1].append(line)
            } else {
                rows.append([line])
            }
        }
        return rows.flatMap { $0.sorted { $0.box.x < $1.box.x } }
    }
}

public struct OCROptions: Equatable, Sendable {
    public enum Level: Sendable { case fast, accurate }

    /// In order of preference; those the system does not support at this level are left out.
    public var languages: [String]
    public var level: Level
    /// Turn off for codes and serial numbers, where "correcting" to words does harm.
    public var usesLanguageCorrection: Bool
    public var minimumConfidence: Double

    public init(languages: [String] = ["zh-Hant", "en-US"], level: Level = .accurate,
                usesLanguageCorrection: Bool = true, minimumConfidence: Double = 0) {
        self.languages = languages
        self.level = level
        self.usesLanguageCorrection = usesLanguageCorrection
        self.minimumConfidence = minimumConfidence
    }
}

public enum OCRError: Error, Equatable {
    case invalidImage
    case recognitionFailed(String)
}

/// Lets callers be tested with a stand-in instead of Vision.
public protocol TextRecognizing: Sendable {
    func recognize(imageData: Data, options: OCROptions) async throws -> OCRResult
}
