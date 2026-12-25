import SwiftUI
import UIKit

/// 個人化（SMB `SettingsPersonalizationPage.vue`）：主題方案、自訂顏色、字體大小與卡片圓角。
struct ThemeView: View {
    @AppStorage("theme") private var themeID = Theme.defaultID
    @AppStorage(ThemeCustom.key) private var raw = ""

    var body: some View {
        let theme = Theme.resolve(themeID, custom: raw)
        Form {
            Section(T("預覽")) {
                VStack(alignment: .leading, spacing: 8) {
                    Card {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(T("本月")).font(.footnote).foregroundColor(theme.muted)
                            Text("12,345").font(.title2.weight(.bold)).foregroundColor(theme.text)
                            Text(T("快速新增")).fontWeight(.semibold).foregroundColor(theme.onPrimary)
                                .padding(.horizontal, 14).padding(.vertical, 6)
                                .background(Capsule().fill(theme.primary))
                        }
                    }
                }
                .padding(10)
                .background(theme.bg)
                .environment(\.theme, theme)
            }
            Section(T("主題方案")) {
                ForEach(Theme.all) { item in
                    Button {
                        themeID = item.id
                        update { $0.primary = nil; $0.bg = nil; $0.card = nil; $0.text = nil }
                    } label: {
                        HStack(spacing: 6) {
                            ForEach(Array([item.bg, item.card, item.primary, item.text].enumerated()), id: \.offset) {
                                Circle().fill($0.element).frame(width: 18, height: 18)
                                    .overlay(Circle().stroke(Color.secondary.opacity(0.4)))
                            }
                            Text(L(item.name)).foregroundColor(.primary)
                            Spacer()
                            if item.id == themeID { Image(systemName: "checkmark") }
                        }
                    }
                }
            }
            Section(T("自訂顏色")) {
                color(T("主色"), \.primary, theme.primary)
                color(T("背景"), \.bg, theme.bg)
                color(T("卡片"), \.card, theme.card)
                color(T("文字"), \.text, theme.text)
            }
            Section(T("字體與版面")) {
                Picker(T("字體大小"), selection: Binding(
                    get: { ThemeCustom(raw).font ?? 0 },
                    set: { value in update { $0.font = value == 0 ? nil : value } })) {
                    Text(T("跟隨系統")).tag(0)
                    Text(T("小")).tag(1)
                    Text(T("標準")).tag(2)
                    Text(T("大")).tag(3)
                    Text(T("特大")).tag(4)
                }
                VStack(alignment: .leading) {
                    Text(T("卡片圓角"))
                    Slider(value: Binding(get: { ThemeCustom(raw).radius ?? Theme.defaultRadius },
                                          set: { value in update { $0.radius = value } }),
                           in: 0...28, step: 2)
                        .accessibilityLabel(T("卡片圓角"))
                }
            }
            Button(T("還原預設主題"), role: .destructive) {
                themeID = Theme.defaultID
                raw = ""
            }
        }
        .navigationTitle(T("主題"))
    }

    private func update(_ change: (inout ThemeCustom) -> Void) {
        var custom = ThemeCustom(raw)
        change(&custom)
        raw = custom.encoded
    }

    private func color(_ title: String, _ path: WritableKeyPath<ThemeCustom, UInt32?>, _ current: Color) -> some View {
        ColorPicker(title, selection: Binding(
            get: { current },
            set: { value in
                var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
                guard UIColor(value).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return }
                let byte = { (v: CGFloat) in UInt32((min(1, max(0, v)) * 255).rounded()) }
                update { $0[keyPath: path] = byte(red) << 16 | byte(green) << 8 | byte(blue) }
            }), supportsOpacity: false)
    }
}
