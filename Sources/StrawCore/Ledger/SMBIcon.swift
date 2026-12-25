import Foundation

/// SMB stores Font Awesome class names; these are the closest SF Symbols (all available on iOS 15).
public enum SMBIcon {
    public static func symbol(_ value: String) -> String? {
        value.split(separator: " ").compactMap { table[String($0)] }.first
    }

    private static let groups: [String: [String]] = [
        "fork.knife": ["utensils", "bowl-food", "burger", "pizza-slice", "ice-cream", "apple-whole", "cake-candles"],
        "cup.and.saucer.fill": ["mug-hot", "coffee", "beer-mug-empty", "champagne-glasses", "bottle-water", "bottle-droplet"],
        "cart.fill": ["cart-shopping", "basket-shopping", "store", "shop"],
        "bag.fill": ["bag-shopping", "shirt"],
        "gift.fill": ["gift"], "scissors": ["scissors"],
        "drop.fill": ["droplet", "soap", "shower"],
        "lightbulb.fill": ["lightbulb"], "bolt.fill": ["plug"],
        "car.fill": ["car", "taxi", "gas-pump"], "bicycle": ["bicycle", "motorcycle"],
        "tram.fill": ["bus", "train", "train-subway"], "airplane": ["plane"], "mappin.circle.fill": ["location-dot"],
        "house.fill": ["house", "house-laptop", "building"], "building.columns.fill": ["building-columns", "landmark"],
        "hammer.fill": ["hammer"], "wrench.fill": ["wrench", "toolbox"], "archivebox.fill": ["box-archive", "vault"],
        "film.fill": ["film"], "gamecontroller.fill": ["gamepad"], "music.note": ["music"], "tv.fill": ["tv"],
        "camera.fill": ["camera"], "paintbrush.fill": ["brush"],
        "sportscourt.fill": ["futbol", "basketball", "baseball", "volleyball", "person-running", "dumbbell"],
        "sun.max.fill": ["sun"], "moon.fill": ["moon"], "briefcase.fill": ["briefcase"],
        "laptopcomputer": ["laptop"], "wifi": ["wifi"], "phone.fill": ["phone"],
        "iphone": ["mobile", "mobile-screen-button"],
        "graduationcap.fill": ["graduation-cap", "school"], "book.fill": ["book", "book-open"],
        "cross.case.fill": ["heart-pulse", "stethoscope", "hospital", "kit-medical", "notes-medical",
                            "briefcase-medical", "house-medical", "tooth", "syringe"],
        "pills.fill": ["pills", "capsules"], "eyeglasses": ["glasses"],
        "person.2.fill": ["users", "user-group", "child", "baby"], "pawprint.fill": ["dog", "cat", "paw", "fish"],
        "leaf.fill": ["seedling", "tree"], "tag.fill": ["tag"], "wand.and.stars": ["wand-magic-sparkles"],
        "banknote.fill": ["money-bill-wave", "money-bill", "money-bill-1-wave", "money-check-dollar", "money-bill-transfer"],
        "dollarsign.circle.fill": ["coins", "sack-dollar", "circle-dollar-to-slot", "piggy-bank", "hand-holding-dollar"],
        "wallet.pass.fill": ["wallet"], "creditcard.fill": ["credit-card"],
        "chart.line.uptrend.xyaxis": ["money-bill-trend-up", "chart-line", "arrow-trend-up"],
        "chart.pie.fill": ["chart-pie"], "percent": ["percent"], "doc.text.fill": ["receipt", "file-invoice-dollar"],
        "calendar": ["calendar-days"], "clock.fill": ["clock-rotate-left"], "ticket.fill": ["ticket"],
        "heart.fill": ["shield-heart"], "lock.fill": ["lock", "key"], "star.fill": ["gem", "crown"],
    ]

    private static let table: [String: String] = Dictionary(
        groups.flatMap { symbol, names in names.map { ("fa-" + $0, symbol) } }, uniquingKeysWith: { first, _ in first })
}
