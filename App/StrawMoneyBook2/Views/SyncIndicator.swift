import SwiftUI

/// A small card above the tab bar with the progress of a sync running behind the app. It takes no touches and
/// covers no controls; it goes away by itself.
struct SyncIndicator: View {
    /// Off over a sheet: the screen it would open could not be presented from there.
    var opens = true
    @ObservedObject private var sync = BackgroundSync.shared
    @Environment(\.theme) private var theme

    private static func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateStyle = Calendar.current.isDateInToday(date) ? .none : .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    private var tappable: Bool {
        if opens, case .failed = sync.status { return true }
        return false
    }

    var body: some View {
        Group {
            if let status = sync.status {
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        switch status {
                        case .running(let text, let progress):
                            ProgressView().tint(theme.text).scaleEffect(0.8)
                            Text(text)
                            Spacer(minLength: 8)
                            Text("\(Int(progress * 100))%").monospacedDigit().foregroundColor(theme.muted)
                        case .done(let added, let problems):
                            Image(systemName: problems ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                                .foregroundColor(problems ? theme.danger : theme.ok)
                            Text(problems ? T("同步未完成，請查看通知或同步頁面")
                                 : added > 0 ? T("同步完成，新增 \(added) 筆") : T("同步完成，沒有新明細"))
                        case .blocked(let reason):
                            Image(systemName: "exclamationmark.circle.fill").foregroundColor(theme.danger)
                            Text(reason)
                        case .recent(let date):
                            Image(systemName: "clock").foregroundColor(theme.muted)
                            Text(T("已於 \(Self.time(date)) 同步過"))
                        case .failed(_, let reason):
                            Image(systemName: "exclamationmark.circle.fill").foregroundColor(theme.danger)
                            Text(reason)
                            if opens { Image(systemName: "chevron.right").foregroundColor(theme.muted) }
                        }
                    }
                    switch status {
                    case .running(_, let progress):
                        ProgressView(value: progress).tint(theme.primary)
                        Text(T("同步中請勿離開 App")).font(.footnote).foregroundColor(theme.muted)
                    case .done(_, let problems):
                        ProgressView(value: 1.0).tint(problems ? theme.danger : theme.ok)
                    default:
                        EmptyView()
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 320)
                .font(.subheadline)
                .foregroundColor(theme.text)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 18).fill(theme.card).shadow(color: .black.opacity(0.25), radius: 8, y: 2))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(theme.primary.opacity(0.5), lineWidth: 1))
                .padding(.horizontal, 16)
                .accessibilityElement(children: .combine)
                .onTapGesture {
                    if case .failed(let source, _) = status { sync.opening = source }
                }
                .transition(.opacity)
            }
        }
        // Clear of the tab bar.
        .padding(.bottom, 56)
        .animation(.easeInOut(duration: 0.3), value: sync.status)
        // Takes touches only when there is something to open.
        .allowsHitTesting(tappable)
    }
}

/// 一鍵同步, on the home screen's title line.
struct SyncButton: View {
    @EnvironmentObject private var store: BookStore
    @ObservedObject private var sync = BackgroundSync.shared
    @Environment(\.theme) private var theme

    private var running: Bool {
        if case .running = sync.status { return true }
        return false
    }

    var body: some View {
        Button { sync.syncNow(store: store) } label: {
            Group {
                if running { ProgressView().tint(theme.text) } else { Image(systemName: "arrow.triangle.2.circlepath") }
            }
            .frame(width: 36, height: 32)
            .background(Capsule().fill(theme.button))
            .foregroundColor(theme.text)
        }
        .disabled(running)
        .accessibilityLabel(T("一鍵同步"))
        .accessibilityIdentifier("home-sync")
    }
}

/// The screen of one source, opened from the indicator.
struct SyncScreen: View {
    let source: AutoSync.Source
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            Group {
                switch source {
                case .bank: BankView()
                case .invoice: EInvoiceView()
                case .card(let card): TransitCardView(card: card)
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(T("完成")) { dismiss() } } }
        }
        .navigationViewStyle(.stack)
        .appTheme()
    }
}
