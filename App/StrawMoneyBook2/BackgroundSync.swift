import SwiftUI
import UserNotifications
import WebKit
import StrawCore

/// The sync on opening the app. Nothing is shown: the websites sit behind the app's own screens,
/// and whatever needs the user is only reported by a notification.
@MainActor
final class BackgroundSync: ObservableObject {
    static let shared = BackgroundSync()

    /// What the indicator above the tab bar says; nil hides it.
    enum Status: Equatable {
        /// `progress`: 0…1 over all the sources of the run.
        case running(String, progress: Double)
        case done(added: Int, problems: Bool)
        /// Nothing was due: when it last worked.
        case recent(Date)
        /// Nothing was due, and this one did not finish last time. Touching the card opens it.
        case failed(AutoSync.Source, String)
        /// A login is saved but something keeps auto sync from running.
        case blocked(String)
    }

    @Published private(set) var status: Status?
    /// The sync screen asked for from the indicator.
    @Published var opening: AutoSync.Source?

    private var task: Task<Void, Never>?
    private var notice: Task<Void, Never>?
    /// Holds the page being read, behind the app's screens.
    private var stage: UIView?
    /// Sync screens open by hand. While one is, nothing signs in behind it.
    private var held: Set<String> = []
    /// The time iOS gives to carry on after the user leaves the app.
    private var grace = UIBackgroundTaskIdentifier.invalid
    /// Sources of the run in progress that have not finished.
    private var unfinished: [AutoSync.Source] = []
    /// Cut off when that time ran out: run again on return, without waiting for the usual pause.
    private(set) var interrupted: [AutoSync.Source] = []
    /// When it was cut off; a source synced by hand since then is not run again.
    private(set) var heldAt = Date.distantPast
    /// Where the run is: the source being read, and its place among them.
    private var step = (title: "", index: 0, count: 1)
    /// Behind the home screen: progress is told by notification.
    private var away = false
    /// The sheet asking for the "are you human" tick, while it is up.
    private weak var challenge: UIViewController?
    /// Entries booked by the run in progress.
    private var added = 0
    /// What the card's reading had to say, for a run the user asked for.
    private var cardNote: String?

    func hold(_ screen: String) {
        held.insert(screen)
        // The screen waits for its button, so what was cut off here is run on the next return.
        if task != nil, !unfinished.isEmpty { (interrupted, heldAt) = (unfinished, Date()) }
        cancel()
    }

    func release(_ screen: String) { held.remove(screen) }

    /// A run, or a sync screen opened by hand, carries on behind the home screen for as long as iOS
    /// lets it (about half a minute).
    func enterBackground() {
        away = true
        defer { if case .running(let title, let progress) = status { SyncNotice.progress(title, progress) } }
        guard !unfinished.isEmpty && task != nil || !held.isEmpty else { return cancel() }
        guard grace == .invalid else { return }
        grace = UIApplication.shared.beginBackgroundTask(withName: "sync") { [weak self] in
            MainActor.assumeIsolated { self?.expire() }
        }
        if grace == .invalid { expire() }
    }

    func enterForeground() {
        away = false
        SyncNotice.clearProgress()
        endGrace()
    }

    /// The button on the home screen: every source that can run by itself, whether due or not.
    func syncNow(store: BookStore) {
        let sources = AutoSync.eligible(member: store.membership.isMember)
        guard !sources.isEmpty else {
            notice?.cancel()
            notice = nil
            explain(T("一鍵同步需要會員、同步條款與已儲存的帳密（功能 → 同步與匯入）"))
            return
        }
        start(sources, store: store, manual: true)
    }

    /// `within`: how far the source being read has come, 0…1.
    private func report(_ within: Double) {
        let progress = (Double(step.index) + min(max(within, 0), 0.95)) / Double(step.count)
        // Never backwards: a login that starts over does not empty the bar.
        if case .running(step.title, let old) = status, old >= progress { return }
        var shown = -1
        if case .running(step.title, let old) = status { shown = Int(old * 10) }
        status = .running(step.title, progress: progress)
        if away && Int(progress * 10) != shown { SyncNotice.progress(step.title, progress) }
    }

    /// A half-run sign-in is not picked up again where it stopped: the source starts over.
    private func expire() {
        if task != nil {
            (interrupted, heldAt) = (unfinished, Date())
            AppLog.shared.write("背景時間用完，同步中斷，回到 App 後重跑")
            cancel()
            SyncNotice.paused()
        }
        endGrace()
    }

