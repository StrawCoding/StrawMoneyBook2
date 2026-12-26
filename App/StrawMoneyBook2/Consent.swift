import CloudKit
import CryptoKit
import Foundation
import LocalAuthentication

/// The signed agreement needed before bank pages are read. Kept on this phone; the user can export it.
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
    static let version = 1
    private static let key = "consent.bank"

    static var terms: String {
        switch AppLanguage.current {
        case .en: return """
            1. This feature only reads the transactions on screen after you sign in to Hua Nan online banking yourself. The app keeps no user ID, password or captcha and never signs in for you.
            2. Your bank's terms may forbid reading online banking with software. Check them; account restrictions or disputes that result are yours to bear.
            3. Entries may be missing or wrong; the bank statement prevails.
            4. Entries stay on your device and in the iCloud sync you turn on. The developer receives nothing.
            5. This app is not affiliated with Hua Nan Bank.
            6. As far as the law allows there is no liability for indirect loss; liability for intent or gross negligence is not excluded, nor are your rights under consumer and personal data protection law.
            7. You may withdraw consent at any time.
            """
        case .ja: return """
            1. この機能は、お客様自身が華南銀行のネットバンキングにログインした後、画面の取引明細を読み取ります。ID・パスワード・認証コードは保存せず、代理ログインもしません。
            2. 銀行の規約がプログラムによる読み取りを制限する場合があります。ご確認ください。それによる口座制限や紛争はお客様の負担となります。
            3. 明細に漏れや誤りがある場合があります。銀行の明細書を正とします。
            4. 明細は端末と、有効にした iCloud 同期にのみ保存され、開発者には送られません。
            5. 本アプリは華南銀行と提携・代理関係にありません。
            6. 法律の許す範囲で間接損害の責任を負いません。故意・重過失の責任は除外せず、消費者保護法・個人情報保護法上の権利も制限しません。
            7. 同意はいつでも撤回できます。
            """
        default: return """
            1. 本功能只在您自己登入華南網路銀行後，讀取畫面上的交易明細。App 不儲存帳號、密碼與驗證碼，也不代您登入。
            2. 銀行服務條款可能限制以程式讀取網路銀行。請自行確認；因此導致的帳戶限制或爭議由您承擔。
            3. 明細可能缺漏或錯誤，請以銀行對帳單為準。
            4. 明細只存在您的裝置與您開啟的 iCloud 同步中，開發者不會收到。
            5. 本 App 與華南銀行無合作或代理關係。
            6. 在法律允許範圍內不負間接損失責任；不排除故意或重大過失責任，也不限制您依消費者保護法、個人資料保護法享有的權利。
            7. 您可隨時撤回同意。
            """
        }
    }

    static var record: ConsentRecord? {
        guard let data = UserDefaults.standard.data(forKey: key),
              let record = try? JSONDecoder().decode(ConsentRecord.self, from: data) else { return nil }
        return record.version == version ? record : nil
    }

    static func revoke() { UserDefaults.standard.removeObject(forKey: key) }

    /// Confirms it is the phone's owner, then signs the terms with a key made for this signature.
    static func sign() async throws {
        let container = CKContainer(identifier: CloudSync.containerID)
        guard try await container.accountStatus() == .available else {
            throw RemoteError(T("請先在系統設定登入 iCloud 帳號"))
        }
        let account = try await container.userRecordID().recordName
        let context = LAContext()
        try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: T("簽署銀行明細條款"))
        let hash = SHA256.hash(data: Data(terms.utf8)).map { String(format: "%02x", $0) }.joined()
        let date = Date()
        let message = Data("\(version)|\(hash)|\(account)|\(date.timeIntervalSince1970)".utf8)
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
        let record = ConsentRecord(version: version, termsSHA256: hash, account: account, date: date,
                                   publicKey: publicKey, signature: signature)
        UserDefaults.standard.set(try JSONEncoder().encode(record), forKey: key)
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
