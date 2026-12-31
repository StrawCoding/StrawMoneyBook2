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
    /// Sync screens open by hand. While one is, nothing signs in behind it.
    private var held: Set<String> = []
    /// Entries booked by the run in progress.
    private var added = 0

    func hold(_ screen: String) {
        held.insert(screen)
        cancel()
    }

    func release(_ screen: String) { held.remove(screen) }

    func cancel() {
        task?.cancel()
        task = nil
        web?.removeFromSuperview()
    }

    func start(_ sources: [AutoSync.Source], store: BookStore) {
        guard task == nil, held.isEmpty, !sources.isEmpty, window != nil else { return }
        task = Task { @MainActor in
            let waiting = PendingInbox.shared.items.count
            added = 0
            var finished = false
            var problems: [String] = []
            for source in sources {
                AutoSync.tried(source)
                let problem: String?
                switch source {
                case .bank: problem = await bank(store)
                case .invoice: problem = await invoices(store)
                case .card(let card): problem = await transit(card, store)
                }
                if Task.isCancelled { return }
                web?.removeFromSuperview()
                if let problem { problems.append(problem) } else {
                    finished = true
                    AutoSync.succeeded(source)
                }
                if problem != nil { AutoSync.failed(source) }
            }
            SyncNotice.post(finished: finished, added: added,
                            waiting: max(0, PendingInbox.shared.items.count - waiting),
                            problems: problems)
            task = nil
        }
    }

    private var window: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
    }

    /// Behind the app's screens: a page that is in no window is slowed down or stopped by iOS.
    fileprivate func hide(_ view: WKWebView) {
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
        if LoginGate.blocked(BankPortal.site) { return T("華南銀行：上次登入沒有成功，請開啟「銀行同步」確認帳密") }
        if portal.needsStart || portal.mapping.values.allSatisfy(\.isEmpty) {
            return T("華南銀行：請先手動同步一次並設定帳戶")
        }
        hide(portal.webView())
        var unticked = 0
        for _ in 0..<160 {
            if Task.isCancelled { return nil }
            await portal.tick()
            if portal.finished {
                added += portal.added
                return portal.problem.map { T("華南銀行") + "：" + $0 }
            }
            // The "are you human" box did not pass by itself; only the user may tick it.
            unticked = portal.verifying && !portal.verified ? unticked + 1 : 0
            if unticked > 20 || portal.needsMapping { break }
            await pause()
        }
        // Out of steps with some periods read: they are not left to the next run.
        portal.keepWhatWasRead()
        added += portal.added
        return T("華南銀行：需要您開啟「銀行同步」完成")
    }

    private func invoices(_ store: BookStore) async -> String? {
        let portal = InvoicePortal()
        if LoginGate.blocked(InvoicePortal.site) { return T("電子發票：上次登入沒有成功，請開啟「電子發票」確認帳密") }
        if portal.needsStart { return T("電子發票：請先手動同步一次") }
        hide(portal.makeWebView())
        for _ in 0..<160 {
            if Task.isCancelled { return nil }
            await portal.tick()
            if portal.finished {
                added += portal.autoImport(portal.invoices, into: store)
                _ = store.takeError()
                // What was not booked automatically waits in the list for the user.
                guard PendingInbox.shared.change({ $0.add(portal.invoices, book: store.book) }) else {
                    return T("待匯入清單無法儲存，下次同步會再試")
                }
                if portal.incomplete { return T("部分月份沒有查到回應，下次會再查") }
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
                let before = added + PendingInbox.shared.items.count
                if let problem = book(portal.rows, card: card, store: store) { return problem }
                // With nothing new on this page there is nothing to tell about the next.
                if added + PendingInbox.shared.items.count == before { return nil }
                return await portal.hasMorePages() ? T("\(card.name)：還有下一頁，請開啟查詢") : nil
            }
            // Only the site saying there is nothing is a finished run.
            if portal.empty { return nil }
            if portal.picture != nil || portal.answered { break }
            await pause()
        }
        return T("\(card.name)：需要您開啟查詢")
    }

    private func book(_ found: [BankRow], card: TransitCard, store: BookStore) -> String? {
        let defaults = UserDefaults.standard
        guard let accountId = defaults.string(forKey: card.accountKey),
              let account = store.book.accounts.first(where: {
                  $0.id == accountId && $0.archived != true && $0.deleted != true
              }) else { return T("\(card.name)：請開啟查詢重新選擇帳戶") }
        let rows = TransitCard.bookable(found, accountId: accountId, topUpFrom: defaults.string(forKey: card.topUpKey) ?? "")
        // Thrown away lines are still matched against, only not booked.
        let gone = Set(rows.map(\.id)).subtracting(PendingInbox.shared.items.wanted(rows, accountId: accountId).map(\.id))
        let unkept = card.name + "：" + T("待匯入清單無法儲存，下次同步會再試")
        if Automation.write && PendingInbox.shared.ready {
            let doubtful = store.book.doubtful(rows).union(store.book.doubtfulTopUps(rows, accountId: accountId))
            var count = 0
            guard store.run({ count = try $0.importBankRows(rows, ledgerId: account.ledgerId, accountId: accountId,
                                                            learn: Automation.learn, skip: doubtful.union(gone)) }) else {
                return card.name + "：" + (store.takeError() ?? T("儲存失敗"))
            }
            added += count
            guard PendingInbox.shared.change({ $0.add(rows.filter { doubtful.contains($0.id) }, accountId: accountId, book: store.book) })
            else { return unkept }
        } else {
            guard PendingInbox.shared.change({ $0.add(rows, accountId: accountId, book: store.book) }) else { return unkept }
        }
        return nil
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
