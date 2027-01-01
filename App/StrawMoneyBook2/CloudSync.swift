import CloudKit
import Foundation
import StrawCore

/// 帳本同步與共享：one CloudKit record zone per ledger, one record per item.
/// Own ledgers live in the private database; ledgers shared with this user in the shared database.
@MainActor
final class CloudSync: ObservableObject {
    static let containerID = "iCloud.com.strawcoding.strawmoneybook2"
    static let zonePrefix = "ledger-"

    struct Entry: Codable {
        var enabled: Bool
        var owner: String
        var shared: Bool
        /// Items as of the last successful sync.
        var base: SyncItems = [:]
        /// Switched off by the user, so it is not brought back on its own.
        var off: Bool? = nil
    }

    @Published private(set) var entries: [String: Entry] = [:]
    @Published private(set) var busy = false
    @Published var message: String?

    // Created on first use: an unsigned build (CI simulator) has no iCloud entitlement and traps here.
    private(set) lazy var container = CKContainer(identifier: CloudSync.containerID)
    private weak var store: BookStore?
    private let file = defaultLedgerFileURL().deletingLastPathComponent().appendingPathComponent("sync.json")
    private var again = false

    init(store: BookStore) {
        self.store = store
        if let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([String: Entry].self, from: data) { entries = saved }
    }

