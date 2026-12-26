import Foundation

/// An add-on a rule puts on the entry.
public struct RuleAddon: Codable, Equatable {
    public var name: String
    public var amountMinor: MinorAmount
    public var isMinus: Bool

    public init(name: String, amountMinor: MinorAmount, isMinus: Bool) {
        self.name = name
        self.amountMinor = amountMinor
        self.isMinus = isMinus
    }
}

/// SMB auto-fill rule (`auto-fill-rule.service.js`): text matching `keyword` fills the other fields.
/// An empty or nil field keeps whatever was recognised.
public struct AutoRule: Codable, Equatable, Identifiable {
    public let id: String
    public let ledgerId: String
    /// Plain text, or several joined with 或／or／| (any) and 和／且／and／& (all).
    public var keyword: String
    public var categoryId: String
    public var accountId: String?
    /// nil on rules saved before types existed: they follow their category's kind.
    public var type: TransactionKind? = nil
    public var peerAccountId: String? = nil
    public var amountMinor: MinorAmount? = nil
    public var note: String? = nil
    public var reimbursable: Bool? = nil
    public var addons: [RuleAddon]? = nil

    public init(id: String = UUID().uuidString, ledgerId: String, keyword: String, categoryId: String = "",
                accountId: String? = nil, type: TransactionKind? = nil, peerAccountId: String? = nil,
                amountMinor: MinorAmount? = nil, note: String? = nil, reimbursable: Bool? = nil,
                addons: [RuleAddon]? = nil) {
        self.id = id
        self.ledgerId = ledgerId
        self.keyword = keyword
        self.categoryId = categoryId
        self.accountId = accountId
        self.type = type
        self.peerAccountId = peerAccountId
        self.amountMinor = amountMinor
        self.note = note
        self.reimbursable = reimbursable
        self.addons = addons
    }

    /// Where the keyword expression matched and how much of it; nil when it does not.
    func match(_ compact: String) -> (index: Int, score: Int)? {
        func split(_ text: String, _ pattern: String) -> [String] {
            text.replacingOccurrences(of: pattern, with: "\n", options: [.regularExpression, .caseInsensitive])
                .components(separatedBy: "\n")
        }
        var best: (index: Int, score: Int)?
        for group in split(keyword, "\\s*(?:\\bor\\b|\\|\\||\\||或者|或)\\s*") {
            let tokens = split(group, "\\s*(?:\\band\\b|&&|&|且|並且|并且|和|與)\\s*")
                .map(AutoRule.compact).filter { !$0.isEmpty }
            let places = tokens.compactMap { compact.range(of: $0)?.lowerBound.utf16Offset(in: compact) }
            guard !tokens.isEmpty, places.count == tokens.count, let index = places.min() else { continue }
            let score = tokens.reduce(0) { $0 + $1.count }
            if best == nil || index < best!.index || (index == best!.index && score > best!.score) {
                best = (index, score)
            }
        }
        return best
    }

    static func compact(_ text: String) -> String { text.lowercased().filter { !$0.isWhitespace } }
}

extension LedgerBook {
    public mutating func saveRule(_ rule: AutoRule) throws {
        var rule = rule
        rule.keyword = try Self.cleanName(rule.keyword)
        let transfer = rule.type == .transfer
        if transfer { rule.categoryId = "" }
        if !rule.categoryId.isEmpty {
            guard let category = categories.first(where: { $0.id == rule.categoryId && $0.ledgerId == rule.ledgerId }) else {
                throw LedgerBookError.notFound("分類")
            }
            if let type = rule.type, (category.kind == .income) != (type == .income) {
                throw LedgerBookError.kindMismatch(category: category.kind, transaction: type)
            }
        }
        let own = Set(accounts.filter { $0.ledgerId == rule.ledgerId }.map(\.id))
        for id in [rule.accountId, rule.peerAccountId].compactMap({ $0 }) where !own.contains(id) {
            throw LedgerBookError.notFound("帳戶")
        }
        if !transfer { rule.peerAccountId = nil }
        if rule.type != nil && rule.type != .expense { rule.reimbursable = nil }
        if let amount = rule.amountMinor {
            guard amount <= Self.maxAmountMinor else { throw LedgerBookError.amountTooLarge }
            if amount <= 0 { rule.amountMinor = nil }
        }
        rule.addons = rule.addons.map { $0.filter { !$0.name.isEmpty && $0.amountMinor > 0 } }
        var list = autoRules ?? []
        if let i = list.firstIndex(where: { $0.id == rule.id }) { list[i] = rule } else { list.append(rule) }
        autoRules = list
    }

    public mutating func saveRule(id: String = UUID().uuidString, ledgerId: String, keyword: String,
                                  categoryId: String, accountId: String?) throws {
        try saveRule(AutoRule(id: id, ledgerId: ledgerId, keyword: keyword, categoryId: categoryId, accountId: accountId))
    }

    public mutating func deleteRule(id: String) { autoRules = (autoRules ?? []).filter { $0.id != id } }

    /// The rule matching earliest in the text, then the one matching the most characters.
    public func matchingRule(_ text: String, ledgerId: String) -> AutoRule? {
        let compact = AutoRule.compact(text)
        var best: (rule: AutoRule, index: Int, score: Int)?
        for rule in autoRules ?? [] where rule.ledgerId == ledgerId {
            guard let found = rule.match(compact) else { continue }
            if best == nil || found.index < best!.index || (found.index == best!.index && found.score > best!.score) {
                best = (rule, found.index, found.score)
            }
        }
        return best?.rule
    }
}
