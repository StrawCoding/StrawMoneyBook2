import SwiftUI

/// WebDAV／SFTP 伺服器設定，備份與還原和其他位置相同。
struct RemoteBackupView: View {
    let kind: RemoteTarget.Kind
    var restoreOnly = false

    @State private var address = ""
    @State private var port = "22"
    @State private var user = ""
    @State private var folder = ""
    @State private var password = ""

    private var destination: BackupDestination { kind == .sftp ? .sftp : .webdav }
    private var prefix: String { "remote.\(destination.rawValue)." }

    var body: some View {
        ThemedForm {
            Section(T("伺服器")) {
                field(kind == .webdav ? "https://example.com/dav/backup/" : T("主機名稱"), $address, "address")
                    .keyboardType(.URL)
                if kind == .sftp {
                    field(T("連接埠"), $port, "port").keyboardType(.numberPad)
                    field(T("資料夾（可空白）"), $folder, "folder")
                }
                field(T("帳號"), $user, "user")
                SecureField(T("密碼"), text: Binding(
                    get: { password },
                    set: { password = $0; Secrets.save($0, account: "password.\(kind.rawValue)") }))
            }
            .textInputAutocapitalization(.never)
            .disableAutocorrection(true)
            BackupSections(destination: destination, ready: !address.isEmpty && !user.isEmpty,
                           restoreOnly: restoreOnly)
        }
        .logged(kind.rawValue)
        .navigationTitle(kind.rawValue)
        .onAppear {
            let defaults = UserDefaults.standard
            address = defaults.string(forKey: prefix + "address") ?? ""
            port = defaults.string(forKey: prefix + "port") ?? "22"
            user = defaults.string(forKey: prefix + "user") ?? ""
            folder = defaults.string(forKey: prefix + "folder") ?? ""
            password = Secrets.load(account: "password.\(kind.rawValue)")
        }
    }

    private func field(_ title: String, _ value: Binding<String>, _ key: String) -> TextField<Text> {
        TextField(title, text: Binding(get: { value.wrappedValue }, set: {
            value.wrappedValue = $0
            UserDefaults.standard.set($0, forKey: prefix + key)
        }))
    }
}
