/// Names of backup files: one per backup run, stamped to the second.
public enum BackupFiles {
    public static let defaultKeep = 3

    /// `stamp` is "yyyy-MM-dd-HHmmss".
    public static func name(stamp: String) -> String { "StrawMB-\(stamp).json" }

    /// Backup files only, newest first. The "latest" copy from older versions goes last.
    public static func sorted(_ names: [String]) -> [String] {
        let all = Set(names).filter { $0.hasPrefix("StrawMB-") && $0.hasSuffix(".json") }
        let dated = all.filter { $0 != "StrawMB-latest.json" }
            .sorted { $0.dropLast(5).lexicographicallyPrecedes($1.dropLast(5)) }.reversed()
        return all.contains("StrawMB-latest.json") ? dated + ["StrawMB-latest.json"] : Array(dated)
    }

    /// Files to delete so that `keep` remain. Only stamped files are ever removed: the
    /// one-per-day files of older versions may be the only good copy the user has.
    public static func expired(_ names: [String], keep: Int) -> [String] {
        Array(sorted(names).filter(isStamped).dropFirst(max(1, keep)))
    }

    private static func isStamped(_ name: String) -> Bool {
        let shape = "StrawMB-0000-00-00-000000.json"
        return name.count == shape.count && zip(name, shape).allSatisfy { $1 == "0" ? $0.isNumber : $0 == $1 }
    }
}
