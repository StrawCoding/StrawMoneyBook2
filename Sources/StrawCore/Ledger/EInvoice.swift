import Foundation

/// A carrier invoice from the 財政部電子發票 platform (SMB `invoice-normalize.js`).
public struct EInvoice: Codable, Equatable, Identifiable {
    public let number: String
    /// Whole NT dollars, as the platform reports them.
    public let amount: Int64
    public let dayKey: String
    public let merchant: String
    public var id: String { number }

    public init(number: String, amount: Int64, dayKey: String, merchant: String) {
        self.number = number
        self.amount = amount
        self.dayKey = dayKey
        self.merchant = merchant
    }

    /// Every invoice anywhere inside one of the platform's JSON responses.
    public static func parse(json: String) -> [EInvoice] {
        guard let root = try? JSONSerialization.jsonObject(with: Data(json.utf8), options: .fragmentsAllowed) else { return [] }
        var found: [EInvoice] = []
        var seen = Set<String>()
        func walk(_ value: Any, depth: Int) {
            guard depth < 8 else { return }
            if let list = value as? [Any] { list.forEach { walk($0, depth: depth + 1) } }
            guard let item = value as? [String: Any] else { return }
            if let invoice = EInvoice(item: item) {
                if seen.insert(invoice.number).inserted { found.append(invoice) }
            } else {
                item.values.forEach { walk($0, depth: depth + 1) }
            }
        }
        walk(root, depth: 0)
        return found
    }

    private init?(item: [String: Any]) {
        func text(_ keys: String...) -> String {
            for key in keys {
                if let value = item[key] as? String, !value.isEmpty { return value.trimmingCharacters(in: .whitespaces) }
                if let value = item[key] as? NSNumber { return value.stringValue }
            }
            return ""
        }
        let number = text("invoiceNumber", "invNum")
        guard !text("invoiceStatus", "invStatus", "invoiceStatusDesc").contains("作廢") else { return nil }
        let amount = Double(text("totalAmount", "amount", "invAmount").replacingOccurrences(of: ",", with: ""))
        guard number.count >= 8, let amount, amount > 0, amount < 1_000_000_000,
              let day = Self.day(item["invoiceDate"] ?? item["invDate"]) else { return nil }
        self.init(number: number, amount: Int64(amount.rounded()), dayKey: day,
                  merchant: text("sellerName", "merchantName"))
    }

    /// "2026/12/01", "20261201", ISO text, milliseconds, or a ROC `{year, month, date}` object.
    private static func day(_ value: Any?) -> String? {
        func key(_ year: Int, _ month: Int, _ day: Int) -> String? {
            CivilDate(dayKey: String(format: "%04d-%02d-%02d", year < 1911 ? year + 1911 : year, month, day))?.description
        }
        if let parts = value as? [String: Any] {
            func int(_ name: String) -> Int? { (parts[name] as? NSNumber)?.intValue }
            guard let year = int("year"), let month = int("month"), let date = int("date") ?? int("day") else { return nil }
            return key(year, month, date)
        }
        if let millis = (value as? NSNumber)?.doubleValue, millis > 100_000_000_000 {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "Asia/Taipei") ?? .current
            let c = calendar.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: millis / 1000))
            return key(c.year ?? 0, c.month ?? 0, c.day ?? 0)
        }
        guard let text = (value as? String) ?? (value as? NSNumber)?.stringValue else { return nil }
        let parts = text.split(whereSeparator: { !$0.isNumber }).prefix(3).compactMap { Int($0) }
        if parts.count == 3 { return key(parts[0], parts[1], parts[2]) }
        let digits = text.prefix { $0.isNumber }
        guard digits.count == 8, let all = Int(digits) else { return nil }
        return key(all / 10_000, all / 100 % 100, all % 100)
    }
}

extension LedgerBook {
    /// Books the invoices as expenses; a number already imported is skipped, even if its entry was deleted.
    public mutating func importInvoices(_ invoices: [EInvoice], ledgerId: String, accountId: String,
                                        categoryId: String,
                                        batch: String = LedgerBook.batchStamp(),
                                        learn: Bool = true,
                                        choices: [String: ImportChoice] = [:],
                                        minimum: Double = CategoryModel.threshold) throws -> (imported: Int, skipped: Int) {
        if accounts.contains(where: { $0.id == accountId && ($0.archived == true || $0.deleted == true) }) {
            throw StrawCoreError("帳戶已封存或刪除，請重新對應帳戶")
        }
        var copy = self
        var imported = 0, skipped = 0
        let guessed = invoiceChoices(invoices, ledgerId: ledgerId, accountId: accountId, fallback: categoryId,
                                     learn: learn, minimum: minimum)
        for invoice in invoices {
            let id = "einvoice-\(invoice.number)"
            if copy.hasInvoice(invoice.number) { skipped += 1; continue }
            let choice = choices[invoice.number] ?? guessed[invoice.number]
                ?? ImportChoice(categoryId: categoryId, reimbursable: false)
            _ = try copy.saveTransaction(id: id, ledgerId: ledgerId, kind: .expense, accountId: accountId,
                                         categoryId: choice.categoryId,
                                         amountMajor: Double(invoice.amount),
                                         dayKey: invoice.dayKey, extras: TransactionExtras(note: invoice.merchant, isReimbursable: choice.reimbursable),
                                         allowNoCategory: true)
            copy.importedInvoices = (copy.importedInvoices ?? []) + [invoice.number]
            imported += 1
        }
        copy.logImports(after: transactions.count, batch: batch)
        self = copy
        return (imported, skipped)
    }

    public func hasInvoice(_ number: String) -> Bool {
        let id = "einvoice-\(number)"
        // The log is synced between devices; `importedInvoices` is not.
        return (importedInvoices ?? []).contains(number) || transactions.contains { $0.id == id }
            || (importLog ?? []).contains { $0.id == id }
    }
}

extension LedgerBook {
    /// Invoices that a bank or card entry seems to have booked already; not booked automatically.
    public func doubtful(_ invoices: [EInvoice]) -> Set<String> {
        Set(invoices.filter { invoice in
            ["bank-", "card-"].contains {
                mayBeBooked(amountMinor: MinorAmount(invoice.amount) * 100, dayKey: invoice.dayKey, prefix: $0)
            }
        }.map(\.number))
    }

    /// Spending rows that an invoice seems to have booked already.
    public func doubtful(_ rows: [BankRow]) -> Set<String> {
        Set(rows.filter {
            $0.amountMinor < 0 && mayBeBooked(amountMinor: $0.amountMinor, dayKey: $0.dayKey, prefix: "einvoice-")
        }.map(\.id))
    }

    /// Whether the other source (`prefix` "bank-" or "einvoice-") already booked a payment of this
    /// size around that day. Only a hint: two equal purchases are ordinary.
    public func mayBeBooked(amountMinor: MinorAmount, dayKey: String, prefix: String) -> Bool {
        guard let day = CivilDate(dayKey: dayKey)?.dayNumber else { return false }
        return transactions.contains { tx in
            tx.kind == .expense && tx.id.hasPrefix(prefix) && abs(tx.amountMinor) == abs(amountMinor)
                && CivilDate(dayKey: tx.dayKey).map { abs($0.dayNumber - day) <= 3 } == true
        }
    }
}
