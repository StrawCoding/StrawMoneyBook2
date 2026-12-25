/// Loan posting signs. Port of SMB `domain/posting/loan-posting-policy.js`.
/// Sign convention: lending moves cash out (negative), borrowing moves cash in (positive).
public enum LoanDirection: String, Equatable {
    case lend, borrow
}

public enum LoanPolicy {

    public static let overpaymentMessage = "還款金額不可大於借貸剩餘金額"

    public static func openPrincipal(direction: LoanDirection, principalMinor: Double?) throws -> MinorAmount {
        let principal = try Minor.assertPositive(principalMinor)
        return direction == .lend ? -principal : principal
    }

    /// Principal component of a repayment: magnitude, signed by direction.
    public static func repaymentPrincipal(direction: LoanDirection, componentMinor: Double?) throws -> MinorAmount {
        let amount = try Minor.absolute(componentMinor)
        return direction == .lend ? amount : -amount
    }

    public static func repaymentInterest(direction: LoanDirection, componentMinor: Double?) throws -> MinorAmount {
        try repaymentPrincipal(direction: direction, componentMinor: componentMinor)
    }

    /// Over-payment is blocked only for loans with preset interest.
    public static func isOverpayment(presetInterestMinor: Int64, nextPaidMinor: Int64, targetTotalMinor: Int64) -> Bool {
        presetInterestMinor > 0 && nextPaidMinor > targetTotalMinor
    }
}
