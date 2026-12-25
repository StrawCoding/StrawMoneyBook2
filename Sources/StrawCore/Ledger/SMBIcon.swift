/// Category and account icons are stored as SMB's Font Awesome names ("fa-utensils").
public enum SMBIcon {
    /// "fa-solid fa-utensils" (SMB's stored form) → "fa-utensils", when that icon is bundled.
    public static func name(_ value: String) -> String? {
        value.split(separator: " ").map(String.init).first { FAIcons.data[$0] != nil }
    }

    /// SF Symbol names written by earlier StrawMB versions.
    public static func fromSymbol(_ symbol: String) -> String? { symbols[symbol] }

    private static let symbols: [String: String] = [
        "fork.knife": "fa-utensils", "cup.and.saucer.fill": "fa-mug-hot",
        "takeoutbag.and.cup.and.straw.fill": "fa-burger", "fork.knife.circle": "fa-bowl-food",
        "pencil": "fa-wand-magic-sparkles", "book.fill": "fa-book-open", "graduationcap.fill": "fa-graduation-cap",
        "cart.fill": "fa-cart-shopping", "gamecontroller.fill": "fa-gamepad", "lightbulb.fill": "fa-lightbulb",
        "laptopcomputer": "fa-laptop", "tram.fill": "fa-train-subway", "cross.case.fill": "fa-briefcase-medical",
        "person.2.fill": "fa-users", "dollarsign.circle.fill": "fa-sack-dollar",
        "banknote.fill": "fa-hand-holding-dollar", "tag.fill": "fa-tag", "bag.fill": "fa-bag-shopping",
        "gift.fill": "fa-gift", "tv.fill": "fa-tv", "music.note": "fa-music", "car.fill": "fa-car",
        "bicycle": "fa-bicycle", "airplane": "fa-plane", "house.fill": "fa-house", "bolt.fill": "fa-plug",
        "drop.fill": "fa-droplet", "iphone": "fa-mobile-screen-button", "heart.fill": "fa-heart-pulse",
        "pawprint.fill": "fa-paw", "briefcase.fill": "fa-briefcase", "creditcard.fill": "fa-credit-card",
        "building.columns.fill": "fa-building-columns", "wallet.pass.fill": "fa-wallet",
        "bitcoinsign.circle.fill": "fa-coins", "percent": "fa-percent", "wrench.fill": "fa-wrench",
        "chart.line.uptrend.xyaxis": "fa-chart-line", "arrow.left.arrow.right": "fa-arrow-right-arrow-left",
    ]
}
