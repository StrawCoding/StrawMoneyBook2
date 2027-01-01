import AuthenticationServices
import CloudKit
import CryptoKit
import Flutter
import LocalAuthentication
import Security
import StoreKit
import UIKit
import Vision
import WidgetKit

/// What the Dart side cannot do itself: StoreKit, CloudKit, iCloud Drive, the keychain the SwiftUI
/// app used, signing, reading picture codes and the widget. One channel, one method per action.
final class Native: NSObject, ASWebAuthenticationPresentationContextProviding, UICloudSharingControllerDelegate {
    static let shared = Native()
    /// Empty when this build has no iCloud of its own; everything iCloud is then refused.
    static let containerID: String = {
        func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
        let id = info("SMBICloudContainer")
        // Signed again under another id (sideloading), the entitlement is gone and CloudKit traps.
        guard !id.isEmpty, Bundle.main.bundleIdentifier == info("SMBBundleID") else { return "" }
        // So does a copy under the same id whose signer's profile lacks the container. An App Store
        // install has no profile, or one that lists it.
        if let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
           let profile = try? Data(contentsOf: url), profile.range(of: Data("<string>\(id)</string>".utf8)) == nil {
            return ""
        }
        return id
    }()

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    private var channel: FlutterMethodChannel?
    private var session: ASWebAuthenticationSession?
    private var updates: Task<Void, Never>?
    private var shareTitle = ""
    private var changes: FlutterMethodChannel?
    @MainActor private lazy var systemUI = SystemUI(
        top: { [weak self] in self?.topController() },
        changed: { [weak self] value in self?.changes?.invokeMethod("changed", arguments: value) })
    /// A share invitation that arrived before Dart was listening.
    private var invitation: CKShare.Metadata?
    /// Created on first use: an unsigned build has no iCloud entitlement and traps here.
    private lazy var container = CKContainer(identifier: Native.containerID)

    func register(_ messenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(name: "com.strawcoding.strawmoneybook2/native", binaryMessenger: messenger)
        channel.setMethodCallHandler { [weak self] call, result in
            guard let self else { return }
            Task { @MainActor in
                do {
                    result(try await self.handle(call.method, call.arguments))
                } catch {
                    result(FlutterError(code: "native", message: error.localizedDescription, details: nil))
                }
            }
        }
        self.channel = channel
        changes = FlutterMethodChannel(name: "com.strawcoding.strawmoneybook2/ui", binaryMessenger: messenger)
        updates = Task { [weak self] in
            for await update in StoreKit.Transaction.updates {
                if case .verified(let transaction) = update { await transaction.finish() }
                await MainActor.run { self?.channel?.invokeMethod("store.changed", arguments: nil) }
            }
        }
    }

    func accept(_ metadata: CKShare.Metadata) {
        guard !Native.containerID.isEmpty else { return }
        invitation = metadata
        Task { @MainActor in await self.takeInvitation() }
    }

    @MainActor
    private func takeInvitation() async {
        guard let metadata = invitation else { return }
        do {
            _ = try await container.accept(metadata)
            invitation = nil
            // Kept until Dart has found the ledger, also across a cold start.
            UserDefaults.standard.set(true, forKey: "cloud.pendingDiscover")
            channel?.invokeMethod("cloud.shareAccepted", arguments: nil)
        } catch {
            invitation = nil
            channel?.invokeMethod("cloud.shareFailed", arguments: error.localizedDescription)
        }
    }

