import Foundation

/// Safe arithmetic for amount input fields. Port of SMB `evaluateAmountExpression`.
/// Supports digits, '.', + - * /, with * and / binding tighter. Returns nil when invalid,
/// incomplete, division by zero, or negative.
public enum AmountExpression {

    public static func evaluate(_ input: String?) -> Double? {
        guard let raw = input else { return nil }
        let clean = jsTrim(raw)
        if clean.isEmpty { return nil }
        // Only digits, '.', and + - * / are allowed (ASCII).
        guard clean.allSatisfy({ isDigit($0) || $0 == "." || "+-*/".contains($0) }) else { return nil }
        guard let tokens = tokenize(clean), let result = evaluateTokens(tokens) else { return nil }
        if !result.isFinite || result < 0 { return nil }
        return Minor.jsRound(result * 10000) / 10000
    }

    /// Replace UI operators and remove whitespace. Port of `normalizeAmountExpressionSource`.
    public static func normalizeSource(_ input: String?) -> String {
        var s = input ?? ""
        s = s.replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "x", with: "*")
            .replacingOccurrences(of: "X", with: "*")
        return String(s.filter { !$0.isWhitespace })
    }

    // MARK: - Internals

    private enum Token {
        case num(Double)
        case op(Character)
    }

    private static func isDigit(_ c: Character) -> Bool {
        c >= "0" && c <= "9"
    }

    /// JS String.prototype.trim for the ASCII/space cases we care about.
    private static func jsTrim(_ s: String) -> String {
        var scalars = Substring(s)
        while let f = scalars.first, f.isWhitespace { scalars.removeFirst() }
        while let l = scalars.last, l.isWhitespace { scalars.removeLast() }
        return String(scalars)
    }

    /// Mirrors JS `parseFloat` on a string made only of digits and dots.
    /// Reads the longest valid prefix: "1.2.3" -> 1.2, "5." -> 5, "." -> NaN.
    private static func parseFloatPrefix(_ text: String) -> Double? {
        var intPart = ""
        var fracPart = ""
        var seenDot = false
        for c in text {
            if isDigit(c) {
                if seenDot { fracPart.append(c) } else { intPart.append(c) }
            } else if c == "." && !seenDot {
                seenDot = true
            } else {
                break
            }
        }
        if intPart.isEmpty && fracPart.isEmpty { return nil }
        let normalized = (intPart.isEmpty ? "0" : intPart) + (fracPart.isEmpty ? "" : "." + fracPart)
        return Double(normalized)
    }

    private static func tokenize(_ expr: String) -> [Token]? {
        var tokens: [Token] = []
        let chars = Array(expr)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if isDigit(c) {
                var num = ""
                while i < chars.count, isDigit(chars[i]) || chars[i] == "." {
                    num.append(chars[i]); i += 1
                }
                guard let value = parseFloatPrefix(num), value.isFinite else { return nil }
                tokens.append(.num(value))
            } else if "+-*/".contains(c) {
                tokens.append(.op(c)); i += 1
            } else {
                return nil
            }
        }
        return tokens
    }

    private static func evaluateTokens(_ tokens: [Token]) -> Double? {
        if tokens.isEmpty { return nil }
        guard case .num = tokens[0] else { return nil }
        if tokens.count % 2 == 0 { return nil }
        var nums: [Double] = []
        var ops: [Character] = []
        for (idx, t) in tokens.enumerated() {
            switch (idx % 2, t) {
            case (0, .num(let v)): nums.append(v)
            case (1, .op(let o)): ops.append(o)
            default: return nil
            }
        }

        // Pass 1: * and / (left to right), same index arithmetic as SMB.
        var i = 0
        while i < ops.count {
            if ops[i] == "*" || ops[i] == "/" {
                if ops[i] == "/" && nums[i + 1] == 0 { return nil }
                let result = ops[i] == "*" ? nums[i] * nums[i + 1] : nums[i] / nums[i + 1]
                nums.replaceSubrange(i...(i + 1), with: [result])
                ops.remove(at: i)
            } else {
                i += 1
            }
        }

        // Pass 2: + and -.
        var total = nums[0]
        for j in 0..<ops.count {
            total = ops[j] == "+" ? total + nums[j + 1] : total - nums[j + 1]
        }
        return total
    }
}
