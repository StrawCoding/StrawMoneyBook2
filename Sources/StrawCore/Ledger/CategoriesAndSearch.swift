import Foundation

/// Editable category fields (SMB `SettingsCategoryDetailPage.vue`). Kind is fixed once created.
public struct CategoryProfile: Equatable {
    public var name: String
    public var kind: CategoryKind
    public var group: String
    public var icon: String?
    public var defaultReimbursable: Bool
    public var defaultInBudget: Bool
    public var defaultInAnalysis: Bool

    public init(name: String, kind: CategoryKind, group: String = "", icon: String? = nil,
                defaultReimbursable: Bool = false, defaultInBudget: Bool = true, defaultInAnalysis: Bool = true) {
        self.name = name
        self.kind = kind
        self.group = group
        self.icon = icon
        self.defaultReimbursable = defaultReimbursable
        self.defaultInBudget = defaultInBudget
        self.defaultInAnalysis = defaultInAnalysis
    }
}

extension LedgerCategory {
    public var isArchived: Bool { archived ?? false }

    public var profile: CategoryProfile {
        CategoryProfile(name: name, kind: kind, group: group ?? "", icon: icon,
                        defaultReimbursable: defaultReimbursable ?? false,
                        defaultInBudget: defaultInBudget ?? true, defaultInAnalysis: defaultInAnalysis ?? true)
    }
}

extension LedgerBook {
    /// Case-insensitive match on note, category, account names or amount; optional inclusive day bounds.
    public func search(ledgerId: String, keyword: String, from start: CivilDate? = nil,
                       to end: CivilDate? = nil) -> [Transaction] {
        let needle = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let range = DayRange(start: start ?? CivilDate(year: 1, month: 1, day: 1),
                             end: end ?? CivilDate(year: 9999, month: 12, day: 31))
        let categoryNames = Dictionary(categories.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let accountNames = Dictionary(accounts.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        return transactions(ledgerId: ledgerId, in: range).filter { tx in
            if needle.isEmpty { return true }
            let magnitude = tx.amountMinor == .min ? .max : abs(tx.amountMinor)
            let whole = magnitude / 100, cents = magnitude % 100
            let amount = cents == 0 ? "\(whole)" : "\(whole)." + (cents < 10 ? "0\(cents)" : "\(cents)")
            let fields = [tx.note, categoryNames[tx.categoryId] ?? "", accountNames[tx.accountId] ?? "",
                          tx.peerAccountId.flatMap { accountNames[$0] } ?? "", amount]
            return fields.contains { $0.lowercased().contains(needle) }
        }
    }
}

public enum CalendarGrid {
    /// Cells of a Sunday-first month grid; nil is a blank leading or trailing cell.
    public static func cells(year: Int, month: Int) -> [CivilDate?] {
        let first = CivilDate(year: year, month: month, day: 1)
        // 1970-01-01 (day 0) was a Thursday.
        let lead = ((first.dayNumber + 4) % 7 + 7) % 7
        var cells: [CivilDate?] = Array(repeating: nil, count: lead)
        for day in 1...CivilDate.daysIn(year: year, month: month) {
            cells.append(CivilDate(year: year, month: month, day: day))
        }
        while cells.count % 7 != 0 { cells.append(nil) }
        return cells
    }
}
