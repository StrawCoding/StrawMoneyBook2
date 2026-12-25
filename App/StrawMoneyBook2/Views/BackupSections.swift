import SwiftUI

/// Automatic-backup settings, "back up now" and the restore list, identical for every destination.
struct BackupSections: View {
    let destination: BackupDestination
    var ready = true

    @EnvironmentObject private var store: BookStore
    @State private var enabled = false
    @State private var onChange = false
    @State private var interval = 24
    @State private var files: [String] = []
    @State private var busy = false
    @State private var message: String?
    @State private var restoring: Data?

    var body: some View {
        Section {
            Toggle("啟用自動備份", isOn: setting($enabled, "enabled"))
            if enabled {
                Picker("自動備份間隔", selection: Binding(
                    get: { interval },
                    set: { interval = $0; UserDefaults.standard.set($0, forKey: "auto.\(destination.rawValue).interval") }
                )) {
                    ForEach([6, 12, 24, 72, 168], id: \.self) { Text($0 < 24 ? "\($0) 小時" : "\($0 / 24) 天").tag($0) }
                }
                Toggle("資料更動後自動備份", isOn: setting($onChange, "onChange"))
            }
        } header: {
            Text("自動備份")
        } footer: {
            VStack(alignment: .leading) {
                Text("App 開啟時執行。一天一份備份檔。")
                if let last = destination.lastBackup { Text("上次備份：\(last.formatted())") }
                if let error = destination.lastError { Text("上次失敗：\(error)").foregroundColor(.red) }
            }
        }
        .onAppear {
            enabled = destination.autoEnabled
            onChange = destination.onChange
            interval = destination.intervalHours
            if ready { refresh() }
        }
        Section {
            Button("立即備份") { backup() }
            Button("重新讀取備份清單") { refresh() }
        }
        .disabled(busy || !ready)
        Section("從備份還原（點一下）") {
            if files.isEmpty { Text("還沒有備份").foregroundColor(.secondary) }
            ForEach(files, id: \.self) { name in
                Button(name) { run { restoring = try await destination.download(name) } }
            }
        }
        .disabled(busy || !ready)
        .confirmationDialog("還原會取代目前所有資料",
                            isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }),
                            titleVisibility: .visible) {
            Button("取代並還原", role: .destructive) {
                if let data = restoring { message = store.restore(data) ? "已還原" : store.takeError() }
            }
        }
        if busy { ProgressView() }
        if let message { Text(message) }
    }

    private func setting(_ state: Binding<Bool>, _ key: String) -> Binding<Bool> {
        Binding(get: { state.wrappedValue }, set: {
            state.wrappedValue = $0
            UserDefaults.standard.set($0, forKey: "auto.\(destination.rawValue).\(key)")
        })
    }

    private func refresh() { run { files = try await destination.list() } }

    private func backup() {
        guard let data = store.backupData() else { message = "匯出失敗"; return }
        let day = store.today.description
        run {
            try await destination.upload(data, day: day)
            files = try await destination.list()
            message = "備份完成"
        }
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
