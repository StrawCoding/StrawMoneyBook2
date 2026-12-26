import Foundation
import StrawCore

/// The four backup destinations share one set of rules (SMB auto backup):
/// one file per day, a list to restore from, and optional automatic runs.
enum BackupDestination: String, CaseIterable {
    case icloud, google, webdav, sftp

    private var defaults: UserDefaults { .standard }

    var autoEnabled: Bool { defaults.bool(forKey: "auto.\(rawValue).enabled") }
    var onChange: Bool { defaults.bool(forKey: "auto.\(rawValue).onChange") }
    var intervalHours: Int { max(1, defaults.object(forKey: "auto.\(rawValue).interval") as? Int ?? 24) }
    var lastBackup: Date? { defaults.object(forKey: "auto.\(rawValue).last") as? Date }
    var lastError: String? { defaults.string(forKey: "auto.\(rawValue).error") }

    /// How many backups to keep at this destination.
    var keep: Int { max(1, defaults.object(forKey: "auto.\(rawValue).keep") as? Int ?? BackupFiles.defaultKeep) }

    static func fileName(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return BackupFiles.name(stamp: formatter.string(from: date))
    }

    private var remoteTarget: RemoteTarget {
        RemoteTarget(kind: self == .sftp ? .sftp : .webdav,
                     address: defaults.string(forKey: "remote.\(rawValue).address") ?? "",
                     port: Int(defaults.string(forKey: "remote.\(rawValue).port") ?? "") ?? 22,
                     user: defaults.string(forKey: "remote.\(rawValue).user") ?? "",
                     folder: defaults.string(forKey: "remote.\(rawValue).folder") ?? "")
    }

    private var password: String { Secrets.load(account: "password.\(self == .sftp ? "SFTP" : "WebDAV")") }

    @MainActor
    func upload(_ data: Data) async throws {
        let name = Self.fileName()
        AppLog.shared.write("備份開始 \(rawValue)")
        defer { AppLog.shared.write("備份結束 \(rawValue)") }
        switch self {
        case .icloud: try await Task.detached { try ICloudBackup.upload(data, name: name) }.value
        case .google: try await GoogleDrive().upload(data, name: name)
        case .webdav, .sftp: try await RemoteBackup.upload(data, name: name, to: remoteTarget, password: password)
        }
        defaults.set(Date(), forKey: "auto.\(rawValue).last")
        defaults.removeObject(forKey: "auto.\(rawValue).error")
        // The backup is already safe; a failed cleanup is only reported.
        do { try await prune() } catch {
            defaults.set(L(error.localizedDescription), forKey: "auto.\(rawValue).error")
        }
    }

    @MainActor
    private func prune() async throws {
        for name in BackupFiles.expired(try await list(), keep: keep) { try await delete(name) }
    }

    @MainActor
    func delete(_ name: String) async throws {
        AppLog.shared.write("刪除備份 \(rawValue) \(name)")
        switch self {
        case .icloud: try await Task.detached { try ICloudBackup.delete(name) }.value
        case .google: try await GoogleDrive().delete(name: name)
        case .webdav, .sftp: try await RemoteBackup.delete(name, from: remoteTarget, password: password)
        }
    }

    @MainActor
    func list() async throws -> [String] {
        switch self {
        case .icloud: return BackupFiles.sorted(try await Task.detached { try ICloudBackup.list() }.value)
        case .google: return BackupFiles.sorted(try await GoogleDrive().backups().map(\.name))
        case .webdav, .sftp:
            return BackupFiles.sorted(try await RemoteBackup.list(remoteTarget, password: password))
        }
    }

    @MainActor
    func download(_ name: String) async throws -> Data {
        switch self {
        case .icloud: return try await Task.detached { try ICloudBackup.read(name) }.value
        case .google:
            let drive = GoogleDrive()
            guard let file = try await drive.backups().first(where: { $0.name == name }) else {
                throw RemoteError(T("找不到備份檔"))
            }
            return try await drive.download(id: file.id)
        case .webdav, .sftp: return try await RemoteBackup.download(name, from: remoteTarget, password: password)
        }
    }

    /// Runs whichever destinations are due. Only works while the app is open.
    @MainActor
    static func runDue(store: BookStore, changed: Bool) async {
        guard store.loadFailure == nil, !store.needsSetup, !running else { return }
        running = true
        defer { running = false }
        for destination in allCases where destination.autoEnabled {
            let due = destination.lastBackup.map {
                Date().timeIntervalSince($0) >= Double(destination.intervalHours) * 3600
            } ?? true
            guard due || (changed && destination.onChange), let data = store.backupData() else { continue }
            do { try await destination.upload(data) }
            catch { UserDefaults.standard.set(L(error.localizedDescription), forKey: "auto.\(destination.rawValue).error") }
        }
    }

    @MainActor private static var running = false
}