    @MainActor
    private func handle(_ method: String, _ arguments: Any?) async throws -> Any? {
        let args = arguments as? [String: Any] ?? [:]
        func text(_ key: String) throws -> String {
            guard let value = args[key] as? String else { throw Failure("missing \(key)") }
            return value
        }
        func bytes(_ key: String) throws -> Data {
            guard let value = args[key] as? FlutterStandardTypedData else { throw Failure("missing \(key)") }
            return value.data
        }
        if Native.containerID.isEmpty, method.hasPrefix("cloud.") || method.hasPrefix("icloud.") {
            if method == "cloud.available" { return false }
            throw Failure("iCloud is not set up in this build")
        }
        if method.hasPrefix("ui.") { return try await systemUI.handle(method, args) }
        switch method {
        case "app.bundleId": return Bundle.main.bundleIdentifier ?? ""
        case "keychain.get": return Keychain.load(try text("account"))
        case "keychain.set": try Keychain.save(try text("value"), account: try text("account")); return nil
        case "keychain.deleteAll": Keychain.deleteAll(); return nil
        case "keychain.deletePrefix": Keychain.delete(prefix: arguments as? String ?? ""); return nil

        case "store.entitlement": return await entitlement()
        case "store.products": return try await products(arguments as? [String] ?? [])
        case "store.buy": return try await buy(arguments as? String ?? "")
        case "store.restore": try await AppStore.sync(); return nil
        case "store.redeem": SKPaymentQueue.default().presentCodeRedemptionSheet(); return nil

        case "widget.save": try WidgetStore.save(args); WidgetCenter.shared.reloadAllTimelines(); return nil
        case "legacy.erase": eraseLegacy(); return nil

        // Off the main actor: a coordinated read may wait for a download.
        case "icloud.upload":
            let data = try bytes("data"), name = try text("name")
            try await Task.detached { try ICloudBackup.upload(data, name: name) }.value
            return nil
        case "icloud.list": return try await Task.detached { try ICloudBackup.list() }.value
        case "icloud.read":
            let name = try text("name")
            return FlutterStandardTypedData(bytes: try await Task.detached { try ICloudBackup.read(name) }.value)
        case "icloud.delete":
            let name = try text("name")
            try await Task.detached { try ICloudBackup.delete(name) }.value
            return nil

        case "auth.web": return try await authenticate(try text("url"), scheme: try text("scheme"))

        case "ocr.read":
            guard let data = arguments as? FlutterStandardTypedData else { throw Failure("missing picture") }
            return await readCode(data.data)

        case "legacy.defaults": return legacyDefaults(arguments as? [String] ?? [])

        case "consent.sign":
            return try await sign(try text("message"), reason: try text("reason"))

        case "cloud.available": return try await container.accountStatus() == .available
        case "cloud.userId":
            guard try await container.accountStatus() == .available else { return "" }
            return try await container.userRecordID().recordName
        case "cloud.consentSave":
            let record = CKRecord(recordType: "Consent", recordID: CKRecord.ID(recordName: try text("name")))
            record["action"] = try text("action")
            record["message"] = try text("message")
            record["publicKey"] = try bytes("publicKey")
            record["signature"] = try bytes("signature")
            do {
                _ = try await container.publicCloudDatabase.save(record)
            } catch let error as CKError where error.code == .serverRecordChanged {
                // Already there from an earlier try.
            }
            return nil
        case "cloud.zones":
            let database = args["shared"] as? Bool == true ? container.sharedCloudDatabase : container.privateCloudDatabase
            return try await database.allRecordZones().map { ["zone": $0.zoneID.zoneName, "owner": $0.zoneID.ownerName] }
        case "cloud.createZone":
            _ = try await database(args).modifyRecordZones(saving: [CKRecordZone(zoneID: try zone(args))], deleting: [])
            return nil
        case "cloud.deleteZone":
            _ = try await database(args).modifyRecordZones(saving: [], deleting: [try zone(args)])
            return nil
        case "cloud.fetch":
            do {
                return ["items": try await fetch(try zone(args), in: database(args))]
            } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
                return ["missing": true]
            }
        case "cloud.push":
            let id = try zone(args)
            let save = (args["save"] as? [String: String] ?? [:]).map { key, value -> CKRecord in
                let record = CKRecord(recordType: "Item", recordID: CKRecord.ID(recordName: key, zoneID: id))
                record["payload"] = value as CKRecordValue
                return record
            }
            let delete = (args["delete"] as? [String] ?? []).map { CKRecord.ID(recordName: $0, zoneID: id) }
            try await push(save, delete, to: database(args))
            return nil
        case "cloud.share": try await share(try zone(args), args, title: try text("title")); return nil
        case "cloud.stopShare":
            do {
                _ = try await database(args).deleteRecord(
                    withID: CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: try zone(args)))
                return true
            } catch let error as CKError where error.code == .unknownItem || error.code == .zoneNotFound {
                return false
            }
        default: return FlutterMethodNotImplemented
        }
    }

    // MARK: StoreKit

    private func entitlement() async -> [String: String] {
        var plan: String?
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let transaction) = result, transaction.revocationDate == nil else { continue }
            if transaction.productID.hasSuffix(".lifetime") { plan = "lifetime" }
            if transaction.productID.hasSuffix(".monthly") && plan == nil { plan = "monthly" }
        }
        return plan.map { ["plan": $0] } ?? [:]
    }

    private func products(_ ids: [String]) async throws -> [String: Any] {
        let found = try await Product.products(for: ids)
        let trial = await found.first { $0.id.hasSuffix(".monthly") }?.subscription?.isEligibleForIntroOffer ?? false
        return ["products": found.map { ["id": $0.id, "price": $0.displayPrice] }, "trialEligible": trial]
    }

    private func buy(_ id: String) async throws -> String {
        guard let product = try await Product.products(for: [id]).first else { return "failed" }
        switch try await product.purchase() {
        case .success(let result):
            guard case .verified(let transaction) = result else { return "failed" }
            await transaction.finish()
            return "success"
        case .userCancelled: return "cancelled"
        case .pending: return "pending"
        @unknown default: return "failed"
        }
    }

    // MARK: CloudKit

    private func zone(_ args: [String: Any]) throws -> CKRecordZone.ID {
        guard let name = args["zone"] as? String, let owner = args["owner"] as? String else { throw Failure("missing zone") }
        return CKRecordZone.ID(zoneName: name, ownerName: owner)
    }

    private func database(_ args: [String: Any]) -> CKDatabase {
        args["shared"] as? Bool == true ? container.sharedCloudDatabase : container.privateCloudDatabase
    }

    private func fetch(_ zone: CKRecordZone.ID, in database: CKDatabase) async throws -> [String: String] {
        var items = [String: String]()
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

    /// The zone-wide share of an own ledger, created on first use, then Apple's member screen.
    @MainActor
    private func share(_ zone: CKRecordZone.ID, _ args: [String: Any], title: String) async throws {
        let database = database(args)
        let id = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zone)
        var share: CKShare?
        do {
            share = try await database.record(for: id) as? CKShare
        } catch let error as CKError where error.code == .unknownItem {}
        if share == nil {
            let fresh = CKShare(recordZoneID: zone)
            fresh[CKShare.SystemFieldKey.title] = title as CKRecordValue
            fresh.publicPermission = .none
            let result = try await database.modifyRecords(saving: [fresh], deleting: [])
            share = try result.saveResults[fresh.recordID]?.get() as? CKShare
        }
        guard let share, let top = topController() else { throw Failure("share") }
        shareTitle = title
        let controller = UICloudSharingController(share: share, container: container)
        controller.delegate = self
        controller.popoverPresentationController?.sourceView = top.view
        controller.popoverPresentationController?.sourceRect = CGRect(
            x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
        top.present(controller, animated: true)
    }

    func itemTitle(for controller: UICloudSharingController) -> String? { shareTitle }
    func cloudSharingController(_ controller: UICloudSharingController, failedToSaveShareWithError error: Error) {}

    // MARK: Screens

    private var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            .first(where: \.isKeyWindow)
    }

    private func topController() -> UIViewController? {
        var top = keyWindow?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        keyWindow ?? ASPresentationAnchor()
    }

    /// The callback address, or "" when the user cancelled.
    @MainActor
    private func authenticate(_ address: String, scheme: String) async throws -> String {
        guard let url = URL(string: address) else { throw Failure("url") }
        return try await withCheckedThrowingContinuation { done in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { callback, error in
                if let callback { done.resume(returning: callback.absoluteString) }
                else { done.resume(throwing: error ?? Failure("cancelled")) }
            }
            session.presentationContextProvider = self
            self.session = session
            if !session.start() { done.resume(throwing: Failure("session")) }
        }
    }

    // MARK: Signing, reading, old settings

    /// Erasing everything also removes what only the SwiftUI app wrote.
    private func eraseLegacy() {
        if let id = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: id) }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.removeItem(at: support.appendingPathComponent("StrawMB-log.txt"))
        WidgetStore.delete()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Confirms it is the phone's owner, then signs with a key made for this one signature.
    private func sign(_ message: String, reason: String) async throws -> [String: FlutterStandardTypedData] {
        let context = LAContext()
        try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        let data = Data(message.utf8)
        let publicKey: Data, signature: Data
        if SecureEnclave.isAvailable {
            let signer = try SecureEnclave.P256.Signing.PrivateKey(authenticationContext: context)
            publicKey = signer.publicKey.derRepresentation
            signature = try signer.signature(for: data).derRepresentation
        } else {
            let signer = P256.Signing.PrivateKey()
            publicKey = signer.publicKey.derRepresentation
            signature = try signer.signature(for: data).derRepresentation
        }
        return ["publicKey": FlutterStandardTypedData(bytes: publicKey),
                "signature": FlutterStandardTypedData(bytes: signature)]
    }

    /// The letters and digits of a picture code, read on this phone.
    private func readCode(_ data: Data) async -> String {
        guard let image = UIImage(data: data) else { return "" }
        // The pictures are small; enlarged they read better.
        let large = CGSize(width: image.size.width * 4, height: image.size.height * 4)
        let enlarged = UIGraphicsImageRenderer(size: large).image { _ in image.draw(in: CGRect(origin: .zero, size: large)) }
        guard let picture = enlarged.cgImage else { return "" }
        return await Task.detached { () -> String in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            try? VNImageRequestHandler(cgImage: picture).perform([request])
            let found = (request.results ?? []).sorted { $0.boundingBox.minX < $1.boundingBox.minX }
            return found.compactMap { $0.topCandidates(1).first?.string }.joined()
                .filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        }.value
    }

    /// What the SwiftUI app kept in UserDefaults under the given prefixes, in forms Dart can take.
    private func legacyDefaults(_ prefixes: [String]) -> [String: Any] {
        var found = [String: Any]()
        for (key, value) in UserDefaults.standard.dictionaryRepresentation()
        where prefixes.contains(where: key.hasPrefix) {
            switch value {
            case let data as Data: found[key] = data.base64EncodedString()
            case let date as Date: found[key] = date.timeIntervalSince1970
            case is String, is NSNumber, is [String: String], is [NSNumber], is [String]: found[key] = value
            default: continue
            }
        }
        return found
    }
}