    private func persist() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(entries) { try? data.write(to: file, options: .atomic) }
    }

    func isEnabled(_ ledgerId: String) -> Bool { entries[ledgerId]?.enabled == true }
    var anyEnabled: Bool { entries.values.contains { $0.enabled } }

    func setEnabled(_ on: Bool, ledgerId: String) async {
        var entry = entries[ledgerId] ?? Entry(enabled: on, owner: CKCurrentUserDefaultName, shared: false)
        // `base` stays while off, so that what changed meanwhile still merges instead of being lost.
        entry.enabled = on
        entry.off = on ? nil : true
        if !on { generation += 1 }
        entries[ledgerId] = entry
        persist()
        if on { await sync() }
    }

    /// Used before a restore: an older book must not be pushed over newer cloud data as deletions.
    /// Drops the entries of ledgers this phone no longer has.
    func forget(keeping ids: Set<String>) {
        entries = entries.filter { ids.contains($0.key) }
        persist()
    }

    func disableAll() {
        generation += 1
        for id in entries.keys { stop(id) }
    }

    /// Counts restores, erases and switching off: a sync started before one must not write after it.
    private var generation = 0

    private func zoneID(_ ledgerId: String, _ entry: Entry) -> CKRecordZone.ID {
        CKRecordZone.ID(zoneName: Self.zonePrefix + ledgerId, ownerName: entry.owner)
    }

    private func database(_ entry: Entry) -> CKDatabase {
        entry.shared ? container.sharedCloudDatabase : container.privateCloudDatabase
    }

    /// Pulls, merges and pushes every enabled ledger. `discover` also looks for ledgers from other devices or people.
    func sync(discover requested: Bool = false) async {
        // A shared ledger accepted before buying still has to be found.
        let discover = requested || UserDefaults.standard.bool(forKey: "cloud.pendingDiscover")
        // An empty book must never be read as "every ledger was deleted".
        guard let store, store.membership.isMember, store.loadFailure == nil, !store.needsSetup else { return }
        guard discover || anyEnabled else { return }
        if busy { again = true; return }
        busy = true
        message = nil
        defer { busy = false }
        repeat {
            again = false
            do {
                guard try await container.accountStatus() == .available else {
                    message = T("請先在系統設定登入 iCloud")
                    return
                }
                if discover {
                    try await findLedgers()
                    UserDefaults.standard.set(false, forKey: "cloud.pendingDiscover")
                }
                for id in entries.keys.sorted() where entries[id]?.enabled == true { try await sync(ledgerId: id) }
                message = T("同步完成")
            } catch {
                message = T("同步失敗：\(L(error.localizedDescription))")
            }
        } while again
    }

    private func findLedgers() async throws {
        for (database, shared) in [(container.privateCloudDatabase, false), (container.sharedCloudDatabase, true)] {
            for zone in try await database.allRecordZones() where zone.zoneID.zoneName.hasPrefix(Self.zonePrefix) {
                let id = String(zone.zoneID.zoneName.dropFirst(Self.zonePrefix.count))
                // Switched off and gone from this phone (restore, erase): found again.
                if entries[id] == nil || (entries[id]?.enabled == false && entries[id]?.off != true
                    && store?.book.ledgers.contains(where: { $0.id == id }) == false) {
                    entries[id] = Entry(enabled: true, owner: zone.zoneID.ownerName, shared: shared)
                }
            }
        }
        persist()
    }

    /// Whether no one else writes this ledger. When that cannot be told, it counts as shared.
    private func onlyMine(_ entry: Entry, zone: CKRecordZone.ID) async -> Bool {
        guard !entry.shared else { return false }
        let id = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zone)
        do {
            return (try await database(entry).record(for: id) as? CKShare)?.participants.count ?? 1 <= 1
        } catch let error as CKError where error.code == .unknownItem {
            return true
        } catch {
            return false
        }
    }

    private func sync(ledgerId: String) async throws {
        guard let store, var entry = entries[ledgerId] else { return }
        let database = database(entry)
        let zone = zoneID(ledgerId, entry)
        let started = generation

        // The ledger was deleted here: remove the cloud copy (owner) or leave the share (participant).
        if !entry.base.isEmpty && !store.book.ledgers.contains(where: { $0.id == ledgerId }) {
            _ = try await database.modifyRecordZones(saving: [], deleting: [zone])
            entries[ledgerId] = nil
            persist()
            return
        }

        if !entry.shared && entry.base.isEmpty {
            _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zone)], deleting: [])
        }
        let remote: SyncItems
        do {
            remote = try await fetch(zone, in: database)
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
            stop(ledgerId)
            return
        }
        // The cloud copy was emptied elsewhere. Keep the local data and stop syncing it.
        if entry.base["ledger:\(ledgerId)"] != nil && remote["ledger:\(ledgerId)"] == nil {
            stop(ledgerId)
            return
        }

        let alone = await onlyMine(entry, zone: zone)
        guard started == generation else { return }
        let local = LedgerSync.keepingUnknown(store.book.syncItems(ledgerId: ledgerId), base: entry.base)
        let merged = LedgerSync.merge(base: entry.base, local: local, remote: remote)
        guard store.applySync(merged, ledgerId: ledgerId, joinSides: alone) else { throw RemoteError(store.takeError()) }

        let save = merged.filter { remote[$0.key] != $0.value }.map { key, value -> CKRecord in
            let record = CKRecord(recordType: "Item", recordID: CKRecord.ID(recordName: key, zoneID: zone))
            record["payload"] = value as CKRecordValue
            return record
        }
        let delete = remote.keys.filter { merged[$0] == nil }.map { CKRecord.ID(recordName: $0, zoneID: zone) }
        try await push(save, delete, to: database)

        guard started == generation else { return }
        entry.base = merged
        entries[ledgerId] = entry
        persist()
    }

    private func stop(_ ledgerId: String) {
        entries[ledgerId]?.enabled = false
        entries[ledgerId]?.base = [:]
        persist()
    }

    private func fetch(_ zone: CKRecordZone.ID, in database: CKDatabase) async throws -> SyncItems {
        var items = SyncItems()
        var token: CKServerChangeToken?
        var more = true
        while more {
            let page = try await database.recordZoneChanges(inZoneWith: zone, since: token)
            for (id, result) in page.modificationResultsByID {
                if let value = try result.get().record["payload"] as? String { items[id.recordName] = value }
            }
            for deletion in page.deletions { items[deletion.recordID.recordName] = nil }
            token = page.changeToken
            more = page.moreComing
        }
        return items
    }

    private func push(_ save: [CKRecord], _ delete: [CKRecord.ID], to database: CKDatabase) async throws {
        var saving = save[...], deleting = delete[...]
        while !saving.isEmpty || !deleting.isEmpty {
            let result = try await database.modifyRecords(
                saving: Array(saving.prefix(200)), deleting: Array(deleting.prefix(100)),
                savePolicy: .allKeys, atomically: false)
            for item in result.saveResults.values { _ = try item.get() }
            for item in result.deleteResults.values { try item.get() }
            saving = saving.dropFirst(200)
            deleting = deleting.dropFirst(100)
        }
    }

    // MARK: Sharing

    /// The zone-wide share for an own ledger, created on first use.
    func share(ledgerId: String, title: String) async throws -> CKShare {
        if entries[ledgerId]?.enabled != true { await setEnabled(true, ledgerId: ledgerId) }
        guard let entry = entries[ledgerId], !entry.base.isEmpty else {
            throw RemoteError(message ?? T("請先完成同步"))
        }
        guard !entry.shared else { throw RemoteError(T("這是別人分享給你的帳本")) }
        let zone = zoneID(ledgerId, entry)
        let id = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zone)
        do {
            if let existing = try await database(entry).record(for: id) as? CKShare { return existing }
        } catch let error as CKError where error.code == .unknownItem {}
        let share = CKShare(recordZoneID: zone)
        share[CKShare.SystemFieldKey.title] = title as CKRecordValue
        share.publicPermission = .none
        let result = try await database(entry).modifyRecords(saving: [share], deleting: [])
        guard let saved = try result.saveResults[share.recordID]?.get() as? CKShare else {
            throw RemoteError(T("建立分享失敗"))
        }
        return saved
    }

    /// Ends the sharing of one of the user's own ledgers. Allowed without membership: leaving must always work.
    func stopSharing(ledgerId: String) async {
        guard let entry = entries[ledgerId], !entry.shared else { return }
        do {
            _ = try await database(entry).deleteRecord(
                withID: CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID(ledgerId, entry)))
            message = T("已停止分享")
        } catch let error as CKError where error.code == .unknownItem || error.code == .zoneNotFound {
            message = T("這個帳本沒有分享")
        } catch {
            message = T("停止分享失敗：\(L(error.localizedDescription))")
        }
    }

    func accept(_ metadata: CKShare.Metadata) async {
        do {
            _ = try await container.accept(metadata)
            UserDefaults.standard.set(true, forKey: "cloud.pendingDiscover")
            await sync(discover: true)
            if store?.membership.isMember != true { message = T("已加入共享帳本；開通會員後才會同步") }
        } catch {
            message = T("加入共享帳本失敗：\(L(error.localizedDescription))")
        }
    }
}
