import CloudKit
import CryptoKit
import Foundation
import LocalAuthentication

/// The signed agreement needed before bank pages are read. Kept on this phone (the user can export it)
/// and copied to the app's CloudKit public database as the developer's proof.
struct ConsentRecord: Codable {
    var version: Int
    var termsSHA256: String
    /// The iCloud user record name: an account id, not a verified real name.
    var account: String
    var date: Date
    var publicKey: Data
    var signature: Data
}

enum Consent {
    static let version = 4
    private static let key = "consent.bank"

    static var terms: String {
        switch AppLanguage.current {
        case .en: return """
            1. Sync reads Hua Nan online banking, banks you add yourself, the Ministry of Finance e-invoice platform and the EasyCard, iPASS and icash query pages, then imports. A saved login stays in this phone's keychain and is filled in automatically. Image codes may be read on the phone and submitted; Hua Nan is signed in once its human check has passed; you do the human checks yourself. With automatic sync on, this also happens in the background when you open the app.
            2. Your bank's terms may forbid reading online banking with software. Check them; account restrictions or disputes that result are yours to bear.
            3. Entries may be missing or wrong; the bank statement prevails.
            4. Entries stay on your device and in the iCloud sync you turn on. The developer receives nothing.
            5. This app is not affiliated with any of these banks, companies or the Ministry of Finance.
            6. As far as the law allows there is no liability for indirect loss; liability for intent or gross negligence is not excluded, nor are your rights under consumer and personal data protection law.
            7. You may withdraw consent at any time.
            8. Signing or withdrawing sends this to the developer's CloudKit database as proof: your iCloud user identifier, the time, the terms version, a hash of the terms and the signature. No bank data is sent. It is kept for disputes; ask through GitHub Issues to have it deleted.
            """
        case .ja: return """
            1. 同期は華南銀行、ご自身で追加した銀行、財政部の電子発票、EasyCard・iPASS・icash の照会ページを読み取り取り込みます。保存したログイン情報は端末のキーチェーンに置き自動入力します。画像認証コードは端末で読み取り送信する場合があり、華南銀行は人間確認の通過後に自動でログインします。人間確認はお客様が操作します。自動同期がオンの場合、アプリを開くと裏でも実行します。
            2. 銀行の規約がプログラムによる読み取りを制限する場合があります。ご確認ください。それによる口座制限や紛争はお客様の負担となります。
            3. 明細に漏れや誤りがある場合があります。銀行の明細書を正とします。
            4. 明細は端末と、有効にした iCloud 同期にのみ保存され、開発者には送られません。
            5. 本アプリはこれらの銀行・事業者・財政部と提携・代理関係にありません。
            6. 法律の許す範囲で間接損害の責任を負いません。故意・重過失の責任は除外せず、消費者保護法・個人情報保護法上の権利も制限しません。
            7. 同意はいつでも撤回できます。
            8. 署名・撤回時に、証明として iCloud ユーザー識別子、日時、条項の版とハッシュ、署名を開発者の CloudKit データベースに送ります。銀行データは送りません。紛争に備えて保管し、削除は GitHub Issues で依頼できます。
            """
        default: return """
            1. 同步會讀取華南網路銀行、您自行新增的銀行、財政部電子發票平台，以及悠遊卡、一卡通、icash 的查詢頁並匯入。您儲存的帳密只存在本機鑰匙圈並自動填入；圖形驗證碼可能由手機辨識後自動送出，華南銀行在真人驗證通過後自動登入；真人驗證由您操作。開啟自動同步時，開啟 App 也會在背景執行。
            2. 銀行服務條款可能限制以程式讀取網路銀行。請自行確認；因此導致的帳戶限制或爭議由您承擔。
            3. 明細可能缺漏或錯誤，請以銀行對帳單為準。
            4. 明細只存在您的裝置與您開啟的 iCloud 同步中，開發者不會收到。
            5. 本 App 與上述銀行、公司及財政部無合作或代理關係。
            6. 在法律允許範圍內不負間接損失責任；不排除故意或重大過失責任，也不限制您依消費者保護法、個人資料保護法享有的權利。
            7. 您可隨時撤回同意。
            8. 簽署或撤回時，會把您的 iCloud 使用者識別碼、時間、條款版本與雜湊、簽章傳到開發者的 CloudKit 資料庫作為證明。不傳送任何銀行資料。紀錄為處理爭議而保存，要求刪除請至 GitHub Issues 提出。
            """
        }
    }

