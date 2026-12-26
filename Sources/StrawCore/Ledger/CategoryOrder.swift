extension LedgerBook {
    /// Puts the listed categories in this order and group (empty = none). The list order is the
    /// display order everywhere; categories not listed keep their places.
    public mutating func arrangeCategories(ledgerId: String, _ order: [(id: String, group: String)]) {
        var byId: [String: LedgerCategory] = [:]
        for category in categories where category.ledgerId == ledgerId { byId[category.id] = category }
        var moved: [LedgerCategory] = []
        for item in order {
            guard var category = byId.removeValue(forKey: item.id) else { continue }
            category.group = item.group.isEmpty ? nil : item.group
            moved.append(category)
        }
        let ids = Set(moved.map(\.id))
        var next = moved.makeIterator()
        categories = categories.map { ids.contains($0.id) && $0.ledgerId == ledgerId ? next.next()! : $0 }
    }

    /// Renames a group of one kind, archived categories included. An existing name merges the two.
    public mutating func renameCategoryGroup(ledgerId: String, kind: CategoryKind, from old: String, to new: String) {
        let name = new.trimmingCharacters(in: .whitespacesAndNewlines)
        for index in categories.indices where categories[index].ledgerId == ledgerId
            && categories[index].kind == kind && (categories[index].group ?? "") == old {
            categories[index].group = name.isEmpty ? nil : name
        }
    }
}
