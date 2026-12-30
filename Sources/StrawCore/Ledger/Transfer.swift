import Foundation

public struct ImportReport: Equatable {
    public var ledgers = 0
    public var accounts = 0
    public var categories = 0
    public var transactions = 0
    public var skipped = 0
    public var loans = 0
    public var holdings = 0
    public var budgets = 0
    public var jars = 0
    public var subscriptions = 0
    public var claims = 0
    public var droppedClaimLines = 0

    public var summary: String {
        let extras = [("分類", categories), ("借貸", loans), ("證券", holdings), ("預算", budgets), ("存錢筒", jars),
                      ("訂閱", subscriptions), ("請款單", claims)]
            .filter { $0.1 > 0 }.map { "、\($0.0) \($0.1)" }.joined()
        return "帳本 \(ledgers)、帳戶 \(accounts)、交易 \(transactions)" + extras
            + (skipped > 0 ? "，略過 \(skipped)" : "")
            + (droppedClaimLines > 0 ? "，請款單中 \(droppedClaimLines) 筆金額為 0 的明細未匯入" : "")
    }
}

/// SMB CSV export columns (`export.service.js` CSV_HEADERS).
public enum SMBCSV {
    public static let headers = ["類型", "記帳時間", "交易帳戶", "交易帳本", "貨幣符號", "交易金額", "當期帳戶餘額",
                                 "一級分類", "二級分類", "備註", "附加項目", "退款&轉銷", "收回", "歸還", "匯率"]

    static func escape(_ value: String) -> String {
        var v = value
        // Keep spreadsheet programs from running a note as a formula.
        if let first = v.first, "=+@\t\r".contains(first) { v = "'" + v }
        return v.contains(where: { ",\"\n\r".contains($0) }) ? "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : v
    }

    /// Splits CSV text into rows, honouring quotes and line breaks inside quotes.
    public static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var chars = Substring(text.replacingOccurrences(of: "\u{feff}", with: "").replacingOccurrences(of: "\r\n", with: "\n"))
        while let c = chars.popFirst() {
            if quoted {
                if c == "\"" {
                    if chars.first == "\"" { field.append("\""); chars.removeFirst() } else { quoted = false }
                } else {
                    field.append(c)
                }
            } else if c == "\"" {
                quoted = true
            } else if c == "," {
                row.append(field); field = ""
            } else if c == "\n" || c == "\r" {
                row.append(field); field = ""
                if row != [""] { rows.append(row) }
                row = []
            } else {
                field.append(c)
            }
        }
        row.append(field)
        if row != [""] { rows.append(row) }
        return rows
    }
}

extension LedgerBook {

    // MARK: CSV

