import SwiftUI
import UserNotifications
import WebKit
import StrawCore

/// The sync on opening the app. Nothing is shown: the websites sit behind the app's own screens,
/// and whatever needs the user is only reported by a notification.
@MainActor
final class BackgroundSync {
    static let shared = BackgroundSync()

    private var task: Task<Void, Never>?
    private weak var web: WKWebView?

    /// A sync screen opened by hand takes over; a second sign-in would end the first.
    func cancel() {
        task?.cancel()
        task = nil
        web?.removeFromSuperview()
    }

    func start(_ sources: [AutoSync.Source], store: BookStore) {
        guard task == nil, !sources.isEmpty else { return }
        task = Task { @MainActor in
            let entries = store.book.transactions.count, waiting = PendingInbox.shared.items.count
            var finished = false
            var problems: [String] = []
            for source in sources {
                let problem: String?
                switch source {
                case .bank: problem = await bank(store)
                case .invoice: problem = await invoices(store)
                case .card(let card): problem = await transit(card, store)
                }
                web?.removeFromSuperview()
                if Task.isCancelled { return }
                if let problem { problems.append(problem) } else { finished = true }
            }
            SyncNotice.post(finished: finished,
                            added: max(0, store.book.transactions.count - entries),
                            waiting: max(0, PendingInbox.shared.items.count - waiting),
                            problems: problems)
            task = nil
        }
    }

    /// Behind the app's screens: a page that is in no window is slowed down or stopped by iOS.
    fileprivate func hide(_ view: WKWebView) {
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        view.frame = window?.bounds ?? CGRect(x: 0, y: 0, width: 390, height: 844)
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        window?.insertSubview(view, at: 0)
        web = view
    }

    fileprivate func pause() async { try? await Task.sleep(nanoseconds: 1_500_000_000) }

    /// nil when finished, otherwise what the user has to do.
    private func bank(_ store: BookStore) async -> String? {
        let portal = BankPortal()
        portal.store = store
        portal.quiet = true
        if portal.needsStart || portal.mapping.values.allSatisfy(\.isEmpty) {
            return T("華南銀行：請先手動同步一次並設定帳戶")
        }
        hide(portal.webView())
        var unticked = 0
        for _ in 0..<160 {
            if Task.isCancelled { return nil }
            await portal.tick()
            if portal.finished { return nil }
            // The "are you human" box did not pass by itself; only the user may tick it.
            unticked = portal.verifying && !portal.verified ? unticked + 1 : 0
            if unticked > 20 || portal.needsMapping { break }
            await pause()
        }
        return T("華南銀行：需要您開啟「銀行同步」完成")
    }

    private func invoices(_ store: BookStore) async -> String? {
        let portal = InvoicePortal()
        if portal.needsStart { return T("電子發票：請先手動同步一次") }
        hide(portal.makeWebView())
        for _ in 0..<160 {
            if Task.isCancelled { return nil }
            await portal.tick()
            if portal.finished {
                portal.autoImport(portal.invoices, into: store)
                // What was not booked automatically waits in the list for the user.
                PendingInbox.shared.change { $0.add(portal.invoices, book: store.book) }
                InvoicePortal.markSynced()
                return nil
            }
            if portal.needsHelp { break }
            await pause()
        }
        return T("電子發票：需要您開啟「電子發票」完成")
    }
}

extension BackgroundSync {
    fileprivate func transit(_ card: TransitCard, _ store: BookStore) async -> String? {
        let portal = TransitPortal(card: card)
        hide(portal.view)
        for _ in 0..<40 {
            if Task.isCancelled { return nil }
            await portal.tick()
            if !portal.rows.isEmpty {
                book(portal.rows, card: card, store: store)
                return nil
            }
            if portal.answered || portal.picture != nil { break }
            await pause()
        }
        return T("\(card.name)：需要您開啟查詢")
    }

    private func book(_ found: [BankRow], card: TransitCard, store: BookStore) {
        let defaults = UserDefaults.standard
        guard let accountId = defaults.string(forKey: card.accountKey),
              let account = store.activeAccounts.first(where: { $0.id == accountId }) else { return }
        let rows = TransitCard.bookable(found, accountId: accountId,
                                        topUpFrom: defaults.string(forKey: card.topUpKey) ?? "")
        if Automation.write {
            _ = store.run { _ = try $0.importBankRows(rows, ledgerId: account.ledgerId, accountId: accountId,
                                                      learn: Automation.learn) }
        } else {
            PendingInbox.shared.change { $0.add(rows, accountId: accountId, book: store.book) }
        }
    }
}

/// The notice that the sync on opening the app is over.
enum SyncNotice {
    static let id = "sync.done"

    static func post(finished: Bool, added: Int, waiting: Int, problems: [String]) {
        guard Automation.notify else { return }
        var lines = problems
        if finished {
            lines.insert(added + waiting == 0 ? T("沒有新明細") : T("新增 \(added) 筆，\(waiting) 筆待確認"), at: 0)
        }
        Reminders.requestPermission { allowed in
            guard allowed else { return }
            let content = UNMutableNotificationContent()
            content.title = finished ? T("同步完成") : T("同步未完成")
            content.body = lines.joined(separator: "\n")
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
        }
    }
}

/// Lets the sync notice show while the app is open; other reminders stay quiet then, as before.
final class NoticePresenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NoticePresenter()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done(notification.request.identifier == SyncNotice.id ? [.banner, .sound] : [])
    }
}
