import SwiftUI

/// Google Drive 備份與還原。
struct GoogleDriveView: View {
    @EnvironmentObject private var store: BookStore
    @State private var drive = GoogleDrive()
    @State private var signedIn = false
    @State private var backups: [GoogleDrive.Backup] = []
    @State private var busy = false
    @State private var message: String?
    @State private var restoring: Data?

    var body: some View {
        Form {
            if signedIn {
                Section {
                    Button("立即備份") { backup() }
                    Button("登出 Google", role: .destructive) {
                        drive.signOut()
                        signedIn = false
                        backups = []
                    }
                }
                Section("雲端備份（點一下還原）") {
                    if backups.isEmpty { Text("還沒有備份").foregroundColor(.secondary) }
                    ForEach(backups) { file in
                        Button(file.name) { run { restoring = try await drive.download(id: file.id) } }
                    }
                }
            } else {
                Section {
                    Button("登入 Google") {
                        run {
                            try await drive.signIn()
                            signedIn = true
                            backups = try await drive.backups()
                        }
                    }
                } footer: {
                    Text("備份存放在 Google Drive 的 App 專屬資料夾；StrawMB 看不到你的其他檔案。")
                }
            }
            if busy { ProgressView() }
            if let message { Text(message) }
        }
        .disabled(busy)
        .navigationTitle("Google Drive")
        .onAppear {
            signedIn = drive.signedIn
            if signedIn { run { backups = try await drive.backups() } }
        }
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
        let day = store.today.description
        run {
            try await drive.upload(data, day: day)
            backups = try await drive.backups()
            message = "備份完成"
        }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        busy = true
        message = nil
        Task {
            do { try await work() } catch {
                message = "失敗：\(error.localizedDescription)"
                signedIn = drive.signedIn
            }
            busy = false
        }
    }
}
