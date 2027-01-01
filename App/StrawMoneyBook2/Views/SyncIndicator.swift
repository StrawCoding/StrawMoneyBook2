import SwiftUI

/// A small capsule above the tab bar while a sync runs behind the app. It takes no touches and
/// covers no controls; it goes away by itself.
struct SyncIndicator: View {
    @ObservedObject private var sync = BackgroundSync.shared
    @Environment(\.theme) private var theme

    private static func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateStyle = Calendar.current.isDateInToday(date) ? .none : .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    var body: some View {
        Group {
            if let status = sync.status {
                HStack(spacing: 8) {
                    switch status {
                    case .running(let text):
                        ProgressView().scaleEffect(0.8)
                        Text(text)
                    case .done(let added, let problems):
                        Image(systemName: problems ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                            .foregroundColor(problems ? theme.danger : theme.ok)
                        Text(problems ? T("同步未完成，請查看通知或同步頁面")
                             : added > 0 ? T("同步完成，新增 \(added) 筆") : T("同步完成，沒有新明細"))
                    case .blocked(let reason):
                        Image(systemName: "exclamationmark.circle.fill").foregroundColor(theme.danger)
                        Text(reason)
                    case .recent(let date):
                        Image(systemName: date == nil ? "exclamationmark.circle.fill" : "clock")
                            .foregroundColor(date == nil ? theme.danger : theme.muted)
                        Text(date.map { T("已於 \(Self.time($0)) 同步過") } ?? T("上次自動同步未完成，稍後再試"))
                    }
                }
                .font(.subheadline)
                .foregroundColor(theme.text)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Capsule().fill(theme.card).shadow(color: .black.opacity(0.25), radius: 8, y: 2))
                .overlay(Capsule().strokeBorder(theme.primary.opacity(0.5), lineWidth: 1))
                .padding(.horizontal, 16)
                .accessibilityElement(children: .combine)
                .transition(.opacity)
            }
        }
        // Clear of the tab bar.
        .padding(.bottom, 56)
        .animation(.easeInOut(duration: 0.3), value: sync.status)
        .allowsHitTesting(false)
    }
}
