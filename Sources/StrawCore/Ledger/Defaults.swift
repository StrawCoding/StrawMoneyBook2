import Foundation

/// SMB `seed.service.js` and `addon-template.service.js` zh-TW defaults. Icons are SMB's Font Awesome names.
public enum LedgerDefaults {
    public static let categories: [(name: String, kind: CategoryKind, group: String, icon: String)] = [
        ("飲食", .expense, "飲食", "fa-utensils"), ("早餐", .expense, "飲食", "fa-mug-hot"),
        ("午餐", .expense, "飲食", "fa-burger"), ("晚餐", .expense, "飲食", "fa-bowl-food"),
        ("文具", .expense, "教育", "fa-wand-magic-sparkles"), ("書本", .expense, "教育", "fa-book-open"),
        ("學費", .expense, "教育", "fa-graduation-cap"), ("購物", .expense, "購物", "fa-cart-shopping"),
        ("娛樂", .expense, "購物", "fa-gamepad"), ("生活用品", .expense, "購物", "fa-lightbulb"),
        ("電子工具", .expense, "購物", "fa-laptop"), ("交通", .expense, "其他", "fa-train-subway"),
        ("醫療", .expense, "其他", "fa-briefcase-medical"), ("請客", .expense, "其他", "fa-users"),
        ("薪資", .income, "收入", "fa-sack-dollar"), ("零用錢", .income, "收入", "fa-hand-holding-dollar"),
    ]

    public static let addons: [(name: String, isMinus: Bool)] = [
        ("優惠", true), ("手續費", false), ("運費", false), ("稅金", false), ("四捨五入調整", false), ("折價券", true),
    ]
}

extension LedgerBook {
    /// Adds whichever default categories and add-on items the ledger does not have by name.
    public mutating func seedDefaults(ledgerId: String, categories seedCategories: Bool = true) {
        if seedCategories {
            for item in LedgerDefaults.categories
            where !categories.contains(where: { $0.ledgerId == ledgerId && $0.name == item.name && $0.kind == item.kind }) {
                append(LedgerCategory(id: UUID().uuidString, ledgerId: ledgerId, name: item.name, kind: item.kind,
                                      icon: item.icon, group: item.group))
            }
        }
        var list = addons ?? []
        if !list.contains(where: { $0.ledgerId == ledgerId }) {
            list += LedgerDefaults.addons.map {
                AddonTemplate(id: UUID().uuidString, ledgerId: ledgerId, name: $0.name, amountMinor: 0, isMinus: $0.isMinus)
            }
            addons = list
        }
    }

    /// Renames the seeded categories, groups and add-on items of a new ledger into the display language.
    public mutating func renameSeeded(ledgerId: String, _ translate: (String) -> String) {
        for i in categories.indices where categories[i].ledgerId == ledgerId {
            categories[i].name = translate(categories[i].name)
            categories[i].group = categories[i].group.map(translate)
        }
        var list = addons ?? []
        for i in list.indices where list[i].ledgerId == ledgerId { list[i].name = translate(list[i].name) }
        if !list.isEmpty { addons = list }
    }

    /// Runs once for files written before format 7. Ledgers made by the very first build had only
    /// three bare categories, so they get the full default set; other ledgers keep their categories.
    public mutating func upgradeDefaults() {
        guard version < 7 else { return }
        for ledger in ledgers {
            let own = categories.filter { $0.ledgerId == ledger.id }
            let isFirstBuild = own.contains { $0.name == "餐飲" && $0.icon == nil }
                && own.contains { $0.name == "薪水" && $0.icon == nil }
            seedDefaults(ledgerId: ledger.id, categories: own.isEmpty || isFirstBuild)
        }
        version = Self.currentVersion
    }

    /// Finds a category by name, creating it when missing.
    mutating func ensureCategory(ledgerId: String, name: String, kind: CategoryKind, icon: String) -> String {
        if let found = categories.first(where: { $0.ledgerId == ledgerId && $0.name == name && $0.kind == kind && $0.deleted != true }) {
            return found.id
        }
        let category = LedgerCategory(id: UUID().uuidString, ledgerId: ledgerId, name: name, kind: kind, icon: icon,
                                      group: kind == .income ? "收入" : "其他")
        append(category)
        return category.id
    }
}
