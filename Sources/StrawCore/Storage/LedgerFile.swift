import Foundation

/// Reading and writing the single-file ledger.
///
/// Safety rule: only a missing file may be treated as "new install". A file that exists but cannot be
/// read or understood throws, so the caller never overwrites the user's data with an empty book.
public enum LedgerFile {

    public enum LoadError: Error, Equatable, LocalizedError {
        case unreadable(String)
        case newerVersion(Int)
        case noLedgers

        public var errorDescription: String? {
            switch self {
            case .unreadable(let reason): return "帳本檔無法讀取：\(reason)"
            case .newerVersion(let v): return "帳本檔由較新版本的 App 建立（格式 \(v)），請先更新 App"
            case .noLedgers: return "帳本檔內沒有任何帳本"
            }
        }
    }

    private struct Header: Decodable { let version: Int }

    /// Returns nil only when there is no file at `url`.
    public static func load(from url: URL) throws -> LedgerBook? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let book: LedgerBook
        do {
            let data = try Data(contentsOf: url)
            let header = try JSONDecoder().decode(Header.self, from: data)
            if header.version > LedgerBook.currentVersion { throw LoadError.newerVersion(header.version) }
            book = try JSONDecoder().decode(LedgerBook.self, from: data)
        } catch let error as LoadError {
            throw error
        } catch {
            throw LoadError.unreadable(error.localizedDescription)
        }
        if book.ledgers.isEmpty { throw LoadError.noLedgers }
        return book
    }

    public static func save(_ book: LedgerBook, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var current = book
        current.version = LedgerBook.currentVersion
        try JSONEncoder().encode(current).write(to: url, options: .atomic)
    }
}
