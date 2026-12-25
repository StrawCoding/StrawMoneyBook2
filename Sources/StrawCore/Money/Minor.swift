import Foundation

/// Error carrying the exact user-facing message used by SMB v1.7.8 (kept identical for parity).
public struct StrawCoreError: Error, Equatable, CustomStringConvertible, LocalizedError {
    public var errorDescription: String? { message }
    public let message: String
    public init(_ message: String) { self.message = message }
    public var description: String { message }
}

/// Integer minor units (e.g. cents / TWD dollars). Never floating point for stored money.
public typealias MinorAmount = Int64

public enum Minor {
    /// Mirrors JavaScript `Math.round` (ties toward +∞), which is what SMB actually does.
    /// NOTE: SMB's comment says "half away from zero", but its behavior is Math.round: -2.5 -> -2.
    static func jsRound(_ x: Double) -> Double {
        let floored = x.rounded(.down)
        return (x - floored) >= 0.5 ? floored + 1 : floored
    }

    /// Coerce a value to an integer minor amount. Throws for non-finite input.
    public static func normalize(_ value: Double?) throws -> MinorAmount {
        guard let v = value, v.isFinite else {
            throw StrawCoreError("amountMinor 必須為有效數字")
        }
        let r = jsRound(v)
        guard abs(r) < 9.0e18 else { throw StrawCoreError("amountMinor 超出範圍") }
        return MinorAmount(r)
    }

    public static func absolute(_ value: Double?) throws -> MinorAmount {
        let n = try normalize(value)
        return n < 0 ? -n : n
    }

    public static func negate(_ value: Double?) throws -> MinorAmount {
        let n = try normalize(value)
        return n == 0 ? 0 : -n
    }

    /// Integer and >= 0 (legacy assertNonNegativeAmount).
    public static func assertNonNegative(_ value: Double?) throws -> MinorAmount {
        guard let v = value, v.isFinite, v == v.rounded(.towardZero), v >= 0 else {
            throw StrawCoreError("amountMinor 必須為大於或等於 0 的數字")
        }
        return MinorAmount(v)
    }

    /// Integer and > 0 (legacy assertPositiveAmount).
    public static func assertPositive(_ value: Double?) throws -> MinorAmount {
        guard let v = value, v.isFinite, v == v.rounded(.towardZero), v > 0 else {
            throw StrawCoreError("amountMinor 必須為大於 0 的數字")
        }
        return MinorAmount(v)
    }

    /// Finite and non-zero (adjustment gate). Parity with SMB `assertNonZeroMinor`, which returns
    /// the raw number unchanged; rounding happens later in `Posting.signedIncomeExpense`.
    public static func assertNonZero(_ value: Double?) throws -> Double {
        guard let v = value, v.isFinite, v != 0 else {
            throw StrawCoreError("adjustment amountMinor 不能為 0")
        }
        return v
    }
}
