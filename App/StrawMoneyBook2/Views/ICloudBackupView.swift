import SwiftUI

struct ICloudBackupView: View {
    @EnvironmentObject private var store: BookStore
    @State private var files: [String] = []
    @State private var busy = false
    @State private var message: String?
    @State private var restoring: Data?

    var body: some View {
        Form {
            Section { Button("立即備份") { backup() } }
            Section("iCloud 備份（點一下還原）") {
                if files.isEmpty { Text("還沒有備份").foregroundColor(.secondary) }
                ForEach(files, id: \.self) { name in
                    Button(name) { run { restoring = try await background { try ICloudBackup.read(name) } } }
                }
            }
            if busy { ProgressView() }
            if let message { Text(message) }
        }
        .disabled(busy)
        .navigationTitle("iCloud")
        .onAppear { run { files = try await background { try ICloudBackup.list() } } }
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
            files = try await background {
                try ICloudBackup.upload(data, day: day)
                return try ICloudBackup.list()
            }
            message = "備份完成"
        }
    }

    /// iCloud container calls can block, so keep them off the main thread.
    private func background<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await Task.detached(operation: work).value
    }

    private func run(_ work: @escaping () async throws -> Void) {
        busy = true
        message = nil
        Task {
            do { try await work() } catch { message = "失敗：\(error.localizedDescription)" }
            busy = false
        }
    }
}
