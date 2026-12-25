import Foundation
import AuthenticationServices
import CryptoKit
import UIKit

/// Google Drive backup into the app's private folder (`drive.appdata`, as SMB does).
/// iOS OAuth clients use PKCE and have no secret, so the client id is safe to ship.
@MainActor
final class GoogleDrive: NSObject, ASWebAuthenticationPresentationContextProviding {
    private static let clientID = "110585924943-sckliimljjpmsdnsthl3gvrdrejm0tfc.apps.googleusercontent.com"
    private static let scheme = "com.googleusercontent.apps.110585924943-sckliimljjpmsdnsthl3gvrdrejm0tfc"
    private static let redirect = scheme + ":/oauth2redirect"
    private static let keychainAccount = "google.refresh"

    private var session: ASWebAuthenticationSession?

    var signedIn: Bool { !Secrets.load(account: Self.keychainAccount).isEmpty }

    func signOut() {
        let token = Secrets.load(account: Self.keychainAccount)
        Secrets.save("", account: Self.keychainAccount)
        guard !token.isEmpty else { return }
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/revoke")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.form(["token": token])
        URLSession.shared.dataTask(with: request).resume()
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }

    // MARK: Sign in

    func signIn() async throws {
        let verifier = Self.random()
        let state = Self.random()
        let challenge = Self.base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
        var url = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        url.queryItems = [
            URLQueryItem(name: "client_id", value: Self.clientID),
            URLQueryItem(name: "redirect_uri", value: Self.redirect),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "https://www.googleapis.com/auth/drive.appdata"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
        ]
        let callback: URL = try await withCheckedThrowingContinuation { done in
            let session = ASWebAuthenticationSession(url: url.url!, callbackURLScheme: Self.scheme) { result, error in
                if let result { done.resume(returning: result) }
                else { done.resume(throwing: error ?? RemoteError("登入已取消")) }
            }
            session.presentationContextProvider = self
            self.session = session
            if !session.start() { done.resume(throwing: RemoteError("無法開啟登入畫面")) }
        }
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard items.first(where: { $0.name == "state" })?.value == state,
              let code = items.first(where: { $0.name == "code" })?.value else { throw RemoteError("Google 授權失敗") }
        let reply = try await token(["grant_type": "authorization_code", "code": code,
                                     "code_verifier": verifier, "redirect_uri": Self.redirect])
        guard let refresh = reply["refresh_token"] as? String else { throw RemoteError("Google 沒有提供長期授權") }
        Secrets.save(refresh, account: Self.keychainAccount)
    }

    private func token(_ fields: [String: String]) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.form(fields.merging(["client_id": Self.clientID]) { a, _ in a })
        let (data, response) = try await URLSession.shared.data(for: request)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            if json["error"] as? String == "invalid_grant" {
                Secrets.save("", account: Self.keychainAccount)
                throw RemoteError("Google 授權已失效，請重新登入")
            }
            throw RemoteError("Google 授權失敗：\(json["error_description"] as? String ?? "未知錯誤")")
        }
        return json
    }

    // MARK: Drive

    private func call(_ url: String, method: String = "GET", type: String? = nil, body: Data? = nil) async throws -> Data {
        let refresh = Secrets.load(account: Self.keychainAccount)
        guard !refresh.isEmpty else { throw RemoteError("請先登入 Google") }
        let reply = try await token(["grant_type": "refresh_token", "refresh_token": refresh])
        guard let access = reply["access_token"] as? String else { throw RemoteError("Google 授權失敗") }
        var request = URLRequest(url: URL(string: url)!, timeoutInterval: 60)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
        if let type { request.setValue(type, forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let detail = (json?["error"] as? [String: Any])?["message"] as? String
            throw RemoteError("Google Drive 回應 \(code)\(detail.map { "：\($0)" } ?? "")")
        }
        return data
    }

    struct Backup: Identifiable, Decodable {
        let id: String
        let name: String
    }

    /// Newest first.
    func backups() async throws -> [Backup] {
        struct Page: Decodable { let files: [Backup] }
        let data = try await call("https://www.googleapis.com/drive/v3/files?spaces=appDataFolder"
            + "&orderBy=modifiedTime%20desc&pageSize=30&fields=files(id,name)")
        return try JSONDecoder().decode(Page.self, from: data).files
    }

    /// One file per day; a second backup on the same day replaces it.
    func upload(_ data: Data, day: String) async throws {
        let name = "StrawMB-\(day).json"
        if let old = try await backups().first(where: { $0.name == name }) {
            _ = try await call("https://www.googleapis.com/upload/drive/v3/files/\(old.id)?uploadType=media",
                               method: "PATCH", type: "application/json", body: data)
            return
        }
        let boundary = "strawmb-\(UUID().uuidString)"
        var body = Data("""
        --\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r
        {"name":"\(name)","parents":["appDataFolder"]}\r
        --\(boundary)\r\nContent-Type: application/json\r\n\r\n
        """.utf8)
        body.append(data)
        body.append(Data("\r\n--\(boundary)--".utf8))
        _ = try await call("https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart",
                           method: "POST", type: "multipart/related; boundary=\(boundary)", body: body)
    }

    func download(id: String) async throws -> Data {
        try await call("https://www.googleapis.com/drive/v3/files/\(id)?alt=media")
    }

    // MARK: Helpers

    private static func random() -> String {
        var generator = SystemRandomNumberGenerator()
        return base64url(Data((0..<48).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
    }

    private static func base64url(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    private static func form(_ fields: [String: String]) -> Data {
        var safe = CharacterSet.alphanumerics
        safe.insert(charactersIn: "-._~")
        let text = fields.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: safe) ?? "")" }
        return Data(text.joined(separator: "&").utf8)
    }
}
