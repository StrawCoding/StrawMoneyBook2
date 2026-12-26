import LocalAuthentication
import Security
import SwiftUI

/// Website logins for automatic filling. They stay in this phone's keychain, are not synced or
/// backed up. Filling is automatic, so whoever can open the unlocked app can have them filled in.
enum LoginVault {
    private static let service = "com.strawcoding.strawmoneybook2.login"

    private static func query(_ site: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: site]
    }

    /// Whether something is saved, without asking for Face ID.
    static func has(_ site: String) -> Bool { UserDefaults.standard.bool(forKey: "login.\(site)") }

    static func save(_ fields: [String], site: String) -> Bool {
        delete(site)
        guard let data = try? JSONEncoder().encode(fields) else { return false }
        var item = query(site)
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
        let ok = SecItemAdd(item as CFDictionary, nil) == errSecSuccess
        UserDefaults.standard.set(ok, forKey: "login.\(site)")
        UserDefaults.standard.set(ok, forKey: "login.open.\(site)")
        return ok
    }

    /// Blocks while the system asks for Face ID, so it runs off the main thread.
    static func load(_ site: String) async -> [String]? {
        let fields: [String]? = await Task.detached {
            let context = LAContext()
            context.localizedReason = "StrawMB"
            var q = query(site)
            q[kSecReturnData as String] = true
            q[kSecUseAuthenticationContext as String] = context
            var out: CFTypeRef?
            guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
            return try? JSONDecoder().decode([String].self, from: data)
        }.value
        // Saved by an earlier version with Face ID on the item: that asks once more, then never.
        if let fields, !UserDefaults.standard.bool(forKey: "login.open.\(site)") { _ = save(fields, site: site) }
        return fields
    }

    static func delete(_ site: String) {
        SecItemDelete(query(site) as CFDictionary)
        UserDefaults.standard.removeObject(forKey: "login.\(site)")
    }

    static func deleteAll() {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword,
                       kSecAttrService as String: service] as CFDictionary)
    }
}

/// Enter or remove the saved login of one website.
struct LoginForm: View {
    let site: String
    /// Label and whether it is secret.
    let fields: [(String, Bool)]

    @Environment(\.dismiss) private var dismiss
    @State private var values: [String] = []
    @State private var message: String?

    var body: some View {
        NavigationView {
            Form {
                Section {
                    ForEach(fields.indices, id: \.self) { index in
                        if values.indices.contains(index) {
                            if fields[index].1 {
                                SecureField(fields[index].0, text: $values[index])
                            } else {
                                TextField(fields[index].0, text: $values[index])
                            }
                        }
                    }
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                } footer: {
                    Text(T("只存在這支手機的鑰匙圈，會自動填入、不再要求 Face ID。驗證碼每次仍由您輸入。"))
                }
                if LoginVault.has(site) {
                    Button(T("刪除已儲存的帳密"), role: .destructive) {
                        LoginVault.delete(site)
                        dismiss()
                    }
                }
                if let message { Text(message).foregroundColor(.red) }
            }
            .navigationTitle(T("自動登入"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(T("儲存")) {
                        if LoginVault.save(values, site: site) { dismiss() }
                        else { message = T("儲存失敗：請先在系統設定開啟螢幕鎖密碼") }
                    }
                    .disabled(values.contains { $0.isEmpty })
                }
            }
            .onAppear { if values.isEmpty { values = fields.map { _ in "" } } }
        }
        .navigationViewStyle(.stack)
    }
}

/// A JSON literal for passing values into a page script.
func jsLiteral(_ value: Any) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed) else { return "null" }
    return String(decoding: data, as: UTF8.self)
}
