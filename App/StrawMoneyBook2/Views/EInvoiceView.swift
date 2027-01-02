import SwiftUI
import WebKit
import StrawCore

/// 電子發票：在 App 內登入財政部平台查詢載具發票，勾選後記成支出。
/// Everything happens in Apple's WebKit on this device; StrawMB never sees or stores the password.
struct EInvoiceView: View {
    @State private var showPage = false
    private var hidden: Bool { Automation.sync(InvoicePortal.site) && !showPage && !portal.needsHelp }
    @EnvironmentObject private var store: BookStore
    @EnvironmentObject private var membership: Membership
    @StateObject private var portal = InvoicePortal(asking: true)
    @State private var choosing = false
    @State private var signed = Consent.record != nil
    @State private var settingLogin = false
    @State private var showingRules = false
    @EnvironmentObject private var bookStore: BookStore

    @AppStorage("einvoice.account") private var autoAccount = ""

    var body: some View {
        Group {
            if membership.isMember && !signed {
                ConsentView { signed = true }
            } else if membership.isMember {
                VStack(spacing: 0) {
                    if portal.needsConfirm {
                        Button(T("用已儲存的帳密登入")) { portal.confirmLogin() }.padding(8)
                    }
                    if !hidden { Text(portal.status).font(.footnote).themeColor(\.muted).padding(8) }
                    if !hidden, portal.needsStart, Automation.sync(InvoicePortal.site) {
                        Button(T("開始同步")) { portal.confirmStart() }.padding(.bottom, 8)
                    }
                    ZStack {
                        PortalWebView(portal: portal).accessibilityHidden(hidden)
                        if hidden {
                            PortalCover(status: portal.status, captcha: portal.captcha, finished: portal.finished,
                                        hasLogin: Automation.login(InvoicePortal.site) && LoginVault.has(InvoicePortal.site),
                                        submit: { portal.submit($0) }, setUpLogin: { settingLogin = true },
                                        reload: { portal.reload() }, start: $portal.start,
                                        earliest: InvoicePortal.earliest, needsStart: portal.needsStart,
                                        confirmStart: { portal.confirmStart() },
                                        startHint: nil)
                        }
                    }
                    // Without an account only invoices matching a bank entry are written.
                    // Stays in view, so that a wrong pick can be put right.
                    if Automation.write(InvoicePortal.site) {
                        VStack(spacing: 4) {
                            GroupedPicker(title: T("自動寫入帳戶"), selection: $autoAccount,
                                          groups: accountGroups(bookStore.activeAccounts.filter {
                                              $0.currencyCode == LedgerBook.baseCurrency
                                          }))
                            Text(T("選定帳戶後，新發票才會自動寫入。")).font(.footnote).themeColor(\.muted)
                        }
                        .padding(.horizontal, 16)
                    }
                    Button(T("匯入查到的發票（\(portal.invoices.count)）")) { choosing = true }
                        .disabled(portal.invoices.isEmpty)
                        .padding(12)
                }
            } else {
                VStack(spacing: 12) {
                    Text(T("載具同步僅限會員使用"))
                    NavigationLink(T("會員權益")) { MembershipView() }
                }
            }
        }
        .modifier(LearningPrompt())
        .navigationTitle(T("電子發票"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if signed && membership.isMember {
                Menu {
                    Button(T("帳號設定")) { settingLogin = true }
                    Button(showPage ? T("隱藏網頁") : T("顯示網頁（疑難排解）")) { showPage.toggle() }
                    Button(T("自動登入與同步設定")) { showingRules = true }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .sheet(isPresented: $settingLogin, onDismiss: { portal.restartIfChanged() }) {
            SourceSettingsSheet(site: .invoice)
        }
        .sheet(isPresented: $choosing, onDismiss: {
            guard portal.finished else { return }
            if !portal.incomplete, portal.invoices.allSatisfy({ bookStore.book.hasInvoice($0.number) }) { portal.advance() }
        }) {
            InvoiceImportForm(invoices: portal.invoices)
        }
        .onChange(of: portal.finished) { done in
            guard done else { return }
            portal.autoImport(portal.invoices, into: bookStore)
            // What was not booked automatically waits in the list for the user.
            let kept = PendingInbox.shared.change { $0.add(portal.invoices, book: bookStore.book) }
            if !kept { portal.status = T("待匯入清單無法儲存，下次同步會再試") }
            else if portal.incomplete { portal.status = T("部分月份沒有查到回應，下次會再查") }
            else { portal.advance() }
        }
        .sheet(isPresented: $showingRules, onDismiss: { portal.restartIfChanged() }) { NavigationView { AutomationView() }.navigationViewStyle(.stack) }
        .themedPage()
        .onAppear {
            BackgroundSync.shared.hold("einvoice")
            portal.restartIfChanged()
            portal.refreshStart()
        }
        .onDisappear { BackgroundSync.shared.release("einvoice") }
        .onChange(of: portal.invoices) { portal.autoImport($0, into: bookStore) }
        .onChange(of: autoAccount) { _ in portal.autoImport(portal.invoices, into: bookStore) }
        .task {
            await Consent.upload()
            while !Task.isCancelled {
                if signed && membership.isMember { await portal.tick() }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }
}

/// Collects invoices from the platform's own query responses as the user browses.
final class InvoicePortal: NSObject, ObservableObject, WKScriptMessageHandler, WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        status = T("無法連線：\(error.localizedDescription)")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { reload() }

    static let login = URL(string: "https://www.einvoice.nat.gov.tw/accounts/login/mw")!
    @Published private(set) var invoices: [EInvoice] = []

    /// Copies the JSON the page receives to the app; the page itself behaves as before.
    private static let hook = """
    (function(){
      function push(t){ try { if (t && t.length > 1) window.webkit.messageHandlers.invoices.postMessage(String(t)); } catch(e){} }
      var f = window.fetch;
      if (f) window.fetch = function(){ return f.apply(this, arguments).then(function(r){
        try { if (/json/i.test(r.headers.get('content-type') || '')) r.clone().text().then(push); } catch(e){}
        return r; }); };
      var send = XMLHttpRequest.prototype.send;
      XMLHttpRequest.prototype.send = function(){
        this.addEventListener('load', function(){
          try { if (/json/i.test(this.getResponseHeader('content-type') || ''))
            push(this.responseType === 'json' ? JSON.stringify(this.response) : this.responseText); } catch(e){}
        });
        return send.apply(this, arguments);
      };
    })();
    """

    static let site = "einvoice"
    @Published var status = T("正在連線…")
    private weak var view: WKWebView?
    @Published private(set) var captcha: UIImage?
    @Published private(set) var finished = false
    private static let lastKey = "einvoice.last"

    /// The platform keeps about six months.
    static var earliest: Date {
        let month = Taipei.calendar.dateInterval(of: .month, for: Date())?.start ?? Date()
        return Taipei.calendar.date(byAdding: .month, value: -5, to: month) ?? month
    }

    private static var lastRun: Date? {
        let time = UserDefaults.standard.double(forKey: lastKey)
        return time > 0 ? Date(timeIntervalSince1970: time) : nil
    }

    private static let firstKey = "einvoice.first"

    /// The day chosen for the first sync, kept until one has finished.
    private static var firstChosen: Date? {
        let time = UserDefaults.standard.double(forKey: firstKey)
        return time > 0 ? Date(timeIntervalSince1970: time) : nil
    }

    private var picked: Date?
    /// What was picked when the run's range was fixed.
    private var askedPick: Date?
    @Published var start = InvoicePortal.lastRun ?? InvoicePortal.firstChosen
        ?? Taipei.calendar.dateInterval(of: .month, for: Date())?.start ?? Date() {
        didSet {
            picked = start
            if InvoicePortal.lastRun == nil {
                UserDefaults.standard.set(start.timeIntervalSince1970, forKey: InvoicePortal.firstKey)
            }
        }
    }
    @Published private(set) var needsStart = InvoicePortal.lastRun == nil && InvoicePortal.firstChosen == nil

    /// The screen: every visit waits for the user to look at the day and press the button. A run
    /// behind the app does not.
    convenience init(asking: Bool) {
        self.init()
        if asking { needsStart = true }
    }

    func confirmStart() {
        // Later on a day left as it was still asks from a little before the last run.
        if Self.lastRun == nil {
            picked = start
            UserDefaults.standard.set(start.timeIntervalSince1970, forKey: Self.firstKey)
        }
        needsStart = false
        // A login page left open for long may have run out.
        if Date().timeIntervalSince(loadedAt) > 180 { reload() }
    }
    private var loadedAt = Date()

    /// Everything was read: the date field moves on to today, and the next run asks from a little
    /// before it.
    func advance() {
        Self.markSynced()
        // A day picked since has not been asked from yet.
        guard picked == askedPick else { return }
        start = Date()
        (picked, askedPick) = (nil, nil)
    }

    /// A screen left open may have been overtaken by a run behind the app.
    func refreshStart() {
        guard needsStart || finished, picked == nil, let day = Self.lastRun, day != start else { return }
        start = day
        picked = nil
    }
    private var filled = false
    /// The picture code is read for the user a few times per visit.
    private var codeTries = 0
    private var codeTried: Data?
    private var queried = false
    private var directTried = false
    private var waited = 0
    private var month = 0
    private var clicks = 0
    /// The query page was not recognised: the website is shown for the user to press 查詢.
    @Published private(set) var needsHelp = false
    private var stuck = 0
    /// Query answers the page has received, and how many there were when the last one was asked.
    private var answers = 0
    private var answersAsked = 0
    /// Some month was not answered: the next sync asks from the same day again.
    private(set) var incomplete = false
    @Published private(set) var needsConfirm = false

    func confirmLogin() {
        LoginGate.clear(Self.site)
        (needsConfirm, codeTries, codeTried) = (false, 0, nil)
    }

    private func signedIn() {
        needsConfirm = false
        LoginGate.clear(Self.site)
    }

    static func forgetProgress() { UserDefaults.standard.removeObject(forKey: lastKey) }

    var seen = InvoicePortal.settings

    static var settings: String { "\(LoginVault.revision)-\(Automation.login(site))-\(Automation.sync(site))" }

    func restartIfChanged() {
        guard seen != Self.settings else { return }
        seen = Self.settings
        reload()
    }

    func reload() {
        (filled, queried, finished, clicks, month, captcha) = (false, false, false, 0, 0, nil)
        directTried = false
        (codeTries, codeTried) = (0, nil)
        (needsHelp, stuck) = (false, 0)
        (answers, answersAsked, incomplete) = (0, 0, false)
        needsConfirm = false
        status = T("正在連線…")
        loadedAt = Date()
        view?.load(URLRequest(url: Self.login))
    }

    /// Fills the login, then opens the carrier query and runs it (SMB `NatGovEInvoiceAutomation`).
    @MainActor
    func tick() async {
        // Not even signed in before the button is pressed.
        if Automation.sync(Self.site), needsStart { return }
        guard let view, !view.isLoading, view.url?.scheme == "https", let host = view.url?.host,
              host == "einvoice.nat.gov.tw" || host.hasSuffix(".einvoice.nat.gov.tw") else { return }
        if await run("!!document.querySelector('#mobile_phone')") as? Bool == true {
            (queried, clicks, month, finished, directTried) = (false, 0, 0, false, false)
            (needsHelp, stuck) = (false, 0)
            if !filled, Automation.login(Self.site), LoginVault.has(Self.site) {
                filled = true
                if let fields = LoginVault.load(Self.site), fields.count == 2 {
                    _ = await run(Self.fillScript + "(" + jsLiteral(fields) + ")")
                    status = T("帳密已填好，請輸入驗證碼並按登入。")
                }
            }
            if filled {
                captcha = await view.captchaImage("img[alt*='驗證'], img[src^='data:image'], img[src*='captcha']")
                await enterCode()
            }
            return
        }
        captcha = nil
        // Proof of being in: the page asked for invoices. A blank or error page is not.
        if !invoices.isEmpty { signedIn() } else if await run("!!window.__smbApi") as? Bool == true { signedIn() }
        guard Automation.sync(Self.site), !finished, !needsStart else { return }
        // Once the page has asked for invoices itself, every month is asked for the same way.
        if !directTried, await run("!!window.__smbApi") as? Bool == true {
            directTried = true
            askedPick = picked
            if await queryDirect() {
                (needsHelp, finished) = (false, true)
                return
            }
        }
        if needsHelp {
            // The user queries by hand; once something has arrived, carry on as usual.
            if !invoices.isEmpty {
                waited += 1
                // Only the dates on the page were asked for.
                if waited >= 6 { (incomplete, finished) = (true, true) }
            }
            return
        }
        if month == 0, !queried { askedPick = picked }
        let ranges = ranges().map { [Self.roc($0.start), Self.roc($0.end)] }
        if queried {
            // Give the platform's answer time to arrive before the next month.
            waited += 1
            guard waited >= 6 else { return }
            if answers == answersAsked {
                if waited < 20 { return }
                incomplete = true
            }
            month += 1
            if month >= ranges.count {
                finished = true
                return
            }
            (queried, clicks) = (false, 0)
        }
        // The day was moved later half way.
        guard month < ranges.count else { finished = true; return }
        answersAsked = answers
        let result = await run(Self.queryScript + "(" + jsLiteral([ranges[month], clicks < 3]) + ")") as? String
        if result == "queried" || result == "pressed" || result == "clicked" { signedIn() }
        if result == "queried" {
            queried = true
            waited = 0
            status = T("已送出查詢")
        } else if result == "pressed" {
            // Pressed 查詢 without knowing the date fields, so there is only the one query.
            (queried, waited, month) = (true, 0, ranges.count - 1)
            incomplete = true
            status = T("已送出查詢")
        } else if result == "clicked" {
            clicks += 1
        } else if filled {
            stuck += 1
            if stuck == 8 {
                needsHelp = true
                waited = 0
                status = T("認不出查詢頁。請在下方網頁按「查詢」，查到的發票會自動收下。")
                let shape = await run(Self.shapeScript) as? String ?? ""
                AppLog.shared.write("發票查詢頁結構：\(shape)")
            }
        }
    }

    /// Reads a new picture code and logs in with it; only after the saved login was filled in.
    @MainActor
    private func enterCode() async {
        guard codeTries < 3, Automation.sync(Self.site), Automation.login(Self.site), LoginVault.has(Self.site),
              !needsConfirm, let image = captcha, let data = image.pngData(), data != codeTried else { return }
        // Another try only when the site says the picture code was wrong, never the password.
        let wrongCode = codeTries > 0
            ? await run("/驗證碼.{0,8}(錯|不正確|不符|有誤)/.test(document.body.innerText)") as? Bool == true : false
        if LoginGate.blocked(Self.site) && !wrongCode {
            needsConfirm = true
            status = T("上次登入沒有成功。請確認帳密後再送出。")
            return
        }
        codeTried = data
        codeTries += 1
        let code = await image.readCode()
        guard (4...8).contains(code.count) else { return }
        status = T("驗證完成，正在登入並同步…")
        AppLog.shared.write("發票自動輸入驗證碼（第 \(codeTries) 次）")
        LoginGate.attempt(Self.site)
        submit(code)
    }

    /// All months and all pages of each, without pressing anything. false: carry on by clicking.
    @MainActor
    private func queryDirect() async -> Bool {
        guard let view else { return false }
        status = T("查詢中…")
        let months = ranges().map { [$0.start.description, $0.end.description] }
        let result = await DirectRequest.call(view, DirectRequest.invoiceQuery, ["ranges": months])
        let pages = result["pages"] as? [String]
        let found = pages?.flatMap { EInvoice.parse(json: $0) }
        // Nothing at all although the page itself got some: the request was not understood.
        guard let found, !(found.isEmpty && (!invoices.isEmpty || pages?.isEmpty == false)) else {
            AppLog.shared.write("發票直接查詢失敗：\(result["why"] as? String ?? "無結果")")
            return false
        }
        add(found)
        AppLog.shared.write("發票直接查詢 \(months.count) 個月，\(found.count) 張")
        return true
    }

    private func add(_ found: [EInvoice]) {
        var known = Set(invoices.map(\.number))
        let new = found.filter { known.insert($0.number).inserted }
        if !new.isEmpty { invoices = (invoices + new).sorted { $0.dayKey > $1.dayKey } }
    }

    private static func roc(_ day: CivilDate) -> String {
        String(format: "%03d/%02d/%02d", day.year - 1911, day.month, day.day)
    }

    /// Field names and the labels of buttons about querying; other text is blanked.
    private static let shapeScript = """
    (function(){
      function label(e) { var t = (e.innerText || '').trim().slice(0, 12);
        return /查詢|搜尋|發票|載具|日期|期別|月份|消費/.test(t) ? t.replace(/[0-9]/g, '9') : (t ? '字' : ''); }
      var inputs = Array.from(document.querySelectorAll('input:not([type=hidden]),select')).slice(0, 20).map(function(e){
        return [e.tagName, e.type || '', e.id, e.name, e.placeholder || '', String(e.className).slice(0, 40)].join('/'); });
      var buttons = Array.from(document.querySelectorAll('button,a')).slice(0, 60).map(function(e){
        var href = (e.getAttribute('href') || '').split('?')[0];
        return label(e) + (e.id ? '#' + e.id : '') + (/btc/.test(href) ? '@' + href : ''); }).filter(Boolean);
      return location.pathname + ' | ' + inputs.join(' ; ') + ' | ' + buttons.join(' ; ');
    })();
    """

    static func markSynced() {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastKey)
        AutoSync.succeeded(.invoice)
    }

    func submit(_ code: String) {
        captcha = nil
        view?.evaluateJavaScript("""
        (function(code){ var el = document.querySelector('#captcha'), b = document.querySelector('#submitBtn');
          if (!el || !b) return;
          el.value = code; el.dispatchEvent(new Event('input', {bubbles: true})); el.dispatchEvent(new Event('change', {bubbles: true}));
          b.click(); })(
        """ + jsLiteral(code) + ");")
    }

    /// The months to query. Without a date set by the user it starts two days before the last
    /// sync, because shops may upload late.
    private func ranges() -> [DayRange] {
        let since = picked ?? Self.lastRun.map { $0.addingTimeInterval(-2 * 86400) } ?? Self.firstChosen ?? start
        return SyncRange.months(from: Taipei.day(max(since, Self.earliest)), to: Taipei.day(Date()))
    }

    /// Books what can be booked by itself: an invoice whose card payment the bank already booked joins
    /// that entry; new ones go to the account of the last import by hand, if there was one.
    @discardableResult
    func autoImport(_ invoices: [EInvoice], into store: BookStore) -> Int {
        let defaults = UserDefaults.standard
        guard Automation.write(Self.site), PendingInbox.shared.ready else { return 0 }
        let fresh = PendingInbox.shared.items.wanted(invoices).filter { !store.book.hasInvoice($0.number) }
        guard !fresh.isEmpty else { return 0 }
        let ledgerId = store.activeLedgerId
        let accountId = defaults.string(forKey: "einvoice.account").flatMap { id in
            store.activeAccounts.contains(where: { $0.id == id && $0.currencyCode == LedgerBook.baseCurrency }) ? id : nil
        }
        var result = AutoImportResult()
        let forced = Set(PendingInbox.shared.items.forced ?? [])
        guard store.run({ result = try $0.autoImportInvoices(fresh, ledgerId: ledgerId, accountId: accountId,
                                                            learn: Automation.learn, forced: forced) }) else { return 0 }
        PendingInbox.shared.change {
            $0.invoiceLedgerId = ledgerId
            $0.queueReview(result.review, resolved: result.resolved)
            $0.prune(book: store.book)
        }
        let booked = result.added + result.merged
        if booked > 0 { status = T("已自動匯入 \(booked) 張發票") }
        return booked
    }

    @MainActor
    private func run(_ script: String) async -> Any? {
        guard let view else { return nil }
        return await withCheckedContinuation { done in
            view.evaluateJavaScript(script) { result, _ in done.resume(returning: result) }
        }
    }

    private static let fillScript = """
    (function(f){
      function set(q, v) { var el = document.querySelector(q); if (!el) return;
        el.value = v; el.dispatchEvent(new Event('input', {bubbles: true})); el.dispatchEvent(new Event('change', {bubbles: true})); }
      set('#mobile_phone', f[0]); set('#password', f[1]);
      var c = document.querySelector('#captcha'); if (c) c.focus();
      return true;
    })
    """

    private static let queryScript = """
    (function(cfg){
      var start = document.querySelector("input[name='startDate'],#startDate");
      var end = document.querySelector("input[name='endDate'],#endDate");
      var button = document.querySelector("#btnQuery,button[type='submit']");
      if (start && end && button) {
        [[start, cfg[0][0]], [end, cfg[0][1]]].forEach(function(p){ p[0].value = p[1];
          p[0].dispatchEvent(new Event('input', {bubbles: true})); p[0].dispatchEvent(new Event('change', {bubbles: true})); });
        button.click(); return 'queried';
      }
      var press = Array.from(document.querySelectorAll('button')).find(function(b){
        return (b.innerText || '').trim() === '查詢' && !b.disabled && b.offsetParent; });
      if (press) { press.click(); return 'pressed'; }
      var nav = document.querySelector("a[href*='btc']");
      if (nav && cfg[1]) { nav.click(); return 'clicked'; }
      return 'idle';
    })
    """

    func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.hook, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        configuration.userContentController.add(WeakHandler(self), name: "invoices")
        configuration.userContentController.addUserScript(
            WKUserScript(source: DirectRequest.invoiceCapture, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self
        view.load(URLRequest(url: Self.login))
        self.view = view
        return view
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        // Only the government platform may hand over invoices.
        let host = message.frameInfo.securityOrigin.host
        guard host == "einvoice.nat.gov.tw" || host.hasSuffix(".einvoice.nat.gov.tw"),
              let text = message.body as? String else { return }
        if text.contains("\"content\"") { answers += 1 }
        add(EInvoice.parse(json: text))
    }

    /// The content controller keeps its handler alive, so it only gets a weak link back.
    private final class WeakHandler: NSObject, WKScriptMessageHandler {
        weak var target: InvoicePortal?
        init(_ target: InvoicePortal) { self.target = target }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            target?.userContentController(controller, didReceive: message)
        }
    }
}

struct PortalWebView: UIViewRepresentable {
    let portal: InvoicePortal
    func makeUIView(context: Context) -> WKWebView { portal.makeWebView() }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

struct InvoiceImportForm: View {
    let invoices: [EInvoice]

    @EnvironmentObject private var store: BookStore
    @State private var picked: Set<String> = []
    @State private var accountId = ""
    @State private var categoryId = ""
    @State private var suggested: [String: ImportChoice] = [:]
    @State private var edited: [String: ImportChoice] = [:]
    @State private var loaded = false

    var body: some View {
        SheetForm(title: T("確認匯入發票"), save: {
            guard !picked.isEmpty else { return T("請選擇發票") }
            let chosen = invoices.filter { picked.contains($0.number) }
            let ledgerId = store.activeLedgerId
            let result = store.formResult(store.run {
                _ = try $0.importInvoices(chosen, ledgerId: ledgerId, accountId: accountId, categoryId: categoryId,
                                          learn: Automation.learn, choices: suggested.merging(edited) { $1 })
                $0.markConfirmed(ids: Set(chosen.map { "einvoice-" + $0.number }))
            })
            if result == nil {
                UserDefaults.standard.set(accountId, forKey: "einvoice.account")
                UserDefaults.standard.set(categoryId, forKey: "einvoice.category")
            }
            return result
        }) {
            AccountPicker(title: T("帳戶"), selection: $accountId)
            GroupedPicker(title: T("判斷不出時的分類"), selection: $categoryId,
                          groups: categoryGroups(store.categories(kind: .expense)), emptyLabel: T("未分類"))
            ForEach(invoices) { invoice in
                let done = store.book.hasInvoice(invoice.number)
                Section {
                    Button {
                        if picked.contains(invoice.number) { picked.remove(invoice.number) } else { picked.insert(invoice.number) }
                    } label: {
                        HStack {
                            SelectMark(on: picked.contains(invoice.number), done: done)
                            EntryRow(title: invoice.merchant.isEmpty ? invoice.number : invoice.merchant,
                                     detail: done ? T("\(invoice.dayKey) · 已匯入") : invoice.dayKey,
                                     amount: "\(invoice.amount)")
                        }
                    }
                    .disabled(done)
                    if !done && picked.contains(invoice.number) {
                        ChoiceRows(categories: store.categories(kind: .expense), income: false,
                                   choice: binding(invoice.number))
                    }
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            // What a bank or card seems to have booked starts unpicked.
            let doubtful = store.book.doubtful(invoices)
            picked = Set(invoices.map(\.number).filter { !store.book.hasInvoice($0) && !doubtful.contains($0) })
            let defaults = UserDefaults.standard
            accountId = defaults.string(forKey: "einvoice.account") ?? accountId
            categoryId = defaults.string(forKey: "einvoice.category") ?? categoryId
            suggest()
        }
        .onChange(of: accountId) { _ in suggest() }
        .onChange(of: categoryId) { _ in suggest() }
    }

    private func suggest() {
        suggested = store.book.invoiceChoices(invoices, ledgerId: store.activeLedgerId, accountId: accountId,
                                              fallback: categoryId, learn: Automation.learn)
    }

    private func binding(_ number: String) -> Binding<ImportChoice> {
        Binding(get: { edited[number] ?? suggested[number] ?? ImportChoice(categoryId: categoryId, reimbursable: false) },
                set: { edited[number] = $0 })
    }
}
