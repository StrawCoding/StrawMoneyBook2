import Foundation
import UserNotifications
import LocalAuthentication
import StrawCore

/// 記帳提醒與信用卡繳款提醒（本機通知）。
enum Reminders {
    static let dailyKey = "reminder.daily", hourKey = "reminder.hour", minuteKey = "reminder.minute", cardKey = "reminder.card"

    static func requestPermission(_ done: @escaping (Bool) -> Void) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ok, _ in
            DispatchQueue.main.async { done(ok) }
        }
    }

    static func removeAll() { UNUserNotificationCenter.current().removeAllPendingNotificationRequests() }

    /// Replaces all pending reminders with what the current settings and data ask for.
    static func refresh(dues: [(id: String, name: String, due: CivilDate, amount: String)]) {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        let settings = UserDefaults.standard
        func add(_ id: String, _ body: String, _ when: DateComponents, repeats: Bool) {
            let content = UNMutableNotificationContent()
            content.title = "StrawMB"
            content.body = body
            content.sound = .default
            center.add(UNNotificationRequest(identifier: id, content: content,
                                             trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: repeats)))
        }
        if settings.bool(forKey: dailyKey) {
            add("daily", T("記得記下今天的收支"),
                DateComponents(hour: settings.object(forKey: hourKey) as? Int ?? 21, minute: settings.integer(forKey: minuteKey)),
                repeats: true)
        }
        if settings.bool(forKey: cardKey) {
            for card in dues {
                let day = card.due.adding(days: -1)
                add("card-\(card.id)", T("\(card.name) 明天繳款，尚未繳清 \(card.amount)"),
                    DateComponents(year: day.year, month: day.month, day: day.day, hour: 9), repeats: false)
                add("card-due-\(card.id)", T("\(card.name) 今天繳款，尚未繳清 \(card.amount)"),
                    DateComponents(year: card.due.year, month: card.due.month, day: card.due.day, hour: 9), repeats: false)
            }
        }
    }
}

@MainActor
final class AppLock: ObservableObject {
    static let key = "lock.enabled"
    @Published var locked = UserDefaults.standard.bool(forKey: AppLock.key)
    private var asking = false

    func lockIfEnabled() {
        if UserDefaults.standard.bool(forKey: Self.key) { locked = true }
    }

    func unlock() {
        guard locked, !asking else { return }
        let context = LAContext()
        var error: NSError?
        // Without a device passcode there is nothing to verify against; do not lock the user out.
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { locked = false; return }
        asking = true
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: T("解鎖 StrawMB")) { ok, _ in
            DispatchQueue.main.async {
                self.asking = false
                if ok { self.locked = false }
            }
        }
    }
}