    /// Signed once: kept in the keychain so it survives reinstalling, and later wording changes
    /// do not ask again. Version 4 is the first that covers unattended sign-in and the stored-value cards.
    static var record: ConsentRecord? {
        var data = Data(Secrets.load(account: key).utf8)
        // Signed by an earlier build, which kept it with the app's settings.
        if data.isEmpty, let old = UserDefaults.standard.data(forKey: key) {
            store(old)
            data = old
        }
        guard let record = try? JSONDecoder().decode(ConsentRecord.self, from: data) else { return nil }
        return record.version >= 4 ? record : nil
    }

    private static func store(_ data: Data) {
        Secrets.save(String(decoding: data, as: UTF8.self), account: key)
        UserDefaults.standard.removeObject(forKey: key)
    }

    static func revoke() {
        if let record { queue("revoked", record) }
        Secrets.save("", account: key)
        UserDefaults.standard.removeObject(forKey: key)
        Task { await upload() }
    }

    // MARK: Copy on Apple's server

    private static let pendingKey = "consent.pending"

    private struct Upload: Codable {
        var name: String
        var action: String
        var record: ConsentRecord
    }

    private static var pending: [Upload] {
        get {
            UserDefaults.standard.data(forKey: pendingKey).flatMap { try? JSONDecoder().decode([Upload].self, from: $0) } ?? []
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: pendingKey) }
    }

    static var waitingForUpload: Bool { !pending.isEmpty }

    private static func queue(_ action: String, _ record: ConsentRecord) {
        pending += [Upload(name: "consent-\(UUID().uuidString)", action: action, record: record)]
    }

    /// Sends what is still waiting; a failure stays queued for the next try.
    static func upload() async {
        // Without the iCloud entitlement (simulator builds) even opening the container traps.
        guard waitingForUpload else { return }
        let database = CKContainer(identifier: CloudSync.containerID).publicCloudDatabase
        for item in pending {
            let cloud = CKRecord(recordType: "Consent", recordID: CKRecord.ID(recordName: item.name))
            cloud["action"] = item.action
            cloud["message"] = message(item.record)
            cloud["publicKey"] = item.record.publicKey
            cloud["signature"] = item.record.signature
            do {
                _ = try await database.save(cloud)
            } catch let error as CKError where error.code == .serverRecordChanged {
                // Already there from an earlier try.
            } catch {
                AppLog.shared.write("簽署紀錄上傳失敗：\(error.localizedDescription)")
                continue
            }
            pending = pending.filter { $0.name != item.name }
        }
    }

    /// Exactly what the signature covers.
    private static func message(_ record: ConsentRecord) -> String {
        "\(record.version)|\(record.termsSHA256)|\(record.account)|\(record.date.timeIntervalSince1970)"
    }

    /// Confirms it is the phone's owner, then signs the terms with a key made for this signature.
    static func sign() async throws {
        let container = CKContainer(identifier: CloudSync.containerID)
        guard try await container.accountStatus() == .available else {
            throw RemoteError(T("請先在系統設定登入 iCloud 帳號"))
        }
        let account = try await container.userRecordID().recordName
        let context = LAContext()
        try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: T("簽署同步條款"))
        let hash = SHA256.hash(data: Data(terms.utf8)).map { String(format: "%02x", $0) }.joined()
        let date = Date()
        var record = ConsentRecord(version: version, termsSHA256: hash, account: account, date: date,
                                   publicKey: Data(), signature: Data())
        let message = Data(self.message(record).utf8)
        let publicKey: Data, signature: Data
        if SecureEnclave.isAvailable {
            let signer = try SecureEnclave.P256.Signing.PrivateKey(authenticationContext: context)
            publicKey = signer.publicKey.derRepresentation
            signature = try signer.signature(for: message).derRepresentation
        } else {
            let signer = P256.Signing.PrivateKey()
            publicKey = signer.publicKey.derRepresentation
            signature = try signer.signature(for: message).derRepresentation
        }
        record.publicKey = publicKey
        record.signature = signature
        queue("signed", record)
        store(try JSONEncoder().encode(record))
        await upload()
    }

    /// A file with the terms and the signature, for the user to keep.
    static func export() -> URL? {
        guard let record, let data = try? JSONEncoder().encode(record),
              let signed = String(data: data, encoding: .utf8) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("StrawMB-consent.txt")
        do { try Data("\(terms)\n\n\(signed)\n".utf8).write(to: url) } catch { return nil }
        return url
    }
}
