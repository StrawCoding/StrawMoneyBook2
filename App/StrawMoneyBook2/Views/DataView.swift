import SwiftUI
import UniformTypeIdentifiers
import StrawCore

/// 備份與匯入匯出（SMB 設定的資料管理）。
struct DataView: View {
    @EnvironmentObject private var store: BookStore
    /// Kept apart from `showingPicker`: SwiftUI clears that one before delivering the file.
    @State private var ranged = false
    @State private var start = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    @State private var end = Date()
    @State private var picking: Source?
    @State private var showingPicker = false
    @State private var shared: SharedFile?
    @State private var restoring: Data?
    @State private var repairing: RepairJob?
    @State private var message: String?
    @State private var confirmingUndo = false
    @State private var confirmingErase = false
    @State private var confirmingEraseAgain = false

    enum Source { case restore, smb, csv, repairSMB, repairCSV }

    struct RepairJob {
        let data: Data
        let csv: Bool
        let summary: String
    }

    struct SharedFile: Identifiable {
        let url: URL
        var id: String { url.path }
    }

    var body: some View {
        ThemedForm {
            Section {
                Button(T("匯出完整備份")) { share(BackupDestination.fileName(), store.backupData()) }
                Button(T("從完整備份還原")) { pick(.restore) }
                NavigationLink("iCloud") { ICloudBackupView() }
                NavigationLink("Google Drive") { GoogleDriveView() }
                NavigationLink("WebDAV") { RemoteBackupView(kind: .webdav) }
                NavigationLink("SFTP") { RemoteBackupView(kind: .sftp) }
            } footer: {
                Text(T("匯出時也可以選「儲存到檔案」自己挑位置。"))
            }
            Section(T("匯出")) {
                Toggle(T("指定日期範圍"), isOn: $ranged)
                if ranged {
                    DatePicker(T("開始日期"), selection: $start, displayedComponents: .date)
                    DatePicker(T("結束日期"), selection: $end, displayedComponents: .date)
                }
                Button(T("匯出目前帳本 CSV")) {
                    share(exportName("csv"), Data(("\u{feff}" + store.book.exportCSV(
                        ledgerId: store.activeLedgerId, from: first, to: last)).utf8))
                }
                Button(T("匯出 Excel")) {
                    share(exportName("xlsx"), store.book.exportXLSX(ledgerId: store.activeLedgerId, from: first, to: last))
                }
            }
            Section {
                Button(T("匯入 SMB 的 JSON 備份")) { pick(.smb) }
                Button(T("匯入 CSV 到目前帳本")) { pick(.csv) }
            } header: {
                Text(T("匯入"))
            } footer: {
                Text(T("SMB 備份會新增成另一個帳本，包含帳戶、分類、交易、借貸、證券、預算、存錢筒、訂閱和請款單。CSV 使用 SMB 匯出的欄位；重複匯入同一個檔案會產生重複交易。"))
            }
            Section {
                Button(T("修復匯入 SMB 的 JSON 備份")) { pick(.repairSMB) }
                Button(T("修復匯入 CSV")) { pick(.repairCSV) }
                if store.canUndoRepair {
                    Button(T("復原上次修復匯入"), role: .destructive) { confirmingUndo = true }
                        .confirmationDialog(T("回到修復匯入前？之後新增或修改的資料會一併消失。"),
                                            isPresented: $confirmingUndo, titleVisibility: .visible) {
                            Button(T("復原"), role: .destructive) {
                                if !store.undoRepair() { message = store.takeError() }
                            }
                        }
                }
            } header: {
                Text(T("修復匯入"))
            } footer: {
                Text(T("只補回缺少的資料和空白欄位，不覆蓋、不重複。刪除過但備份裡還有的資料（包含訂閱和自動轉帳）也會補回。寫入前會先列出內容讓你確認。"))
            }
            Section {
                NavigationLink(T("進階管理")) { DeletedDataView() }
            } footer: {
                Text(T("補刪已刪除帳戶或分類留下的資料。"))
            }
            Section {
                Button(T("刪除所有本機資料"), role: .destructive) { confirmingErase = true }
                    .confirmationDialog(T("這支手機上的帳本、設定和儲存的密碼會全部刪除。"), isPresented: $confirmingErase,
                                        titleVisibility: .visible) {
                        Button(T("繼續刪除"), role: .destructive) { confirmingEraseAgain = true }
                    }
                    .alert(T("確定刪除？無法復原。"), isPresented: $confirmingEraseAgain) {
                        Button(T("刪除"), role: .destructive) { store.eraseAll() }
                        Button(T("取消"), role: .cancel) {}
                    }
            } footer: {
                Text(T("iCloud、Google Drive、WebDAV、SFTP 上的備份和已同步到 iCloud 的帳本不會刪除。需要保留資料請先匯出備份。"))
            }
        }
        .logged("備份與匯入")
        .navigationTitle(T("備份與匯入"))
        .fileImporter(isPresented: $showingPicker,
                      allowedContentTypes: [.json, .commaSeparatedText, .plainText]) { result in
            read(result, picking)
        }
        .sheet(item: $shared) { ShareSheet(url: $0.url) }
        .confirmationDialog(T("還原會取代目前所有資料"), isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }),
                            titleVisibility: .visible) {
            Button(T("取代並還原"), role: .destructive) {
                if let data = restoring, !store.restore(data) { message = store.takeError() }
            }
        }
        .alert(T("要補上這些資料嗎？"), isPresented: Binding(get: { repairing != nil }, set: { if !$0 { repairing = nil } }),
               presenting: repairing) { job in
            Button(T("補上")) {
                message = store.repairImport(job.data, csv: job.csv) ? T("修復匯入完成") : store.takeError()
            }
            Button(T("取消"), role: .cancel) {}
        } message: { job in
            Text(job.summary)
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button(T("好"), role: .cancel) {}
        }
    }

    private func preview(_ data: Data, csv: Bool) {
        do {
            let report = try store.previewRepair(data, csv: csv)
            if report.isEmpty {
                message = T("沒有缺少的資料")
                return
            }
            let names = [("tx", T("交易")), ("account", T("帳戶")), ("category", T("分類")), ("loan", T("借貸")),
                         ("holding", T("證券")), ("claim", T("請款單")), ("advance", T("預支款")),
                         ("reimbursement", T("報銷")), ("budget", T("預算")), ("pool", T("共享額度池")),
                         ("saverule", T("結餘自動轉帳")), ("jar", T("存錢筒")), ("sub", T("訂閱")),
                         ("addon", T("附加項目")), ("rule", T("自動分類規則")), ("rate", T("匯率"))]
            var lines = names.compactMap { kind, name in report.added[kind].map { "\(name) +\($0)" } }
            if report.filled > 0 { lines.append(T("補齊欄位的紀錄：\(report.filled)")) }
            if !report.balances.isEmpty {
                lines.append("")
                lines.append(T("帳戶餘額變化"))
                lines += report.balances.map {
                    "\($0.name)：\($0.before.map { MoneyFormat.text($0) } ?? T("新帳戶")) → \(MoneyFormat.text($0.after))"
                }
            }
            if !report.entries.isEmpty {
                lines.append("")
                lines += report.entries.prefix(5).map { "\($0.dayKey) \(MoneyFormat.text($0.amountMinor)) \($0.note)" }
                if report.entries.count > 5 { lines.append("…") }
            }
            repairing = RepairJob(data: data, csv: csv, summary: lines.joined(separator: "\n"))
        } catch {
            message = L(error.localizedDescription)
        }
    }

    private func pick(_ source: Source) {
        picking = source
        showingPicker = true
    }

    private var first: CivilDate? { ranged ? CivilDate(dayKey: DayKeys.key(for: start)) : nil }
    private var last: CivilDate? { ranged ? CivilDate(dayKey: DayKeys.key(for: end)) : nil }

    private func exportName(_ ext: String) -> String {
        "\(store.book.ledgers.first { $0.id == store.activeLedgerId }?.name ?? "ledger")-\(store.today.description).\(ext)"
    }

    private func share(_ name: String, _ data: Data?) {
        let safe = name.replacingOccurrences(of: "/", with: "_")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(safe)
        do {
            guard let data else { message = T("匯出失敗"); return }
            try data.write(to: url, options: .atomic)
            shared = SharedFile(url: url)
        } catch {
            message = T("匯出失敗：\(L(error.localizedDescription))")
        }
    }

    private func read(_ result: Result<URL, Error>, _ source: Source?) {
        do {
            let url = try result.get()
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            switch source {
            case .restore: restoring = data
            case .smb: message = store.importSMB(data).map { T("已匯入：\(L($0.summary))") } ?? store.takeError()
            case .csv:
                guard let text = String(data: data, encoding: .utf8) else { message = T("CSV 需為 UTF-8 編碼"); return }
                message = store.importCSV(text).map { T("已匯入：\(L($0.summary))") } ?? store.takeError()
            case .repairSMB: preview(data, csv: false)
            case .repairCSV: preview(data, csv: true)
            case nil: break
            }
        } catch {
            message = T("讀取失敗：\(L(error.localizedDescription))")
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
