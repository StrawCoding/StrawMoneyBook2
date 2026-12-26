import Foundation

/// One entry understood from free text. The user reviews it before it is saved.
public struct TextDraft: Equatable, Identifiable {
    public let id: String
    public var kind: TransactionKind
    public var amountMinor: MinorAmount
    public var dayKey: String
    public var accountId: String
    public var peerAccountId: String?
    public var categoryId: String
    public var note: String
    public var includeInBudget = true
    public var includeInAnalysis = true
    public var isReimbursable = false
}

extension LedgerBook {
    /// Offline rule parser for text bookkeeping (SMB `ai-bookkeeping.service.js`, without the model).
    /// Each line or "；"-separated part becomes at most one draft; parts without an amount are dropped.
    public func parseEntries(_ text: String, ledgerId: String, today: CivilDate) -> [TextDraft] {
        text.components(separatedBy: CharacterSet(charactersIn: "\n;；。"))
            .compactMap { parseEntry($0, ledgerId: ledgerId, today: today) }
    }

    private func parseEntry(_ raw: String, ledgerId: String, today: CivilDate) -> TextDraft? {
        var text = raw.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        let original = text

        func take(_ pattern: String) -> [String]? {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let whole = Range(match.range, in: text) else { return nil }
            let groups = (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
            text.replaceSubrange(whole, with: " ")
            return groups
        }

        _ = take("\\d{1,2}[:：]\\d{2}")
        var day = today
        if let g = take("(\\d{4})年(\\d{1,2})月(\\d{1,2})(?:日|號)?"),
           let d = CivilDate(dayKey: String(format: "%04d-%02d-%02d", Int(g[1]) ?? 0, Int(g[2]) ?? 0, Int(g[3]) ?? 0)) {
            day = d
        } else if let g = take("(\\d{4})[-/](\\d{1,2})[-/](\\d{1,2})"),
           let d = CivilDate(dayKey: String(format: "%04d-%02d-%02d", Int(g[1]) ?? 0, Int(g[2]) ?? 0, Int(g[3]) ?? 0)) {
            day = d
        } else if let g = take("(\\d{1,2})(?:月|/)(\\d{1,2})(?:日|號)?"),
                  let d = CivilDate(dayKey: String(format: "%04d-%02d-%02d", today.year, Int(g[1]) ?? 0, Int(g[2]) ?? 0)) {
            day = d
        } else if take("大後天") != nil {
            day = today.adding(days: 3)
        } else if take("後天") != nil {
            day = today.adding(days: 2)
        } else if take("明天|明日") != nil {
            day = today.adding(days: 1)
        } else if take("前天") != nil {
            day = today.adding(days: -2)
        } else if take("昨天|昨日|昨晚") != nil {
            day = today.adding(days: -1)
        } else {
            _ = take("今天|今日")
        }

        // Account names are removed before looking for the amount, so "玉山2號" is not read as money.
        let active = accounts.filter { $0.ledgerId == ledgerId && !$0.isArchived }
        var found: [(position: String.Index, account: Account)] = []
        for account in active.sorted(by: { $0.name.count > $1.name.count }) {
            if let range = text.range(of: account.name) {
                found.append((range.lowerBound, account))
                text.replaceSubrange(range, with: String(repeating: " ", count: account.name.count))
            }
        }
        found.sort { $0.position < $1.position }

        let rule = matchingRule(original, ledgerId: ledgerId)
        var parsed: MinorAmount?
        if let amount = Self.amount(in: text), amount.value > 0,
           let value = try? MoneyScale.minor(fromMajor: amount.value) {
            parsed = value
            text.replaceSubrange(amount.range, with: " ")
        }
        guard let minor = parsed ?? rule?.amountMinor, minor <= Self.maxAmountMinor else { return nil }
        let activeIds = Set(active.map(\.id))
        func usableAccount(_ id: String?) -> String? { id.flatMap { activeIds.contains($0) ? $0 : nil } }

        if (found.count >= 2 && original.contains("轉")) || rule?.type == .transfer {
            guard let from = found.first?.account.id ?? usableAccount(rule?.accountId),
                  let to = found.dropFirst().first?.account.id ?? usableAccount(rule?.peerAccountId), from != to
            else { return nil }
            return TextDraft(id: UUID().uuidString, kind: .transfer, amountMinor: minor, dayKey: day.description,
                             accountId: from, peerAccountId: to, categoryId: "", note: rule?.note ?? original)
        }

        let kind: TransactionKind = rule?.type ?? (["收入", "薪水", "薪資", "獎金", "零用錢", "收到", "中獎", "退款", "退費", "退稅", "退貨", "還我"].contains { original.contains($0) }
            ? .income : .expense)
        let wanted: CategoryKind = kind == .income ? .income : .expense
        let usable = categories.filter { $0.ledgerId == ledgerId && $0.kind == wanted && !$0.isArchived }
        let note = text.replacingOccurrences(of: "元", with: " ").replacingOccurrences(of: "塊", with: " ")
            .split(separator: " ").joined(separator: " ")
        let history = transactions.filter { $0.ledgerId == ledgerId && $0.kind == kind }.reversed()

        let keywords: [(String, [String])] = [
            ("早餐", ["早餐", "蛋餅", "早點"]), ("午餐", ["午餐", "便當", "中餐"]), ("晚餐", ["晚餐", "宵夜"]),
            ("飲食", ["飲料", "咖啡", "奶茶", "麵", "飯", "吃"]), ("交通", ["公車", "捷運", "火車", "高鐵", "計程車", "加油", "停車"]),
            ("娛樂", ["電影", "遊戲", "唱歌"]), ("醫療", ["看醫生", "掛號", "藥"]), ("文具", ["筆", "文具"]),
            ("書本", ["書", "講義"]), ("薪資", ["薪水", "薪資"]), ("零用錢", ["零用錢"]),
        ]
        var category = usable.first { $0.id == rule?.categoryId }
        if category == nil {
            category = usable.filter { original.contains($0.name) }.max { $0.name.count < $1.name.count }
        }
        if category == nil && !note.isEmpty,
           let id = TextHistory.category(for: note, history: Array(history), allowed: Set(usable.map(\.id)), today: today) {
            category = usable.first { $0.id == id }
        }
        if category == nil {
            for (name, words) in keywords where category == nil && words.contains(where: { original.contains($0) }) {
                category = usable.first { $0.name == name }
            }
        }
        if category == nil { category = usable.first { $0.name == "其他" } ?? usable.first }
        guard let category else { return nil }

        var accountId: String? = found.first?.account.id ?? usableAccount(rule?.accountId)
        if accountId == nil {
            accountId = history.first { $0.categoryId == category.id && activeIds.contains($0.accountId) }?.accountId
                ?? active.first?.id
        }
        guard let accountId else { return nil }
        var total = minor
        var lines = note
        if let extra = rule?.note, !extra.isEmpty, !note.contains(extra) {
            lines = note.isEmpty ? extra : "\(extra) \(note)"
        }
        if let addons = rule?.addons, !addons.isEmpty {
            total = addons.reduce(total) { $0 + ($1.isMinus ? -$1.amountMinor : $1.amountMinor) }
            guard total > 0, total <= Self.maxAmountMinor else { return nil }
            let summary = AddonNote.prefix + addons.map {
                "\($0.name)\($0.isMinus ? "-" : "+")\(String(format: "%.2f", Double($0.amountMinor) / 100))"
            }.joined(separator: "、")
            lines = lines.isEmpty ? summary : lines + "\n" + summary
        }
        // The category's defaults apply here too, as they do when picked by hand.
        let profile = category.profile
        let reimbursable = kind == .expense && (profile.defaultReimbursable || rule?.reimbursable == true)
        return TextDraft(id: UUID().uuidString, kind: kind, amountMinor: total, dayKey: day.description,
                         accountId: accountId, peerAccountId: nil, categoryId: category.id, note: lines,
                         includeInBudget: profile.defaultInBudget && !reimbursable,
                         includeInAnalysis: profile.defaultInAnalysis && !reimbursable, isReimbursable: reimbursable)
    }

    /// The amount in a line: one written with a currency wins, counts such as "2杯" come last,
    /// otherwise the last number. 百/千/萬/k/w scale the number before them (SMB `parseAmountMajor`).
    private static func amount(in text: String) -> (value: Double, range: Range<String.Index>)? {
        let operand = "\\d+(?:,\\d{3})*(?:\\.\\d+)?\\s*[百千萬万kKwW]?"
        let pattern = "(\(operand)(?:\\s*[+*×÷-]\\s*\(operand))*)\\s*(元|塊|圓)?(\\s*[杯個份張本支瓶件次人顆包盒碗])?"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard let best = matches.last(where: { $0.range(at: 2).location != NSNotFound })
                ?? matches.last(where: { $0.range(at: 3).location == NSNotFound }) ?? matches.last,
              let body = Range(best.range(at: 1), in: text), let whole = Range(best.range, in: text) else { return nil }
        var source = String(text[body]).replacingOccurrences(of: ",", with: "")
        let units: [(String, Double)] = [("百", 100), ("千", 1000), ("k", 1000), ("K", 1000),
                                         ("萬", 10_000), ("万", 10_000), ("w", 10_000), ("W", 10_000)]
        for (unit, scale) in units {
            guard let scaled = try? NSRegularExpression(pattern: "(\\d+(?:\\.\\d+)?)\\s*\(unit)") else { continue }
            while let hit = scaled.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)),
                  let range = Range(hit.range, in: source), let number = Range(hit.range(at: 1), in: source),
                  let value = Double(source[number]) {
                source.replaceSubrange(range, with: String(format: "%.2f", value * scale))
            }
        }
        guard let value = AmountExpression.evaluate(AmountExpression.normalizeSource(source)) else { return nil }
        return (value, whole)
    }

    // MARK: - Batch operations

    /// Deletes what may be deleted and returns how many were skipped as managed elsewhere.
    public mutating func deleteTransactions(ids: Set<String>) -> Int {
        defer { for id in ids where !transactions.contains(where: { $0.id == id }) { removeTransaction(id: "refund-\(id)") } }
        var skipped = 0
        for id in ids where (try? deleteTransaction(id: id)) == nil { skipped += 1 }
        return skipped
    }

    /// Moves expenses or incomes of the matching kind to `categoryId`; returns how many were skipped.
    public mutating func recategorize(ids: Set<String>, categoryId: String) throws -> Int {
        guard let category = categories.first(where: { $0.id == categoryId }) else { throw LedgerBookError.notFound("分類") }
        let wanted: TransactionKind = category.kind == .income ? .income : .expense
        var moved = 0
        for i in transactions.indices where ids.contains(transactions[i].id) {
            let tx = transactions[i]
            guard tx.ledgerId == category.ledgerId, tx.kind == wanted, !isManaged(tx.id) else { continue }
            transactions[i].categoryId = categoryId
            moved += 1
        }
        return ids.count - moved
    }

    // MARK: - Account order

    /// Puts the listed accounts in the given order, in the positions they already occupy.
    public mutating func reorderAccounts(_ ids: [String]) {
        let wanted = Set(ids)
        let byId = Dictionary(accounts.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var queue = ids.compactMap { byId[$0] }.makeIterator()
        for i in accounts.indices where wanted.contains(accounts[i].id) {
            if let next = queue.next() { accounts[i] = next }
        }
    }

    // MARK: - Ledgers

    public mutating func renameLedger(id: String, name: String) throws {
        guard let i = ledgers.firstIndex(where: { $0.id == id }) else { throw LedgerBookError.notFound("帳本") }
        ledgers[i].name = try Self.cleanName(name)
    }

    /// Removes a ledger and everything in it. The last ledger cannot be removed.
    public mutating func deleteLedger(id: String) throws {
        guard ledgers.count > 1 else { throw StrawCoreError("至少要保留一個帳本") }
        ledgers.removeAll { $0.id == id }
        accounts.removeAll { $0.ledgerId == id }
        categories.removeAll { $0.ledgerId == id }
        transactions.removeAll { $0.ledgerId == id }
        budgetItems?.removeAll { $0.ledgerId == id }
        subscriptions?.removeAll { $0.ledgerId == id }
        jars?.removeAll { $0.ledgerId == id }
        loans?.removeAll { $0.ledgerId == id }
        claims?.removeAll { $0.ledgerId == id }
        holdings?.removeAll { $0.ledgerId == id }
        budgetPools?.removeAll { $0.ledgerId == id }
        addons?.removeAll { $0.ledgerId == id }
        autoRules?.removeAll { $0.ledgerId == id }
        importRules?.removeAll { $0.ledgerId == id }
        importLog?.removeAll { $0.ledgerId == id }
        advances?.removeAll { $0.ledgerId == id }
        reimbursements?.removeAll { $0.ledgerId == id }
        budgetSaveRules?.removeAll { $0.ledgerId == id }
    }
}
