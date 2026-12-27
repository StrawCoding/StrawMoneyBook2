import SwiftUI

/// Automatic-backup settings, "back up now" and the restore list, identical for every destination.
struct BackupSections: View {
    let destination: BackupDestination
    var ready = true
    /// Only the list to restore from.
    var restoreOnly = false

    @EnvironmentObject private var store: BookStore
    @State private var enabled = false
    @State private var onChange = false
    @State private var interval = 24
    @State private var keep = 3
    @State private var files: [String] = []
    @State private var busy = false
    /// A Section's onAppear runs again for rows and after pickers; the list is fetched once.
    @State private var loaded = false
    @State private var message: String?
    @State private var restoring: Data?
    @State private var deleting: String?

    var body: some View {
        if !restoreOnly {
            Section {
                Toggle(T("啟用自動備份"), isOn: setting($enabled, "enabled"))
                if enabled {
                    Picker(T("自動備份間隔"), selection: Binding(
                        get: { interval },
                        set: { interval = $0; UserDefaults.standard.set($0, forKey: "auto.\(destination.rawValue).interval") }
                    )) {
                        ForEach([6, 12, 24, 72, 168], id: \.self) { Text($0 < 24 ? T("\($0) 小時") : T("\($0 / 24) 天")).tag($0) }
                    }
                    Toggle(T("資料更動後自動備份"), isOn: setting($onChange, "onChange"))
                }
                Picker(T("保留份數"), selection: Binding(
                    get: { keep },
                    set: { keep = $0; UserDefaults.standard.set($0, forKey: "auto.\(destination.rawValue).keep") }
                )) {
                    ForEach([1, 3, 5, 10, 30], id: \.self) { Text(T("\($0) 份")).tag($0) }
                }
            } header: {
                Text(T("自動備份"))
            } footer: {
                VStack(alignment: .leading) {
                    Text(T("App 開啟時執行。每次備份存成一個檔案，超過保留份數時刪除最舊的；舊版的每日備份不會刪除。"))
                    if let last = destination.lastBackup { Text(T("上次備份：\(last.formatted())")) }
                    if let error = destination.lastError { Text(T("上次失敗：\(error)")).foregroundColor(.red) }
                }
            }
            .onAppear(perform: load)
        }
        Section {
            if !restoreOnly { Button(T("立即備份")) { backup() } }
            Button(T("重新讀取備份清單")) { refresh() }
        }
        .disabled(busy || !ready)
        Section(T("從備份還原（點一下還原，左滑刪除）")) {
            if files.isEmpty { Text(T("還沒有備份")).foregroundColor(.secondary) }
            ForEach(files, id: \.self) { name in
                Button(name) { run { restoring = try await destination.download(name) } }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(T("刪除")) { deleting = name }.tint(.red)
                    }
            }
        }
        .disabled(busy || !ready)
        // A Form builds rows lazily: whichever section shows first loads.
        .onAppear(perform: load)
        .confirmationDialog(T("還原會取代目前所有資料"),
                            isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }),
                            titleVisibility: .visible) {
            Button(T("取代並還原"), role: .destructive) {
                if let data = restoring { message = store.restore(data) ? nil : store.takeError() }
            }
        }
        .alert(T("刪除這個備份？無法復原。"),
               isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
               presenting: deleting) { name in
            Button(T("刪除"), role: .destructive) {
                run {
                    try await destination.delete(name)
                    files = try await destination.list()
                }
            }
            Button(T("取消"), role: .cancel) {}
        } message: { Text($0) }
        if busy { ProgressView() }
        if let message { Text(message) }
    }

    private func load() {
        enabled = destination.autoEnabled
        onChange = destination.onChange
        interval = destination.intervalHours
        keep = destination.keep
        if ready && !loaded {
            loaded = true
            refresh()
        }
    }

    private func setting(_ state: Binding<Bool>, _ key: String) -> Binding<Bool> {
        Binding(get: { state.wrappedValue }, set: {
            state.wrappedValue = $0
            UserDefaults.standard.set($0, forKey: "auto.\(destination.rawValue).\(key)")
        })
    }

    private func refresh() { run { files = try await destination.list() } }

    private func backup() {
        guard let data = store.backupData() else { message = T("匯出失敗"); return }
        run {
            try await destination.upload(data)
            files = try await destination.list()
            message = T("備份完成")
        }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        message = nil
        let name = destination.rawValue
        AppLog.shared.write("連線開始 \(name)")
        Task {
            do { try await work() } catch {
                message = T("失敗：\(L(error.localizedDescription))")
                AppLog.shared.write("連線失敗 \(name)：\(error.localizedDescription)")
            }
            AppLog.shared.write("連線結束 \(name)")
            busy = false
        }
    }
}
