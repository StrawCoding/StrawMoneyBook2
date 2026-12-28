import LocalAuthentication
import Security
import SwiftUI

/// Website logins for automatic filling, in a file of the app: protected while the phone is locked
/// and left out of device backups. Never part of the ledger, its backups or sync.
enum LoginVault {
    /// Counts changes, so that an open sync screen can start over.
    private(set) static var revision = 0

    private static var url: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("logins.json")
    }

    private static func read() -> [String: [String]] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: [String]].self, from: data)) ?? [:]
    }

    private static func write(_ all: [String: [String]]) -> Bool {
        do {
            try JSONEncoder().encode(all).write(to: url, options: [.atomic, .completeFileProtection])
            var file = url
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try file.setResourceValues(values)
            return true
        } catch {
            return false
        }
    }

    static func has(_ site: String) -> Bool { load(site) != nil }

    static func save(_ fields: [String], site: String) -> Bool {
        var all = read()
        all[site] = fields
        guard write(all) else { return false }
        revision += 1
        return true
    }

    static func load(_ site: String) -> [String]? { read()[site] ?? moveFromKeychain(site) }

    static func delete(_ site: String) {
        var all = read()
        all[site] = nil
        _ = write(all)
        SecItemDelete(keychainQuery(site) as CFDictionary)
        revision += 1
    }

    static func deleteAll() {
        try? FileManager.default.removeItem(at: url)
        SecItemDelete([kSecClass as String: kSecClassGenericPassword,
                       kSecAttrService as String: service] as CFDictionary)
        revision += 1
    }

    // MARK: Logins saved by earlier versions

    private static let service = "com.strawcoding.strawmoneybook2.login"

    private static func keychainQuery(_ site: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: site]
    }

    /// Moves a login out of the keychain. One that would need Face ID is left to be typed again.
    private static func moveFromKeychain(_ site: String) -> [String]? {
        let context = LAContext()
        context.interactionNotAllowed = true
        var query = keychainQuery(site)
        query[kSecReturnData as String] = true
        query[kSecUseAuthenticationContext as String] = context
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data,
              let fields = try? JSONDecoder().decode([String].self, from: data), save(fields, site: site) else { return nil }
        SecItemDelete(keychainQuery(site) as CFDictionary)
        return fields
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
            ThemedForm {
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
                    Text(T("只存在這支手機的 App 內，不進備份與同步。驗證仍由您完成。"))
                }
                if LoginVault.has(site) {
                    Button(T("刪除已儲存的帳密"), role: .destructive) {
                        LoginVault.delete(site)
                        dismiss()
                    }
                }
                if let message { Text(message).themeColor(\.danger) }
            }
            .navigationTitle(T("自動登入"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(T("儲存")) {
                        if LoginVault.save(values, site: site) { dismiss() }
                        else { message = T("儲存失敗") }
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