    public func exportCSV(ledgerId: String, from: CivilDate? = nil, to: CivilDate? = nil) -> String {
        let ledgerName = ledgers.first { $0.id == ledgerId }?.name ?? ""
        let accountNames = Dictionary(accounts.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let categoryById = Dictionary(categories.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var running = Dictionary(accounts.map { ($0.id, $0.openingMinor) }, uniquingKeysWith: { a, _ in a })
        var lines = [SMBCSV.headers.joined(separator: ",")]
        let ordered = transactions.filter { $0.ledgerId == ledgerId }
            .sorted { ($0.dayKey, $0.time ?? "") < ($1.dayKey, $1.time ?? "") }
        func major(_ minor: MinorAmount) -> String {
            let m = minor.magnitude
            return (minor < 0 ? "-" : "") + "\(m / 100)" + (m % 100 == 0 ? "" : String(format: ".%02d", Int(m % 100)))
        }
        for tx in ordered {
            // A transfer is written as SMB's two legs: out (negative) then in (positive).
            var legs: [(String, MinorAmount)] = [(tx.accountId, tx.amountMinor)]
            if tx.kind == .transfer, let peer = tx.peerAccountId {
                legs = [(tx.accountId, -tx.amountMinor), (peer, tx.peerAmountMinor ?? tx.amountMinor)]
            }
            // Balances run over everything; only the chosen days are written.
            let day = CivilDate(dayKey: tx.dayKey)
            let wanted = day.map { d in (from.map { d >= $0 } ?? true) && (to.map { d <= $0 } ?? true) } ?? true
            for (accountId, amount) in legs {
                running[accountId] = saturatingAdd(running[accountId] ?? 0, amount)
                guard wanted else { continue }
                let category = categoryById[tx.categoryId]
                let type = [.expense: "支出", .income: "收入", .transfer: "轉帳", .adjust: "調整"][tx.kind] ?? "調整"
                let currency = accounts.first { $0.id == accountId }?.currencyCode ?? Self.baseCurrency
                let rate = currency == Self.baseCurrency ? "1" : (tx.rate ?? self.rate(of: currency)).map { String($0) } ?? ""
                let row = [type, "\(tx.dayKey) \(tx.time ?? "00:00")", accountNames[accountId] ?? "", ledgerName, currency,
                           major(amount), major(running[accountId] ?? 0),
                           category?.group ?? category?.name ?? "", category?.group == nil ? "" : category?.name ?? "",
                           AddonNote.strip(tx.note), AddonNote.summary(tx.note), "", "", "", rate]
                lines.append(row.map(SMBCSV.escape).joined(separator: ","))
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Imports SMB-format CSV into one ledger. Missing accounts and categories are created by name.
    public mutating func importCSV(_ text: String, ledgerId: String) throws -> ImportReport {
        guard ledgers.contains(where: { $0.id == ledgerId }) else { throw LedgerBookError.notFound("帳本") }
        let rows = SMBCSV.parse(text)
        guard rows.count >= 2 else { throw StrawCoreError("CSV 至少需要標題與一筆資料") }
        let header = rows[0].map { $0.trimmingCharacters(in: .whitespaces) }
        if header.contains("group_name") || header.contains("amount_minor") {
            return try importRawCSV(header: header, rows: Array(rows.dropFirst()), ledgerId: ledgerId)
        }
        for required in ["類型", "記帳時間", "交易帳戶", "交易金額"] where !header.contains(required) {
            throw StrawCoreError("CSV 缺少欄位：\(required)")
        }
        var report = ImportReport()
        var pendingOut: (account: String, amount: MinorAmount, day: String, time: String?, note: String)?
        func value(_ row: [String], _ name: String) -> String {
            guard let i = header.firstIndex(of: name), i < row.count else { return "" }
            return row[i].trimmingCharacters(in: .whitespaces)
        }
        func account(_ name: String, currency: String, rate: Double?) throws -> String {
            if let found = accounts.first(where: { $0.ledgerId == ledgerId && $0.name == name && $0.deleted != true }) { return found.id }
            report.accounts += 1
            let id = try addAccount(ledgerId: ledgerId, name: name).id
            if currency.count == 3, currency != Self.baseCurrency,
               let index = accounts.firstIndex(where: { $0.id == id }) {
                accounts[index].currency = currency
                if let rate, self.rate(of: currency) == nil { try? setRate(currency: currency, rate: rate) }
            }
            return id
        }
        for row in rows.dropFirst() {
            let type = value(row, "類型")
            let (day, time) = Self.localDayTime(value(row, "記帳時間"))
            let accountName = value(row, "交易帳戶")
            guard let major = Double(value(row, "交易金額").replacingOccurrences(of: ",", with: "")),
                  let minor = try? Minor.normalize(major * 100), minor != 0, minor.magnitude <= UInt64(Self.maxAmountMinor),
                  let dayKey = day, !accountName.isEmpty, ["支出", "收入", "轉帳", "調整"].contains(type) else {
                report.skipped += 1
                continue
            }
            let currency = value(row, SMBCSV.headers[4]).uppercased()
            let rate = Double(value(row, SMBCSV.headers[SMBCSV.headers.count - 1])).flatMap { $0 > 0 ? $0 : nil }
            let accountId = try account(accountName, currency: currency, rate: rate)
            let note = value(row, "備註")
            var categoryId = ""
            if type == "支出" || type == "收入" {
                let primary = value(row, "一級分類"), secondary = value(row, "二級分類")
                let name = secondary.isEmpty ? (primary.isEmpty ? "其他" : primary) : secondary
                let kind: CategoryKind = type == "收入" ? .income : .expense
                if let found = categories.first(where: { $0.ledgerId == ledgerId && $0.name == name && $0.kind == kind && $0.deleted != true }) {
                    categoryId = found.id
                } else {
                    let added = try addCategory(ledgerId: ledgerId, name: name, kind: kind)
                    categoryId = added.id
                    if !secondary.isEmpty, let i = categories.firstIndex(where: { $0.id == added.id }) {
                        categories[i].group = primary
                    }
                }
            }
            if type == "轉帳" {
                if minor < 0 {
                    if pendingOut != nil { report.skipped += 1 }
                    pendingOut = (accountId, -minor, dayKey, time, note)
                } else if let out = pendingOut, out.account != accountId {
                    append(Transaction(id: UUID().uuidString, ledgerId: ledgerId, accountId: out.account, categoryId: "",
                                       kind: .transfer, amountMinor: minor, dayKey: out.day, note: out.note,
                                       time: out.time, peerAccountId: accountId))
                    if out.amount != minor {   // fee or rounding stays on the source account
                        append(Transaction(id: UUID().uuidString, ledgerId: ledgerId, accountId: out.account,
                                           categoryId: "", kind: .adjust, amountMinor: minor - out.amount,
                                           dayKey: out.day, note: "轉帳手續費"))
                    }
                    pendingOut = nil
                    report.transactions += 1
                } else {
                    report.skipped += 1
                }
                continue
            }
            let kind: TransactionKind = type == "支出" ? .expense : type == "收入" ? .income : .adjust
            var entry = Transaction(id: UUID().uuidString, ledgerId: ledgerId, accountId: accountId, categoryId: categoryId,
                                    kind: kind, amountMinor: minor, dayKey: dayKey, note: note, time: time)
            if currency.count == 3 && currency != Self.baseCurrency { entry.rate = rate }
            append(entry)
            report.transactions += 1
        }
        if pendingOut != nil { report.skipped += 1 }
        return report
    }

    /// "yyyy-MM-dd HH:mm..." is taken literally; ISO timestamps with a zone are converted to local time.
    static func localDayTime(_ raw: String, timeZone: TimeZone = .current) -> (String?, String?) {
        let text = raw.replacingOccurrences(of: "/", with: "-")
        if text.hasSuffix("Z") || text.dropFirst(19).contains(where: { $0 == "+" || $0 == "-" }) {
            let parser = ISO8601DateFormatter()
            parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            var date = parser.date(from: text)
            if date == nil {
                parser.formatOptions = [.withInternetDateTime]
                date = parser.date(from: text)
            }
            if let date {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = timeZone
                let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
                return (CivilDate(year: c.year!, month: c.month!, day: c.day!).description,
                        String(format: "%02d:%02d", c.hour!, c.minute!))
            }
        }
        let day = String(text.prefix(10))
        guard CivilDate(dayKey: day) != nil else { return (nil, nil) }
        let rest = text.dropFirst(11).prefix(5)
        return (day, rest.count == 5 && rest.contains(":") ? String(rest) : nil)
    }

    // MARK: SMB JSON backup

    /// Adds every ledger of an SMB JSON backup as a new ledger. Accounts, categories and transactions only.
    public mutating func importSMBBackup(_ data: Data, timeZone: TimeZone = .current) throws -> ImportReport {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw StrawCoreError("不是有效的 JSON 檔")
        }
        let payloads = (root["ledgers"] as? [[String: Any]]) ?? [root]
        var copy = self
        var report = ImportReport()
        for payload in payloads {
            guard let tables = payload["tables"] as? [String: Any],
                  let ledgerRow = (tables["ledgers"] as? [[String: Any]])?.first else {
                throw StrawCoreError("這不是 StrawMoneyBook 的 JSON 備份")
            }
            try copy.importSMBLedger(ledgerRow, tables: tables, timeZone: timeZone, report: &report)
        }
        self = copy
        return report
    }

    private mutating func importSMBLedger(_ ledgerRow: [String: Any], tables: [String: Any], timeZone: TimeZone,
                                          report: inout ImportReport) throws {
        func rows(_ name: String) -> [[String: Any]] {
            ((tables[name] as? [[String: Any]]) ?? []).filter { !($0["deleted_at"] is String) }
        }
        func text(_ row: [String: Any], _ key: String) -> String { row[key] as? String ?? "" }
        func int(_ row: [String: Any], _ key: String) -> Int64? { (row[key] as? NSNumber)?.int64Value }
        func flag(_ row: [String: Any], _ key: String) -> Bool? { int(row, key).map { $0 != 0 } }

        let ledgerId = UUID().uuidString
        let name = text(ledgerRow, "name")
        _ = try addLedger(id: ledgerId, name: name.isEmpty ? "SMB 匯入" : name)
        seedDefaults(ledgerId: ledgerId, categories: false)
        report.ledgers += 1

        let accountGroups = Dictionary(rows("account_groups").map { (text($0, "id"), text($0, "name")) },
                                       uniquingKeysWith: { a, _ in a })
        var accountIds: [String: String] = [:]
        // SMB shows accounts and groups in `sort_order`.
        func sorted(_ name: String) -> [[String: Any]] {
            rows(name).enumerated()
                .sorted { (int($0.element, "sort_order") ?? 0, $0.offset) < (int($1.element, "sort_order") ?? 0, $1.offset) }
                .map(\.element)
        }
        setAccountGroupOrder(ledgerId: ledgerId, sorted("account_groups").map { text($0, "name") })
        for row in sorted("accounts") {
            let id = UUID().uuidString
            let currency = text(row, "currency_code").uppercased()
            accountIds[text(row, "id")] = id
            append(Account(
                id: id, ledgerId: ledgerId, name: text(row, "name"), openingMinor: int(row, "opening_balance_minor") ?? 0,
                kind: text(row, "account_kind") == "credit" ? .credit : .cash,
                group: accountGroups[text(row, "group_id")],
                includeInAssets: flag(row, "include_in_assets"),
                includeInGroupStatistics: flag(row, "include_in_group_statistics"),
                creditLimitMinor: int(row, "credit_limit_minor").flatMap { $0 > 0 ? $0 : nil },
                closeDay: (int(row, "statement_close_day") ?? (text(row, "account_kind") == "credit"
                    ? int(row, "repayment_reminder_day") : nil)).map(Int.init),
                dueDay: (int(row, "payment_due_day") ?? (text(row, "account_kind") == "credit"
                    ? int(row, "repayment_reminder_day") : nil)).map(Int.init),
                archived: flag(row, "is_archived"),
                currency: currency.count == 3 && currency != Self.baseCurrency ? currency : nil,
                icon: SMBIcon.name(text(row, "icon"))))
            report.accounts += 1
        }

        let categoryGroups = Dictionary(rows("category_groups").map { (text($0, "id"), text($0, "name")) },
                                        uniquingKeysWith: { a, _ in a })
        var categoryIds: [String: String] = [:]
        /// SMB `both` categories (投資損益) become one category per direction.
        var incomeTwins: [String: String] = [:]
        for row in sorted("categories") {
            let id = UUID().uuidString
            categoryIds[text(row, "id")] = id
            append(LedgerCategory(
                id: id, ledgerId: ledgerId, name: text(row, "name"),
                kind: text(row, "kind") == "income" ? .income : .expense,
                icon: SMBIcon.name(text(row, "icon")),
                group: categoryGroups[text(row, "group_id")], archived: flag(row, "is_archived"),
                defaultReimbursable: flag(row, "default_is_reimbursable"),
                defaultInBudget: flag(row, "default_include_in_budget"),
                defaultInAnalysis: flag(row, "default_include_in_analysis")))
            if text(row, "kind") == "both" {
                let twin = UUID().uuidString
                incomeTwins[text(row, "id")] = twin
                append(LedgerCategory(
                    id: twin, ledgerId: ledgerId, name: text(row, "name"), kind: .income,
                    icon: SMBIcon.name(text(row, "icon")),
                    group: categoryGroups[text(row, "group_id")], archived: flag(row, "is_archived")))
            }
        }

        let smb = SMBTables(tables: tables, timeZone: timeZone)
        let links = SMBLinks(smb)
        var transactionIds: [String: String] = [:]

        // SMB stores a transfer as two legs sharing transfer_group_id.
        var legs: [String: [[String: Any]]] = [:]
        for row in rows("transactions") {
            let type = text(row, "type")
            if type == "transfer" {
                let group = text(row, "transfer_group_id")
                legs[group.isEmpty ? text(row, "id") : group, default: []].append(row)
                continue
            }
            let (day, time) = Self.localDayTime(text(row, "occurred_at"), timeZone: timeZone)
            guard let accountId = accountIds[text(row, "account_id")], let amount = int(row, "amount_minor"),
                  let dayKey = day else {
                report.skipped += 1
                continue
            }
            let category = (type == "income" ? incomeTwins[text(row, "category_id")] : nil)
                ?? categoryIds[text(row, "category_id")] ?? ""
            // Entries typed by hand stay income or expense without a category; generated ones become adjustments.
            let byHand = ["", "manual", "import", "recurring"].contains(text(row, "origin_type"))
                && flag(row, "include_in_analysis") != false && links.transactions[text(row, "id")] == nil
            let counts = !category.isEmpty || byHand
            let kind: TransactionKind = type == "expense" && counts ? .expense
                : type == "income" && counts ? .income : .adjust
            let newId = links.transactions[text(row, "id")] ?? UUID().uuidString
            transactionIds[text(row, "id")] = newId
            append(Transaction(
                id: newId, ledgerId: ledgerId, accountId: accountId, categoryId: kind == .adjust ? "" : category,
                kind: kind, amountMinor: amount, dayKey: dayKey, note: text(row, "note"), time: time,
                includeInBudget: flag(row, "include_in_budget"), includeInAnalysis: flag(row, "include_in_analysis"),
                isReimbursable: flag(row, "is_reimbursable")))
            report.transactions += 1
        }
        for group in legs.values {
            let out = group.first { (int($0, "amount_minor") ?? 0) < 0 }
            let into = group.first { (int($0, "amount_minor") ?? 0) > 0 }
            if group.count == 2, let out, let into,
               let from = accountIds[text(out, "account_id")], let to = accountIds[text(into, "account_id")],
               let sent = int(out, "amount_minor"), let received = int(into, "amount_minor"),
               case (let day?, let time) = Self.localDayTime(text(out, "occurred_at"), timeZone: timeZone) {
                // Between currencies the two legs are both real amounts, not an amount and a fee.
                let crosses = accounts.first { $0.id == from }?.currencyCode != accounts.first { $0.id == to }?.currencyCode
                append(Transaction(id: UUID().uuidString, ledgerId: ledgerId, accountId: from, categoryId: "",
                                   kind: .transfer, amountMinor: crosses ? abs(sent) : received, dayKey: day,
                                   note: text(out, "note"), time: time, peerAccountId: to,
                                   peerAmountMinor: crosses ? received : nil))
                if !crosses && received + sent != 0 {
                    append(Transaction(id: UUID().uuidString, ledgerId: ledgerId, accountId: from, categoryId: "",
                                       kind: .adjust, amountMinor: received + sent, dayKey: day, note: "轉帳手續費"))
                }
                report.transactions += 1
                continue
            }
            // Unpaired legs keep their balance effect.
            for row in group {
                let (day, time) = Self.localDayTime(text(row, "occurred_at"), timeZone: timeZone)
                guard let accountId = accountIds[text(row, "account_id")], let amount = int(row, "amount_minor"),
                      let dayKey = day else {
                    report.skipped += 1
                    continue
                }
                append(Transaction(id: UUID().uuidString, ledgerId: ledgerId, accountId: accountId, categoryId: "",
                                   kind: .adjust, amountMinor: amount, dayKey: dayKey, note: text(row, "note"), time: time))
                report.transactions += 1
            }
        }

        // SMB links a refund to its source through `external_ref_id`.
        for row in rows("transactions") {
            let note = text(row, "note")
            let categoryName = rows("categories").first { text($0, "id") == text(row, "category_id") }.map { text($0, "name") }
            let isRefund = text(row, "origin_type") == "refund" || categoryName == "退款"
                || note.hasPrefix("退款：") || note.hasPrefix("退款:")
            guard isRefund, let id = transactionIds[text(row, "id")],
                  let source = transactionIds[text(row, "external_ref_id")],
                  let i = transactions.firstIndex(where: { $0.id == id }) else { continue }
            transactions[i].refundOf = source
        }
        // Entries of foreign accounts take the rate known here; others get it when a rate is first set.
        let foreign = Dictionary(accounts.filter { $0.ledgerId == ledgerId && $0.currency != nil }
            .map { ($0.id, $0.currencyCode) }, uniquingKeysWith: { a, _ in a })
        for i in transactions.indices where transactions[i].ledgerId == ledgerId {
            if let code = foreign[transactions[i].accountId] { transactions[i].rate = rate(of: code) }
        }

        importSMBExtras(smb, links: links, ledgerRow: ledgerRow, ledgerId: ledgerId, accounts: accountIds,
                        categories: categoryIds, categoryGroups: categoryGroups, transactionIds: transactionIds,
                        report: &report)
    }
}
