/// What an imported line will be booked as: guessed first, then whatever the user changed.
public struct ImportChoice: Equatable {
    public var categoryId: String
    public var reimbursable: Bool

    public init(categoryId: String, reimbursable: Bool) {
        self.categoryId = categoryId
        self.reimbursable = reimbursable
    }
}

extension LedgerBook {
    /// The guess for each bank row, by row id.
    public func bankChoices(_ rows: [BankRow], ledgerId: String, accountId: String,
                            learn: Bool = true,
                               minimum: Double = CategoryModel.threshold) -> [String: ImportChoice] {
        let out = learn ? categoryModel(ledgerId: ledgerId, kind: .expense) : nil
        let into = learn ? categoryModel(ledgerId: ledgerId, kind: .income) : nil
        let claimed = learn ? reimbursableModel(ledgerId: ledgerId) : nil
        var choices: [String: ImportChoice] = [:]
        for row in rows {
            let spent = row.amountMinor < 0
            let category = importCategory(ledgerId: ledgerId, kind: spent ? .expense : .income,
                                          amountMinor: row.amountMinor, text: row.summary,
                                          dayKey: row.dayKey, time: row.time, accountId: accountId,
                                          model: spent ? out : into, minimum: minimum) ?? ""
            let claim = spent && claimed?.saysReimbursable(CategoryModel.Entry(
                text: row.summary, amountMinor: row.amountMinor, dayKey: row.dayKey, time: row.time,
                accountId: accountId, categoryId: category)) == true
            choices[row.id] = ImportChoice(categoryId: category, reimbursable: claim)
        }
        return choices
    }

    /// The guess for each invoice, by number; `fallback` where nothing can be told.
    public func invoiceChoices(_ invoices: [EInvoice], ledgerId: String, accountId: String, fallback: String,
                               learn: Bool = true,
                               minimum: Double = CategoryModel.threshold) -> [String: ImportChoice] {
        let model = learn ? categoryModel(ledgerId: ledgerId, kind: .expense) : nil
        let claimed = learn ? reimbursableModel(ledgerId: ledgerId) : nil
        var choices: [String: ImportChoice] = [:]
        for invoice in invoices {
            let amount = MinorAmount(invoice.amount) * 100
            let category = importCategory(ledgerId: ledgerId, kind: .expense, amountMinor: amount,
                                          text: invoice.merchant, dayKey: invoice.dayKey, time: nil,
                                          accountId: accountId, model: model, minimum: minimum) ?? fallback
            let claim = claimed?.saysReimbursable(CategoryModel.Entry(
                text: invoice.merchant, amountMinor: amount, dayKey: invoice.dayKey,
                accountId: accountId, categoryId: category)) == true
            choices[invoice.number] = ImportChoice(categoryId: category, reimbursable: claim)
        }
        return choices
    }
}
