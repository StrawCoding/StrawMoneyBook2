import Foundation

/// Posting sign rules. Port of SMB `income-expense-policy.js` and `transfer-posting-policy.js`.
public enum Posting {

    private static func normalizedType(_ type: String?) -> String {
        // JS: String(type ?? '').trim().toLowerCase()
        (type ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Signed `amount_minor` for storage. expense < 0, income > 0, adjustment keeps sign.
    public static func signedIncomeExpense(type: String?, amountMinor: Double?) throws -> MinorAmount {
        let t = normalizedType(type)
        switch t {
        case "expense":
            _ = try Minor.assertNonNegative(amountMinor)
            return negated(try Minor.absolute(amountMinor))
        case "income":
            _ = try Minor.assertNonNegative(amountMinor)
            return try Minor.absolute(amountMinor)
        case "adjustment":
            return try Minor.normalize(Minor.assertNonZero(amountMinor))
        default:
            throw StrawCoreError("不支援的收支類型: \(t.isEmpty ? "(empty)" : t)")
        }
    }

    /// Update path: UI sends a non-negative magnitude; sign comes from type.
    public static func signedManualUpdate(type: String?, amountMinor: Double?) throws -> MinorAmount {
        let t = normalizedType(type)
        _ = try Minor.assertNonNegative(amountMinor)
        let magnitude = try Minor.absolute(amountMinor)
        if t == "expense" { return negated(magnitude) }
        if t == "income" { return magnitude }
        throw StrawCoreError("不支援的更新類型: \(t.isEmpty ? "(empty)" : t)")
    }
}

/// Transfer legs. The source leg carries any add-on fee; the destination leg may differ (FX).
public struct TransferLegs: Equatable {
    public let amountMinor: MinorAmount
    public let sourceExtraMinor: MinorAmount
    public let outAmountMinor: MinorAmount
    public let toAmountMinor: MinorAmount

    public static func make(
        amountMinor: Double?,
        sourceExtraMinor: Double? = nil,
        toAmountMinor: Double? = nil
    ) throws -> TransferLegs {
        let amount = try Minor.absolute(amountMinor)
        let extra: MinorAmount
        if let e = sourceExtraMinor, e.isFinite {
            extra = try Minor.normalize(e)
        } else {
            extra = 0
        }
        if amount + extra <= 0 {
            throw StrawCoreError("轉出金額（含附加項目）需大於 0")
        }
        let to: MinorAmount
        if let t = toAmountMinor, t.isFinite, t > 0 {
            to = try Minor.normalize(t)
        } else {
            to = amount
        }
        return TransferLegs(
            amountMinor: amount,
            sourceExtraMinor: extra,
            outAmountMinor: -(amount + extra),
            toAmountMinor: to
        )
    }
}

/// Negate without producing -0 (SMB's negateMinor returns 0 for zero).
private func negated(_ value: MinorAmount) -> MinorAmount {
    value == 0 ? 0 : -value
}
