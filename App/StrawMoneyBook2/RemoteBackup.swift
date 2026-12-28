import Foundation
import Security
import Citadel
import Crypto
import NIOCore
import NIOSSH

/// Where a remote backup goes. The password is kept in the Keychain, not in settings.
struct RemoteTarget: Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        case webdav = "WebDAV", sftp = "SFTP"
        var id: String { rawValue }
    }
    var kind: Kind
    /// WebDAV: folder URL. SFTP: host name.
    var address: String
    var port: Int
    var user: String
    /// SFTP folder; empty means the login folder.
    var folder: String
}

struct RemoteError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

enum Secrets {
    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.strawcoding.strawmoneybook2.backup",
         kSecAttrAccount as String: account]
    }

    static func save(_ value: String, account: String) {
        SecItemDelete(query(account) as CFDictionary)
        guard !value.isEmpty else { return }
        var item = query(account)
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    /// Removes every saved value whose account starts with `prefix`.
    static func delete(prefix: String) {
        let all: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                  kSecAttrService as String: "com.strawcoding.strawmoneybook2.backup",
                                  kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitAll]
        var out: CFTypeRef?
        guard SecItemCopyMatching(all as CFDictionary, &out) == errSecSuccess,
              let items = out as? [[String: Any]] else { return }
        for item in items {
            if let account = item[kSecAttrAccount as String] as? String, account.hasPrefix(prefix) {
                SecItemDelete(query(account) as CFDictionary)
            }
        }
    }

    static func deleteAll() {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword,
                       kSecAttrService as String: "com.strawcoding.strawmoneybook2.backup"] as CFDictionary)
    }

    static func load(account: String) -> String {
        var q = query(account)
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
}

enum RemoteBackup {
    static func upload(_ data: Data, name: String, to target: RemoteTarget, password: String) async throws {
        switch target.kind {
        case .webdav:
            var request = try webdavRequest(target, password: password, name: name)
            request.httpMethod = "PUT"
            let (_, response) = try await send(request, body: data)
            try check(response)
        case .sftp:
            try await withSFTP(target, password: password) { sftp, prefix in
                try await sftp.withFile(filePath: prefix + name, flags: [.write, .create, .truncate]) { file in
                    try await file.write(ByteBuffer(data: data), at: 0)
                }
            }
        }
    }

    static func delete(_ name: String, from target: RemoteTarget, password: String) async throws {
        switch target.kind {
        case .webdav:
            var request = try webdavRequest(target, password: password, name: name)
            request.httpMethod = "DELETE"
            let (_, response) = try await send(request, body: nil)
            try check(response)
        case .sftp:
            try await withSFTP(target, password: password) { sftp, prefix in
                try await sftp.remove(at: prefix + name)
            }
        }
    }

    static func list(_ target: RemoteTarget, password: String) async throws -> [String] {
        switch target.kind {
        case .webdav:
            var request = try webdavRequest(target, password: password, name: "")
            request.httpMethod = "PROPFIND"
            request.setValue("1", forHTTPHeaderField: "Depth")
            let (data, response) = try await send(request, body: nil)
            try check(response)
            let xml = String(decoding: data, as: UTF8.self)
            let pattern = try NSRegularExpression(pattern: "<(?:[A-Za-z0-9]+:)?href[^>]*>([^<]+)<", options: .caseInsensitive)
            return pattern.matches(in: xml, range: NSRange(xml.startIndex..., in: xml)).compactMap { match in
                guard let range = Range(match.range(at: 1), in: xml) else { return nil }
                return String(xml[range]).split(separator: "/").last.map { String($0).removingPercentEncoding ?? String($0) }
            }
        case .sftp:
            var names: [String] = []
            try await withSFTP(target, password: password) { sftp, prefix in
                let listing = try await sftp.listDirectory(atPath: prefix.isEmpty ? "." : prefix)
                names = listing.flatMap(\.components).map(\.filename)
            }
            return names
        }
    }

    static func download(_ name: String, from target: RemoteTarget, password: String) async throws -> Data {
        switch target.kind {
        case .webdav:
            let (data, response) = try await send(webdavRequest(target, password: password, name: name), body: nil)
            try check(response)
            return data
        case .sftp:
            var result = Data()
            try await withSFTP(target, password: password) { sftp, prefix in
                result = try await sftp.withFile(filePath: prefix + name, flags: .read) { file in
                    Data(buffer: try await file.readAll())
                }
            }
            return result
        }
    }

    // MARK: WebDAV

    private static func webdavRequest(_ target: RemoteTarget, password: String, name: String) throws -> URLRequest {
        guard let base = URL(string: target.address.trimmingCharacters(in: .whitespaces)),
              base.scheme?.lowercased() == "https", base.host != nil else {
            throw RemoteError(T("WebDAV 網址需以 https:// 開頭"))
        }
        var request = URLRequest(url: name.isEmpty ? base : base.appendingPathComponent(name), timeoutInterval: 60)
        let auth = Data("\(target.user):\(password)".utf8).base64EncodedString()
        request.setValue("Basic \(auth)", forHTTPHeaderField: "Authorization")
        return request
    }

    private static func send(_ request: URLRequest, body: Data?) async throws -> (Data, URLResponse) {
        var request = request
        request.httpBody = body
        return try await URLSession.shared.data(for: request)
    }

    private static func check(_ response: URLResponse) throws {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw RemoteError(code == 401 ? T("帳號或密碼錯誤") : code == 404 ? T("找不到資料夾或備份檔") : T("伺服器回應 \(code)"))
        }
    }

    // MARK: SFTP

    private static func withSFTP(_ target: RemoteTarget, password: String,
                                 _ body: (SFTPClient, String) async throws -> Void) async throws {
        let host = target.address.trimmingCharacters(in: .whitespaces)
        let client = try await SSHClient.connect(
            host: host, port: target.port,
            authenticationMethod: .passwordBased(username: target.user, password: password),
            hostKeyValidator: .custom(TrustOnFirstUse(key: "sftp.hostkey.\(host):\(target.port)")),
            reconnect: .never)
        do {
            let sftp = try await client.openSFTP()
            let folder = target.folder.trimmingCharacters(in: .whitespaces)
            try await body(sftp, folder.isEmpty || folder.hasSuffix("/") ? folder : folder + "/")
            try await sftp.close()
        } catch {
            try? await client.close()
            throw error
        }
        try await client.close()
    }
}

/// Remembers the server key from the first connection and refuses a different one later.
private final class TrustOnFirstUse: NIOSSHClientServerAuthenticationDelegate {
    private let key: String
    init(key: String) { self.key = key }

    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
        var buffer = ByteBufferAllocator().buffer(capacity: 512)
        hostKey.write(to: &buffer)
        let print = Data(SHA256.hash(data: Data(buffer: buffer))).base64EncodedString()
        let known = Secrets.load(account: key)
        if known.isEmpty { Secrets.save(print, account: key) }
        if known.isEmpty || known == print {
            validationCompletePromise.succeed(())
        } else {
            validationCompletePromise.fail(RemoteError(T("伺服器金鑰與上次不同，已中止連線")))
        }
    }
}