/// The same items the SwiftUI app kept, so that saved passwords and tokens carry over.
enum Keychain {
    private static let service = "com.strawcoding.strawmoneybook2.backup"

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func save(_ value: String, account: String) throws {
        SecItemDelete(query(account) as CFDictionary)
        if account.hasPrefix("login.") {
            forgetLoginFile(String(account.dropFirst(6)))
            forgetOldLogin(String(account.dropFirst(6)))
        }
        guard !value.isEmpty else { return }
        var item = query(account)
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw Native.Failure("keychain \(status)") }
    }

    /// Where versions before the current one kept website logins.
    private static let oldLoginService = "com.strawcoding.strawmoneybook2.login"

    private static func oldLogin(_ site: String) -> String {
        let context = LAContext()
        // One that would need Face ID is left to be typed again.
        context.interactionNotAllowed = true
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: oldLoginService,
            kSecAttrAccount as String: site, kSecReturnData as String: true,
            kSecUseAuthenticationContext as String: context,
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private static func forgetOldLogin(_ site: String?) {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: oldLoginService]
        if let site { q[kSecAttrAccount as String] = site }
        SecItemDelete(q as CFDictionary)
    }

    static func delete(prefix: String) {
        let all: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                  kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitAll]
        var out: CFTypeRef?
        if SecItemCopyMatching(all as CFDictionary, &out) == errSecSuccess, let items = out as? [[String: Any]] {
            for item in items {
                if let account = item[kSecAttrAccount as String] as? String, account.hasPrefix(prefix) {
                    SecItemDelete(query(account) as CFDictionary)
                }
            }
        }
        if prefix == "login." {
            forgetOldLogin(nil)
            try? FileManager.default.removeItem(at: loginURL)
        }
    }

    static func load(_ account: String) -> String {
        var q = query(account)
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data {
            return String(data: data, encoding: .utf8) ?? ""
        }
        // Earlier versions kept website logins in a file of the app.
        guard account.hasPrefix("login.") else { return "" }
        let site = String(account.dropFirst(6))
        if let fields = loginFile()[site], let data = try? JSONEncoder().encode(fields) {
            return String(decoding: data, as: UTF8.self)
        }
        return oldLogin(site)
    }

    static func deleteAll() {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword,
                       kSecAttrService as String: service] as CFDictionary)
        forgetOldLogin(nil)
        try? FileManager.default.removeItem(at: loginURL)
    }

    private static var loginURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("logins.json")
    }

    private static func loginFile() -> [String: [String]] {
        guard let data = try? Data(contentsOf: loginURL) else { return [:] }
        return (try? JSONDecoder().decode([String: [String]].self, from: data)) ?? [:]
    }

    private static func forgetLoginFile(_ site: String) {
        var all = loginFile()
        guard all.removeValue(forKey: site) != nil else { return }
        if all.isEmpty { try? FileManager.default.removeItem(at: loginURL) }
        else { try? JSONEncoder().encode(all).write(to: loginURL, options: [.atomic, .completeFileProtection]) }
    }
}

