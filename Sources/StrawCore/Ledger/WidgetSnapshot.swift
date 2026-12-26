import Foundation
#if canImport(Security)
import Security
#endif

/// The figures the home screen widget shows, written by the app and read by the widget.
public struct WidgetSnapshot: Codable, Equatable {
    /// The day the figures describe, "YYYY-MM-DD".
    public var day: String
    public var todayExpenseMinor: MinorAmount
    public var periodExpenseMinor: MinorAmount
    /// Left of today's budget; nil without a daily budget.
    public var remainMinor: MinorAmount?
    /// Already in the app's language.
    public var todayLabel, periodLabel, remainLabel, addLabel: String

    public init(day: String, todayExpenseMinor: MinorAmount, periodExpenseMinor: MinorAmount, remainMinor: MinorAmount?,
                todayLabel: String, periodLabel: String, remainLabel: String, addLabel: String) {
        self.day = day
        self.todayExpenseMinor = todayExpenseMinor
        self.periodExpenseMinor = periodExpenseMinor
        self.remainMinor = remainMinor
        self.todayLabel = todayLabel
        self.periodLabel = periodLabel
        self.remainLabel = remainLabel
        self.addLabel = addLabel
    }

    #if canImport(Security)
    // A keychain group both are signed for; an app group would need setting up by hand in the developer portal.
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.strawcoding.strawmoneybook2.widget",
         kSecAttrAccount as String: "snapshot",
         kSecAttrAccessGroup as String: "A6W46KPS62.com.strawcoding.strawmoneybook2.shared"]
    }

    public func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        let values = [kSecValueData as String: data]
        if SecItemUpdate(Self.query as CFDictionary, values as CFDictionary) == errSecItemNotFound {
            var item = Self.query
            item[kSecValueData as String] = data
            // The widget redraws while the phone is locked.
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(item as CFDictionary, nil)
        }
    }

    public static func load() -> WidgetSnapshot? {
        var q = query
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    public static func delete() { SecItemDelete(query as CFDictionary) }
    #endif
}
