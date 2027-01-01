import Foundation

/// Whether a sync source is run on opening the app.
public enum SyncThrottle {
    /// `every`: how long after a success the next run is due, 0 for each time the app is opened.
    /// After failures it waits ten minutes, doubling up to six hours, whatever the setting.
    public static func due(now: TimeInterval, succeeded: TimeInterval, tried: TimeInterval, failures: Int = 0,
                           every: TimeInterval = 8 * 3600) -> Bool {
        let wait = every == 0 && failures == 0 ? 0 : min(600 * Double(1 << min(max(failures - 1, 0), 6)), 21600)
        return now - succeeded >= every && now - tried >= wait
    }
}