/// Backup files in the app's iCloud Drive folder.
enum ICloudBackup {
    private static func folder() throws -> URL {
        guard let root = FileManager.default.url(forUbiquityContainerIdentifier: Native.containerID) else {
            throw Native.Failure("iCloud Drive unavailable")
        }
        let url = root.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func upload(_ data: Data, name: String) throws {
        try data.write(to: folder().appendingPathComponent(name), options: .atomic)
    }

    static func delete(_ name: String) throws {
        let url = try folder().appendingPathComponent(name)
        var failure: NSError?
        var result: Result<Void, Error> = .success(())
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forDeleting, error: &failure) { actual in
            result = Result { try FileManager.default.removeItem(at: actual) }
        }
        if let failure { throw failure }
        try result.get()
    }

    /// Newest first. Files not downloaded yet appear as ".name.icloud".
    static func list() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder().path).compactMap { name -> String? in
            var name = name
            if name.hasPrefix(".") && name.hasSuffix(".icloud") { name = String(name.dropFirst().dropLast(7)) }
            return name.hasSuffix(".json") ? name : nil
        }.sorted(by: >)
    }

    /// Coordinated reading makes the system download the file first.
    static func read(_ name: String) throws -> Data {
        let url = try folder().appendingPathComponent(name)
        var failure: NSError?
        var result: Result<Data, Error> = .failure(Native.Failure("read"))
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &failure) { actual in
            result = Result { try Data(contentsOf: actual) }
        }
        if let failure { throw failure }
        return try result.get()
    }
}

/// Today's figures, left in a keychain group the widget is also signed for.
enum WidgetStore {
    /// This build's own group; the test app and the shipping one never read each other's figures.
    private static let base: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.strawcoding.strawmoneybook2.widget",
        kSecAttrAccessGroup as String: Bundle.main.object(forInfoDictionaryKey: "SMBKeychainGroup") as? String ?? "",
    ]

    static func delete() { SecItemDelete(base as CFDictionary) }

    static func save(_ values: [String: Any]) throws {
        let data = try JSONSerialization.data(withJSONObject: values)
        var query = base
        query[kSecAttrAccount as String] = "snapshot"
        if SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary) == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            // The widget redraws while the phone is locked.
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(item as CFDictionary, nil)
        }
    }
}
