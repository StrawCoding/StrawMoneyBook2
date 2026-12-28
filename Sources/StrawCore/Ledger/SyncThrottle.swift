import Foundation

/// Whether a sync source is run on opening the app.
public enum SyncThrottle {
    /// An hour after it last succeeded; after failures ten minutes, doubling up to six hours.
    public static func due(now: TimeInterval, succeeded: TimeInterval, tried: TimeInterval, failures: Int = 0) -> Bool {
        let wait = min(600 * Double(1 << min(max(failures - 1, 0), 6)), 21600)
        return now - succeeded >= 3600 && now - tried >= wait
    }
}
