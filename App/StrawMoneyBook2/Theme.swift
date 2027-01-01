import SwiftUI
import UIKit

/// SMB `theme.service.js` colour schemes (same ids, names and hex values).
struct Theme: Identifiable, Equatable {
    let id: String
    let name: String
    var dark: Bool
    var radius = Theme.defaultRadius
    var bg: Color
    var card: Color
    var primary: Color
    let secondary: Color
    var text: Color
    var muted: Color
    var danger: Color
    var ok: Color
    var button: Color
    var input: Color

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
    static let defaultRadius = 18.0
    static let all: [Theme] = [
        Theme("charcoal", "高級炭灰", dark: true, 0x121212, 0x242424, 0xffc107, 0x81c784, 0xeeeeee, 0xb0b0b0, 0xef9a9a, 0x81c784, 0x303030, 0x1f1f1f),
        Theme("deep-ocean", "深海靜謐", dark: true, 0x0f172a, 0x1e293b, 0x38bdf8, 0xfacc15, 0xf1f5f9, 0x94a3b8, 0xff8a80, 0x4ade80, 0x1b2b47, 0x162338),
        Theme("midnight-forest", "森林暗夜", dark: true, 0x051814, 0x112520, 0x66d9a6, 0xffd54f, 0xe0f2f1, 0x9dc5be, 0xff8a80, 0x66d9a6, 0x14312a, 0x0f2923),
        Theme("morning-dew", "晨露青禾", dark: false, 0xf0f9ff, 0xffffff, 0x14b8a6, 0x84cc16, 0x334155, 0x64748b, 0xdc2626, 0x16a34a, 0xffffff, 0xffffff),
        Theme("sunny-harvest", "日暖豐收", dark: false, 0xfefce8, 0xffffff, 0xf59e0b, 0x10b981, 0x1f2937, 0x6b7280, 0xdc2626, 0x16a34a, 0xffffff, 0xffffff),
        Theme("modern-mint", "科技森綠", dark: false, 0xf3f4f6, 0xffffff, 0x0ea5e9, 0x22c55e, 0x111827, 0x6b7280, 0xdc2626, 0x16a34a, 0xffffff, 0xffffff),
    ]

    static func named(_ id: String) -> Theme { all.first { $0.id == id } ?? all[0] }

    /// A scheme with the user's own colours and corner radius laid over it.
    static func resolve(_ id: String, custom raw: String) -> Theme {
        var theme = named(id)
        let custom = ThemeCustom(raw)
        if let value = custom.primary { theme.primary = Color(hex: value) }
        if let value = custom.card { theme.card = Color(hex: value) }
        if let value = custom.text { theme.text = Color(hex: value) }
        if let value = custom.bg {
            theme.bg = Color(hex: value)
            let red = Double((value >> 16) & 0xff), green = Double((value >> 8) & 0xff), blue = Double(value & 0xff)
            theme.dark = 0.299 * red + 0.587 * green + 0.114 * blue < 128
            // A background of the other darkness needs that darkness's colours for what was not set.
            if theme.dark != named(id).dark {
                let other = theme.dark ? all[0] : named("modern-mint")
                if custom.card == nil { theme.card = other.card }
                if custom.text == nil { theme.text = other.text }
                (theme.muted, theme.danger, theme.ok) = (other.muted, other.danger, other.ok)
                (theme.button, theme.input) = (other.button, other.input)
            }
        }
        if let value = custom.radius { theme.radius = value }
        return theme
    }

    /// Text colour on top of `primary`.
    /// Which of the system's looks suits content drawn on `card`.
    var cardScheme: ColorScheme { Theme.luminance(card) > 0.2 ? .light : .dark }

    private static func luminance(_ color: Color) -> CGFloat {
        var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        func linear(_ c: CGFloat) -> CGFloat { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// Text colour on top of `primary`: whichever of dark and white reads better.
    var onPrimary: Color { Theme.luminance(primary) > 0.2 ? (dark ? bg : Color(hex: 0x111827)) : .white }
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
            .background(RoundedRectangle(cornerRadius: theme.radius, style: .continuous).fill(theme.card))
    }
}

/// What the user changed on top of a scheme; stored as JSON in the settings.
struct ThemeCustom: Codable, Equatable {
    static let key = "theme.custom"
    var primary: UInt32?
    var bg: UInt32?
    var card: UInt32?
    var text: UInt32?
    var radius: Double?
    /// 1 small … 4 extra large; nil follows the system.
    var font: Int?

    init(_ raw: String) {
        self = (try? JSONDecoder().decode(ThemeCustom.self, from: Data(raw.utf8))) ?? ThemeCustom()
    }

    private init() {}

    var encoded: String { (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "" }
}

struct ThemeModifier: ViewModifier {
    let theme: Theme
    let font: Int?

    func body(content: Content) -> some View {
        let themed = content
            .environment(\.theme, theme)
            .accentColor(theme.primary)
            .preferredColorScheme(theme.dark ? .dark : .light)
        switch font {
        case 1: themed.dynamicTypeSize(.small)
        case 2: themed.dynamicTypeSize(.large)
        case 3: themed.dynamicTypeSize(.xLarge)
        case 4: themed.dynamicTypeSize(.xxxLarge)
        default: themed
        }
    }
}

/// The chosen theme, for a screen opened outside the app's own view tree.
private struct AppTheme: ViewModifier {
    @AppStorage("theme") private var themeID = Theme.defaultID
    @AppStorage(ThemeCustom.key) private var themeCustom = ""

    func body(content: Content) -> some View {
        content.modifier(ThemeModifier(theme: Theme.resolve(themeID, custom: themeCustom),
                                       font: ThemeCustom(themeCustom).font))
    }
}

private struct ThemeColor: ViewModifier {
    let color: KeyPath<Theme, Color>
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View { content.foregroundColor(theme[keyPath: color]) }
}

private struct ThemedPage: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme.bg.ignoresSafeArea())
    }
}

/// The theme's background behind a Form or List, in place of the system's grey.
private struct ThemedScroll: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.scrollContentBackground(.hidden).background(theme.bg.ignoresSafeArea())
        } else {
            // Pickers push their own list, which only the appearance proxy reaches.
            content.background(theme.bg.ignoresSafeArea())
                .onAppear { UITableView.appearance().backgroundColor = UIColor(theme.bg) }
        }
    }
}

extension View {
    /// A colour of the current theme, for views that do not otherwise read it.
    func themeColor(_ color: KeyPath<Theme, Color>) -> some View { modifier(ThemeColor(color: color)) }
    func themedPage() -> some View { modifier(ThemedPage()) }
    func appTheme() -> some View { modifier(AppTheme()) }
}

/// `Form` with the theme's background and card colour.
struct ThemedForm<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.theme) private var theme

    var body: some View {
        Form { Group { content }.listRowBackground(theme.card).environment(\.colorScheme, theme.cardScheme) }.modifier(ThemedScroll())
    }
}

/// `List` with the theme's background and card colour.
struct ThemedList<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.theme) private var theme

    var body: some View {
        List { Group { content }.listRowBackground(theme.card).environment(\.colorScheme, theme.cardScheme) }.modifier(ThemedScroll())
    }
}
