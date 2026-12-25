import SwiftUI

/// SMB `theme.service.js` colour schemes (same ids, names and hex values).
struct Theme: Identifiable, Equatable {
    let id: String
    let name: String
    let dark: Bool
    let bg: Color
    let card: Color
    let primary: Color
    let secondary: Color
    let text: Color
    let muted: Color
    let danger: Color
    let ok: Color
    let button: Color
    let input: Color

    private init(_ id: String, _ name: String, dark: Bool, _ bg: UInt32, _ card: UInt32, _ primary: UInt32,
                 _ secondary: UInt32, _ text: UInt32, _ muted: UInt32, _ danger: UInt32, _ ok: UInt32,
                 _ button: UInt32, _ input: UInt32) {
        self.id = id
        self.name = name
        self.dark = dark
        self.bg = Color(hex: bg)
        self.card = Color(hex: card)
        self.primary = Color(hex: primary)
        self.secondary = Color(hex: secondary)
        self.text = Color(hex: text)
        self.muted = Color(hex: muted)
        self.danger = Color(hex: danger)
        self.ok = Color(hex: ok)
        self.button = Color(hex: button)
        self.input = Color(hex: input)
    }

    static let defaultID = "charcoal"
    static let all: [Theme] = [
        Theme("charcoal", "高級炭灰", dark: true, 0x121212, 0x242424, 0xffc107, 0x81c784, 0xeeeeee, 0xb0b0b0, 0xef9a9a, 0x81c784, 0x303030, 0x1f1f1f),
        Theme("deep-ocean", "深海靜謐", dark: true, 0x0f172a, 0x1e293b, 0x38bdf8, 0xfacc15, 0xf1f5f9, 0x94a3b8, 0xff8a80, 0x4ade80, 0x1b2b47, 0x162338),
        Theme("midnight-forest", "森林暗夜", dark: true, 0x051814, 0x112520, 0x66d9a6, 0xffd54f, 0xe0f2f1, 0x9dc5be, 0xff8a80, 0x66d9a6, 0x14312a, 0x0f2923),
        Theme("morning-dew", "晨露青禾", dark: false, 0xf0f9ff, 0xffffff, 0x14b8a6, 0x84cc16, 0x334155, 0x64748b, 0xdc2626, 0x16a34a, 0xffffff, 0xffffff),
        Theme("sunny-harvest", "日暖豐收", dark: false, 0xfefce8, 0xffffff, 0xf59e0b, 0x10b981, 0x1f2937, 0x6b7280, 0xdc2626, 0x16a34a, 0xffffff, 0xffffff),
        Theme("modern-mint", "科技森綠", dark: false, 0xf3f4f6, 0xffffff, 0x0ea5e9, 0x22c55e, 0x111827, 0x6b7280, 0xdc2626, 0x16a34a, 0xffffff, 0xffffff),
    ]

    static func named(_ id: String) -> Theme { all.first { $0.id == id } ?? all[0] }

    /// Text colour on top of `primary`.
    var onPrimary: Color { dark ? bg : .white }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255, opacity: 1)
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme.all[0]
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// Rounded SMB "island" card.
struct Card<Content: View>: View {
    @Environment(\.theme) private var theme
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(theme.card))
    }
}
