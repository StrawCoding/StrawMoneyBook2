import Foundation

/// Picks the category of an imported bank entry or invoice. Every condition that is set must hold.
public struct ImportRule: Codable, Equatable, Identifiable {
    public let id: String
    public let ledgerId: String
    /// Matched against the merchant or summary; same 或／和 syntax as `AutoRule`. Empty matches any text.
    public var keyword: String
    /// Range of the amount without its sign.
    public var minMinor: MinorAmount?
    public var maxMinor: MinorAmount?
    /// "HH:mm". A range may pass midnight (22:00–02:00). Entries without a time never match one.
    public var fromTime: String?
    public var toTime: String?
    /// 1 = Monday … 7 = Sunday; nil or empty means every day.
    public var weekdays: [Int]?
    /// Its kind also decides whether the rule is for money out or money in.
    public var categoryId: String

    public init(id: String = UUID().uuidString, ledgerId: String, keyword: String = "", minMinor: MinorAmount? = nil,
                maxMinor: MinorAmount? = nil, fromTime: String? = nil, toTime: String? = nil, weekdays: [Int]? = nil,
                categoryId: String) {
        self.id = id
        self.ledgerId = ledgerId
        self.keyword = keyword
        self.minMinor = minMinor
        self.maxMinor = maxMinor
        self.fromTime = fromTime
        self.toTime = toTime
        self.weekdays = weekdays
        self.categoryId = categoryId
    }

    func matches(text: String, amount: MinorAmount, dayKey: String, time: String?) -> Bool {
        if !keyword.isEmpty {
            let probe = AutoRule(ledgerId: ledgerId, keyword: keyword)
            if probe.match(AutoRule.compact(text)) == nil { return false }
        }
        if let minMinor, amount < minMinor { return false }
        if let maxMinor, amount > maxMinor { return false }
        if fromTime != nil || toTime != nil {
            guard let time else { return false }
            let from = fromTime ?? "00:00", to = toTime ?? "23:59"
            let inside = from <= to ? (time >= from && time <= to) : (time >= from || time <= to)
            if !inside { return false }
        }
        if let weekdays, !weekdays.isEmpty {
            guard let day = CivilDate(dayKey: dayKey) else { return false }
            // 2024-01-01 was a Monday.
            let offset = day.dayNumber - CivilDate(year: 2024, month: 1, day: 1).dayNumber
            if !weekdays.contains((offset % 7 + 7) % 7 + 1) { return false }
        }
        return true
    }
}

extension LedgerBook {
    public mutating func saveImportRule(_ rule: ImportRule) throws {
        var rule = rule
        rule.keyword = rule.keyword.trimmingCharacters(in: .whitespaces)
        guard categories.contains(where: { $0.id == rule.categoryId && $0.ledgerId == rule.ledgerId }) else {
            throw LedgerBookError.notFound("分類")
        }
        if let low = rule.minMinor, let high = rule.maxMinor, low > high { throw StrawCoreError("最低金額不能大於最高金額") }
        var list = importRules ?? []
        if let i = list.firstIndex(where: { $0.id == rule.id }) { list[i] = rule } else { list.append(rule) }
        importRules = list
    }

    public mutating func deleteImportRule(id: String) { importRules = (importRules ?? []).filter { $0.id != id } }

    /// Moves a rule one place up among its ledger's rules; earlier rules win.
    public mutating func raiseImportRule(id: String) {
        guard var list = importRules, let i = list.firstIndex(where: { $0.id == id }),
              let above = list[..<i].lastIndex(where: { $0.ledgerId == list[i].ledgerId }) else { return }
        list.swapAt(i, above)
        importRules = list
    }

    /// The first import rule that fits; otherwise a keyword rule of 智慧記帳; otherwise what `model`
    /// (learned from earlier entries) is confident of; otherwise nil.
    public func importCategory(ledgerId: String, kind: CategoryKind, amountMinor: MinorAmount, text: String,
                               dayKey: String, time: String?, accountId: String = "",
                               model: CategoryModel? = nil) -> String? {
        func usable(_ id: String) -> Bool {
            categories.contains { $0.id == id && $0.ledgerId == ledgerId && $0.kind == kind && $0.archived != true }
        }
        let amount = abs(amountMinor)
        for rule in importRules ?? [] where rule.ledgerId == ledgerId && usable(rule.categoryId) {
            if rule.matches(text: text, amount: amount, dayKey: dayKey, time: time) { return rule.categoryId }
        }
        if let id = matchingRule(text, ledgerId: ledgerId)?.categoryId, usable(id) { return id }
        if let guess = model?.guess(CategoryModel.Entry(text: text, amountMinor: amountMinor, dayKey: dayKey,
                                                      time: time, accountId: accountId)),
           guess.confidence >= CategoryModel.threshold, usable(guess.categoryId) { return guess.categoryId }
        // Learning switched on (a model was given) but nothing learned fits: the shipped model.
        if model != nil {
            return SeedModel.category(of: text, kind: kind, among: categories.filter { $0.ledgerId == ledgerId })
        }
        return nil
    }
}