    private func endGrace() {
        guard grace != .invalid else { return }
        UIApplication.shared.endBackgroundTask(grace)
        grace = .invalid
    }

    func cancel() {
        task?.cancel()
        task = nil
        notice?.cancel()
        notice = nil
        status = nil
        SyncNotice.clearProgress()
        challenge?.dismiss(animated: true)
        clearStage()
    }

    /// The app was opened and no source is due: says so briefly, so that it does not look as if
    /// syncing had not happened at all.
    func remind(_ sources: [AutoSync.Source]) {
        guard task == nil, notice == nil, held.isEmpty, !sources.isEmpty else { return }
        let failures = AutoSync.failures(sources)
        let failure = failures.first { !AutoSync.told($0.source, $0.reason) }
        if let failure {
            status = .failed(failure.source, failure.reason)
            // Behind a sheet it is not seen.
            if !ErrorAlert.sheetIsUp { AutoSync.tell(failure.source, failure.reason) }
        } else if !failures.isEmpty { return }
        else if let date = AutoSync.lastSuccess(sources) { status = .recent(date) }
        else { return }
        // A reason takes longer to read, and may be touched.
        let shown: UInt64 = failure == nil ? 3 : 8
        notice = Task { @MainActor in
            try? await Task.sleep(nanoseconds: shown * 1_000_000_000)
            if Task.isCancelled { return }
            status = nil
            notice = nil
        }
    }

