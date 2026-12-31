import SwiftUI
import WidgetKit
import Security

private typealias MinorAmount = Int

/// Values that differ between the test app and the shipping one (see Info.plist).
private func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }

/// What the app leaves for the widget (see Runner/Native.swift).
private struct WidgetSnapshot: Decodable {
    var day: String
    var todayExpenseMinor: MinorAmount
    var periodExpenseMinor: MinorAmount
    var remainMinor: MinorAmount?
    var todayLabel, periodLabel, remainLabel, addLabel: String

    static func load() -> WidgetSnapshot? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.strawcoding.strawmoneybook2.widget",
            kSecAttrAccount as String: "snapshot",
            kSecAttrAccessGroup as String: info("SMBKeychainGroup"),
            kSecReturnData as String: true,
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }
}

private struct Entry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), snapshot: nil) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: Date(), snapshot: WidgetSnapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date()
        // Redrawn after midnight, when "today" starts over; the app asks for a redraw on changes.
        let midnight = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 0, minute: 1),
                                                 matchingPolicy: .nextTime) ?? now.addingTimeInterval(3600)
        completion(Timeline(entries: [Entry(date: now, snapshot: WidgetSnapshot.load())], policy: .after(midnight)))
    }
}

private struct WidgetContent: View {
    let entry: Entry

    @Environment(\.widgetFamily) private var family

    private var today: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: entry.date)
    }

    var body: some View {
        Group {
            if let data = entry.snapshot {
                // Figures from an earlier day: nothing has been spent today as far as the app knows.
                let current = data.day == today
                VStack(alignment: .leading, spacing: 4) {
                    figure(data.todayLabel, current ? data.todayExpenseMinor : 0, large: true)
                    if family == .systemSmall {
                        if current, let remain = data.remainMinor { figure(data.remainLabel, remain, large: false) }
                        else { figure(data.periodLabel, data.periodExpenseMinor, large: false) }
                    } else {
                        HStack(spacing: 24) {
                            figure(data.periodLabel, data.periodExpenseMinor, large: false)
                            if current, let remain = data.remainMinor { figure(data.remainLabel, remain, large: false) }
                        }
                    }
                    Spacer(minLength: 0)
                    Text("＋ " + data.addLabel).font(.caption.bold()).foregroundColor(.accentColor)
                }
            } else {
                Text("打開 \(info("CFBundleDisplayName")) 後顯示").font(.footnote).foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Same look as the app: decimals only when there are any.
    private func amount(_ minor: MinorAmount) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = minor % 100 == 0 ? 0 : 2
        formatter.maximumFractionDigits = 2
        return formatter.string(from: NSNumber(value: Double(minor) / 100)) ?? ""
    }

    private func figure(_ label: String, _ minor: MinorAmount, large: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.caption2).foregroundColor(.secondary)
            Text(amount(minor))
                .font(large ? .title2.bold() : .subheadline.bold())
                .monospacedDigit().minimumScaleFactor(0.5).lineLimit(1)
                .privacySensitive()
        }
    }
}

private struct WidgetBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.containerBackground(for: .widget) { Color(.systemBackground) }
        } else {
            content.padding().background(Color(.systemBackground))
        }
    }
}

@main
struct SMBWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SMBSummary", provider: Provider()) { entry in
            WidgetContent(entry: entry)
                .modifier(WidgetBackground())
                .widgetURL(URL(string: info("SMBURLScheme") + "://add"))
        }
        .configurationDisplayName(info("CFBundleDisplayName"))
        .description("今日支出、本期支出與快速記帳")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
