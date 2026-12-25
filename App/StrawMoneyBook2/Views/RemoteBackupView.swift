import SwiftUI

/// WebDAV／SFTP 備份與還原。
struct RemoteBackupView: View {
    @EnvironmentObject private var store: BookStore
    @AppStorage("remote.kind") private var kind = RemoteTarget.Kind.webdav.rawValue
    @AppStorage("remote.address") private var address = ""
    @AppStorage("remote.port") private var port = "22"
    @AppStorage("remote.user") private var user = ""
    @AppStorage("remote.folder") private var folder = ""
    @State private var password = ""
    @State private var busy = false
    @State private var message: String?
    @State private var restoring: Data?

    private var target: RemoteTarget {
        RemoteTarget(kind: RemoteTarget.Kind(rawValue: kind) ?? .webdav, address: address, port: Int(port) ?? 22,
                     user: user, folder: folder)
    }

    var body: some View {
        Form {
            Picker("方式", selection: $kind) {
                ForEach(RemoteTarget.Kind.allCases) { Text($0.rawValue).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            Section("伺服器") {
                TextField(target.kind == .webdav ? "https://example.com/dav/backup/" : "主機名稱", text: $address)
                    .keyboardType(.URL)
                if target.kind == .sftp {
                    TextField("連接埠", text: $port).keyboardType(.numberPad)
                    TextField("資料夾（可空白）", text: $folder)
                }
                TextField("帳號", text: $user)
                SecureField("密碼", text: $password)
            }
            .textInputAutocapitalization(.never)
            .disableAutocorrection(true)
            Section {
                Button("立即備份") { backup() }
                Button("從最新備份還原") { fetch() }
            }
            .disabled(busy || address.isEmpty || user.isEmpty)
            if busy { ProgressView() }
            if let message { Text(message) }
        }
        .navigationTitle("遠端備份")
        .onAppear { password = Secrets.load(account: "password.\(kind)") }
        .onChange(of: kind) { password = Secrets.load(account: "password.\($0)"); message = nil }
        .confirmationDialog("還原會取代目前所有資料",
                            isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }),
                            titleVisibility: .visible) {
            Button("取代並還原", role: .destructive) {
                if let data = restoring { message = store.restore(data) ? "已還原" : store.takeError() }
            }
        }
    }

    private func backup() {
        guard let data = store.backupData() else { message = "匯出失敗"; return }
        let target = target, password = password, day = store.today.description
        run {
            try await RemoteBackup.upload(data, day: day, to: target, password: password)
            message = "備份完成"
        }
    }

    private func fetch() {
        let target = target, password = password
        run { restoring = try await RemoteBackup.download(from: target, password: password) }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        Secrets.save(password, account: "password.\(kind)")
        busy = true
        message = nil
        Task {
            do { try await work() } catch { message = "失敗：\(error.localizedDescription)" }
            busy = false
        }
    }
}
