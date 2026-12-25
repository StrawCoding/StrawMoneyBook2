import Foundation

/// Backup files in the app's iCloud Drive folder.
enum ICloudBackup {
    private static func folder() throws -> URL {
        guard let root = FileManager.default.url(forUbiquityContainerIdentifier: CloudSync.containerID) else {
            throw RemoteError("請先在系統設定登入 iCloud 並開啟 iCloud 雲碟")
        }
        let url = root.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func upload(_ data: Data, day: String) throws {
        try data.write(to: folder().appendingPathComponent("StrawMB-\(day).json"), options: .atomic)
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
        var result: Result<Data, Error> = .failure(RemoteError("讀取失敗"))
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &failure) { actual in
            result = Result { try Data(contentsOf: actual) }
        }
        if let failure { throw failure }
        return try result.get()
    }
}