    /// False when something else is in the way of showing it.
    @discardableResult
    func explain(_ reason: String) -> Bool {
        guard task == nil, notice == nil, held.isEmpty else { return false }
        status = .blocked(reason)
        notice = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if Task.isCancelled { return }
            status = nil
            notice = nil
        }
        return true
    }

    /// `manual`: asked for by the user, who is then told how it went even if it is the same as before.
    func start(_ sources: [AutoSync.Source], store: BookStore, manual: Bool = false) {
        // A run that only still shows how it ended does not stand in the way.
        if unfinished.isEmpty {
            task?.cancel()
            task = nil
        }
        guard task == nil, held.isEmpty, !sources.isEmpty, !away else { return }
        notice?.cancel()
        notice = nil
        status = nil
        (unfinished, interrupted) = (sources, [])
        task = Task { @MainActor in
            // Right after launch the window may not be up yet; the pages need one.
            for _ in 0..<10 where window == nil { await pause() }
            if Task.isCancelled { return }
            guard window != nil else { task = nil; return }
            let began = Date()
            let waiting = PendingInbox.shared.items.count
            let excluded = PendingInbox.shared.items.excludedCount
            (added, cardNote) = (0, nil)
            var finished = false
            var problems: [(source: AutoSync.Source, reason: String)] = []
            /// Failures the user has been told about before.
            var repeated: [String] = []
            for (index, source) in sources.enumerated() {
                AutoSync.tried(source)
                let title: String
                switch source {
                case .bank: title = T("華南銀行同步中")
                case .invoice: title = T("電子發票同步中")
                case .card(let card): title = T("\(card.name)同步中")
                }
                step = (title, index, sources.count)
                report(0)
                if away { SyncNotice.progress(title, Double(index) / Double(sources.count)) }
                let problem: String?
                switch source {
                case .bank: problem = await bank(store)
                case .invoice: problem = await invoices(store)
                case .card(let card): problem = await transit(card, store)
                }
                if Task.isCancelled { return }
                clearStage()
                if let problem {
                    if manual || !AutoSync.told(source, problem) { problems.append((source, problem)) } else { repeated.append(problem) }
                } else {
                    finished = true
                    AutoSync.succeeded(source)
                }
                if let problem { AutoSync.failed(source, why: problem) }
                unfinished.removeAll { $0 == source }
            }
            // Nothing but failures already told about: the run ends without a word.
            let listed = max(0, PendingInbox.shared.items.count - waiting)
            let silent = !repeated.isEmpty && problems.isEmpty && added == 0 && listed == 0
            if !silent {
                SyncNotice.post(finished: finished, added: added, waiting: listed,
                                excluded: max(0, PendingInbox.shared.items.excludedCount - excluded),
                                // Without any source finished, the notice has to say why.
                                problems: problems.map(\.reason) + (finished ? [] : repeated),
                                notes: sources.contains(.bank) && BankPortal.cardClosed
                                    ? [T("每月 1 號華南暫停簽帳卡查詢，刷卡紀錄明天再同步")] : manual ? [cardNote].compactMap { $0 } : [])
            }
            if Automation.notify { for problem in problems { AutoSync.tell(problem.source, problem.reason) } }
            // A run that ends at once would only flicker.
            let shown = Date().timeIntervalSince(began)
            if shown < 2 { try? await Task.sleep(nanoseconds: UInt64((2 - shown) * 1_000_000_000)) }
            if Task.isCancelled { return }
            // How it ended is said also when there was nothing new.
            if let problem = problems.first {
                status = .failed(problem.source, problem.reason)
                if !away, !ErrorAlert.sheetIsUp { AutoSync.tell(problem.source, problem.reason) }
            } else {
                status = silent ? nil : .done(added: added, problems: !finished)
            }
            if !silent { try? await Task.sleep(nanoseconds: problems.isEmpty ? 4_000_000_000 : 8_000_000_000) }
            // Cancelled means another run or a sync screen has taken over.
            if Task.isCancelled { return }
            status = nil
            task = nil
            if held.isEmpty { endGrace() }
        }
    }

    private var window: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
    }

    /// Behind the app's screens: a page that is in no window is slowed down or stopped by iOS.
    fileprivate func hide(_ view: WKWebView) {
        clearStage()
        let stage = UIView(frame: window?.bounds ?? CGRect(x: 0, y: 0, width: 390, height: 844))
        stage.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        stage.isUserInteractionEnabled = false
        stage.accessibilityElementsHidden = true
        // Opaque with a cover over it, as on the sync screens, rather than made transparent.
        let cover = UIView(frame: stage.bounds)
        cover.backgroundColor = .systemBackground
        for part in [view, cover] {
            part.frame = stage.bounds
            part.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            stage.addSubview(part)
        }
        window?.insertSubview(stage, at: 0)
        self.stage = stage
    }

    private func clearStage() {
        stage?.removeFromSuperview()
        stage = nil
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
        var unticked = 0, loading = 0, asked = false
        for _ in 0..<240 {
            if Task.isCancelled { return nil }
            await portal.tick()
            report(portal.progress)
            if portal.finished {
                added += portal.added
                cardNote = portal.cardNote
                return portal.problem.map { T("華南銀行") + "：" + $0 }
            }
            // The "are you human" box did not pass by itself; only the user may tick it.
            unticked = portal.verifying && !portal.verified ? unticked + 1 : 0
            // Behind the app the box may never load at all, so a blank one, or a login page that does
            // not finish loading, is brought to the front too.
            loading = portal.loginWaiting && !portal.verifying ? loading + 1 : 0
            if Task.isCancelled { return nil }
            if unticked > 3 || loading > 6, !asked, !away, UIApplication.shared.applicationState == .active {
                asked = true
                let passed = await ask(portal)
                if Task.isCancelled { return nil }
                hide(portal.webView())
                if !passed { break }
                unticked = 0
            }
            if unticked > 20 || portal.needsMapping { break }
            await pause()
        }
        // Out of steps with some periods read: they are not left to the next run.
        portal.keepWhatWasRead()
        added += portal.added
        return T("華南銀行：需要您開啟「銀行同步」完成")
    }

    /// Shows the bank's own verification box for the user to tick; the app does not tick it.
    /// Signing in carries on by itself once it has passed. False when closed or left too long.
    private func ask(_ portal: BankPortal) async -> Bool {
        var top = window?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        guard let top else { return false }
        AppLog.shared.write("華南登入等待驗證，帶到前景（\(portal.verifying ? "空白 \(portal.blanks) 次" : "頁面載入中")）")
        let sheet = UIHostingController(rootView: ChallengeView(portal: portal) { [weak self] in
            self?.challenge?.dismiss(animated: true)
        })
        challenge = sheet
        top.present(sheet, animated: true)
        for _ in 0..<80 {
            await pause()
            if Task.isCancelled { return false }
            let closed = sheet.presentingViewController == nil || sheet.isBeingDismissed
            if !closed { await portal.tick() }
            // Once the login is sent there is nothing left for the user to do here.
            if portal.signedIn || portal.verificationSubmitted {
                sheet.dismiss(animated: true)
                return true
            }
            if closed { return false }
        }
        sheet.dismiss(animated: true)
        return false
    }

    private func invoices(_ store: BookStore) async -> String? {
        let portal = InvoicePortal()
        if LoginGate.blocked(InvoicePortal.site) { return T("電子發票：上次登入沒有成功，請開啟「電子發票」確認帳密") }
        if portal.needsStart { return T("電子發票：請先手動同步一次") }
        hide(portal.makeWebView())
        for tick in 0..<160 {
            if Task.isCancelled { return nil }
            await portal.tick()
            // The page says nothing of how far it is; most runs end well within these steps.
            report(Double(tick) / 20)
            if portal.finished {
                added += portal.autoImport(portal.invoices, into: store)
                _ = store.takeError()
                // What was not booked automatically waits in the list for the user.
                guard PendingInbox.shared.change({ $0.add(portal.invoices, book: store.book) }) else {
                    return T("電子發票") + "：" + T("待匯入清單無法儲存，下次同步會再試")
                }
                if portal.incomplete { return T("電子發票") + "：" + T("部分月份沒有查到回應，下次會再查") }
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
        for tick in 0..<40 {
            if Task.isCancelled { return nil }
            await portal.tick()
            report(Double(tick) / 10)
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
        if Automation.write(card.rawValue) && PendingInbox.shared.ready {
            let doubtful = store.book.doubtful(rows).union(store.book.doubtfulTopUps(rows, accountId: accountId))
            var count = 0
            let had = Set(store.book.transactions.map(\.id))
            guard store.run({ count = try $0.importBankRows(rows, ledgerId: account.ledgerId, accountId: accountId,
                                                            learn: Automation.learn, skip: doubtful.union(gone)) }) else {
                return card.name + "：" + (store.takeError() ?? T("儲存失敗"))
            }
            added += count
            let unnamed = store.book.transactions
                .filter { !had.contains($0.id) && ($0.kind == .expense || $0.kind == .income) && $0.categoryId.isEmpty }.map(\.id)
            guard PendingInbox.shared.change({
                $0.add(rows, accountId: accountId, book: store.book)
                $0.queueReview(unnamed)
            }) else { return unkept }
        } else {
            guard PendingInbox.shared.change({ $0.add(rows, accountId: accountId, book: store.book) }) else { return unkept }
        }
        return nil
    }
}

private struct ChallengeView: View {
    @ObservedObject var portal: BankPortal
    let close: () -> Void

    private var ready: Bool { portal.verifying && portal.blanks == 0 }

    var body: some View {
        VStack(spacing: 16) {
            Text(ready ? T("請勾選下方的驗證") : T("正在載入驗證…")).font(.headline).themeColor(\.text)
            ZStack {
                HostedWeb(web: portal.webView())
                // The login page itself is not shown before it is cut down to the box.
                if !portal.verifying { Color.clear.themedPage() }
                if !ready { ProgressView() }
            }
            .frame(height: 90)
            Text(T("勾選後會自動登入並繼續同步")).font(.footnote).themeColor(\.muted)
            Button(T("取消"), action: close)
            Spacer()
        }
        .padding()
        .themedPage()
        .appTheme()
    }
}

/// Inside a view of its own, so that closing the sheet does not take the page with it.
private struct HostedWeb: UIViewRepresentable {
    let web: WKWebView

    func makeUIView(context: Context) -> UIView {
        let box = UIView()
        web.removeFromSuperview()
        web.frame = box.bounds
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        web.isUserInteractionEnabled = true
        web.alpha = 1
        web.accessibilityElementsHidden = false
        box.addSubview(web)
        return box
    }

    func updateUIView(_ view: UIView, context: Context) {}
}

/// The notices of a sync: how far it is while the app is away, and that it is over.
enum SyncNotice {
    static let id = "sync.done"
    private static let progressId = "sync.progress"

    private static func bar(_ progress: Double) -> String {
        let full = Int((min(max(progress, 0), 1) * 10).rounded(.down))
        return String(repeating: "▓", count: full) + String(repeating: "░", count: 10 - full) + " \(full * 10)%"
    }

    /// Replaces the one before it, without a sound.
    static func progress(_ title: String, _ progress: Double) {
        show(title, bar(progress))
    }

    static func paused() {
        show(T("同步中斷"), T("回到 App 後繼續"))
    }

    private static func show(_ title: String, _ body: String) {
        guard Automation.notify else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: progressId, content: content, trigger: nil))
    }

    static func clearProgress() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [progressId])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [progressId])
    }

    static func post(finished: Bool, added: Int, waiting: Int, excluded: Int = 0, problems: [String],
                     notes: [String] = []) {
        clearProgress()
        guard Automation.notify else { return }
        var lines = problems
        if finished && excluded > 0 { lines.insert(T("\(excluded) 筆已記過，已排除"), at: 0) }
        if finished {
            lines.insert(added + waiting == 0 ? T("沒有新明細") : T("新增 \(added) 筆，\(waiting) 筆待確認"), at: 0)
        }
        lines += notes
        if finished && problems.isEmpty { lines.append(bar(1)) }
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
