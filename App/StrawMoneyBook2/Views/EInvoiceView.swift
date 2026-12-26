import SwiftUI
import WebKit
import StrawCore

/// 電子發票：在 App 內登入財政部平台查詢載具發票，勾選後記成支出。
/// Everything happens in Apple's WebKit on this device; StrawMB never sees or stores the password.
struct EInvoiceView: View {
    /// Set when shown by sync-on-open.
    var onFinished: (() -> Void)? = nil

    @State private var showPage = false
    private var hidden: Bool { Automation.sync && !showPage }
    @EnvironmentObject private var store: BookStore
    @EnvironmentObject private var membership: Membership
    @StateObject private var portal = InvoicePortal()
    @State private var choosing = false
    @State private var signed = Consent.record != nil
    @State private var settingLogin = false
    @State private var showingRules = false
    @EnvironmentObject private var bookStore: BookStore

    var body: some View {
        Group {
            if membership.isMember && !signed {
                ConsentView { signed = true }
            } else if membership.isMember {
                VStack(spacing: 0) {
                    if !hidden { Text(portal.status).font(.footnote).foregroundColor(.secondary).padding(8) }
                    ZStack {
                        PortalWebView(portal: portal).accessibilityHidden(hidden)
                        if hidden {
                            PortalCover(status: portal.status, captcha: portal.captcha, finished: portal.finished,
                                        hasLogin: Automation.login && LoginVault.has(InvoicePortal.site),
                                        submit: { portal.submit($0) }, setUpLogin: { settingLogin = true },
                                        reload: { portal.reload() })
                        }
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
        .navigationTitle(T("電子發票"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if signed && membership.isMember {
                Menu {
                    Button(T("自動登入設定")) { settingLogin = true }
                    Button(showPage ? T("隱藏網頁") : T("顯示網頁（疑難排解）")) { showPage.toggle() }
                    Button(T("自動登入與同步設定")) { showingRules = true }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .sheet(isPresented: $settingLogin, onDismiss: { portal.restartIfChanged() }) {
            LoginForm(site: InvoicePortal.site, fields: [(T("手機號碼"), false), (T("驗證碼（載具密碼）"), true)])
        }
        .sheet(isPresented: $choosing, onDismiss: {
            guard portal.finished else { return }
            if portal.invoices.allSatisfy({ bookStore.book.hasInvoice($0.number) }) { InvoicePortal.markSynced() }
            onFinished?()
        }) {
            InvoiceImportForm(invoices: portal.invoices)
        }
        .onChange(of: portal.finished) { done in
            guard done else { return }
            portal.autoImport(portal.invoices, into: bookStore)
            // Not all booked: automatic booking is off, or the account was never chosen.
            if !portal.invoices.allSatisfy({ bookStore.book.hasInvoice($0.number) }) { choosing = true }
            else {
                InvoicePortal.markSynced()
                onFinished?()
            }
        }
        .sheet(isPresented: $showingRules) { NavigationView { AutomationView() }.navigationViewStyle(.stack) }
        .onAppear { portal.restartIfChanged() }
        .onChange(of: portal.invoices) { portal.autoImport($0, into: bookStore) }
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
final class InvoicePortal: NSObject, ObservableObject, WKScriptMessageHandler {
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
    private var filled = false
    private var queried = false
    private var waited = 0
    private var month = 0
    private var clicks = 0

    var seen = BankPortal.settings

    func restartIfChanged() {
        guard seen != BankPortal.settings else { return }
        seen = BankPortal.settings
        reload()
    }

    func reload() {
        (filled, queried, finished, clicks, month, captcha) = (false, false, false, 0, 0, nil)
        status = T("正在連線…")
        view?.load(URLRequest(url: Self.login))
    }

    /// Fills the login, then opens the carrier query and runs it (SMB `NatGovEInvoiceAutomation`).
    @MainActor
    func tick() async {
        guard let view, !view.isLoading, let host = view.url?.host,
              host == "einvoice.nat.gov.tw" || host.hasSuffix(".einvoice.nat.gov.tw") else { return }
        if await run("!!document.querySelector('#mobile_phone')") as? Bool == true {
            (queried, clicks, month, finished) = (false, 0, 0, false)
            if !filled, Automation.login, LoginVault.has(Self.site) {
                filled = true
                if let fields = LoginVault.load(Self.site), fields.count == 2 {
                    _ = await run(Self.fillScript + "(" + jsLiteral(fields) + ")")
                    status = T("帳密已填好，請輸入驗證碼並按登入。")
                }
            }
            if filled {
                captcha = await view.captchaImage("img[alt*='驗證'], img[src^='data:image'], img[src*='captcha']")
            }
            return
        }
        captcha = nil
        guard Automation.sync, !finished else { return }
        let ranges = Self.ranges()
        if queried {
            // Give the platform's answer time to arrive before the next month.
            waited += 1
            guard waited >= 6 else { return }
            month += 1
            if month >= ranges.count {
                finished = true
                return
            }
            (queried, clicks) = (false, 0)
        }
        let result = await run(Self.queryScript + "(" + jsLiteral([ranges[month], clicks < 3]) + ")") as? String
        if result == "queried" {
            queried = true
            waited = 0
            status = T("已送出查詢")
        } else if result == "clicked" {
            clicks += 1
        }
    }

    static func markSynced() { UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastKey) }

    func submit(_ code: String) {
        captcha = nil
        view?.evaluateJavaScript("""
        (function(code){ var el = document.querySelector('#captcha'), b = document.querySelector('#submitBtn');
          if (!el || !b) return;
          el.value = code; el.dispatchEvent(new Event('input', {bubbles: true})); el.dispatchEvent(new Event('change', {bubbles: true}));
          b.click(); })(
        """ + jsLiteral(code) + ");")
    }

    /// First and last ROC day of each month to query, from the last sync (two days earlier, because
    /// shops may upload late) to today. At most six months back.
    private static func ranges() -> [[String]] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Taipei") ?? .current
        let now = Date()
        let last = UserDefaults.standard.double(forKey: lastKey)
        let monthStart = calendar.dateInterval(of: .month, for: now)?.start ?? now
        let earliest = calendar.date(byAdding: .month, value: -5, to: monthStart) ?? monthStart
        var day = last > 0 ? max(Date(timeIntervalSince1970: last - 2 * 86400), earliest) : monthStart
        func roc(_ date: Date) -> String {
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            return String(format: "%03d/%02d/%02d", (c.year ?? 1970) - 1911, c.month ?? 1, c.day ?? 1)
        }
        var out: [[String]] = []
        while day <= now, let month = calendar.dateInterval(of: .month, for: day) {
            out.append([roc(day), roc(min(month.end.addingTimeInterval(-1), now))])
            day = month.end
        }
        return out
    }

    /// Once the user has imported by hand, later invoices go to the same account and category.
    func autoImport(_ invoices: [EInvoice], into store: BookStore) {
        let defaults = UserDefaults.standard
        guard Automation.write, let accountId = defaults.string(forKey: "einvoice.account"),
              let categoryId = defaults.string(forKey: "einvoice.category"),
              store.activeAccounts.contains(where: { $0.id == accountId }) else { return }
        let fresh = invoices.filter { !store.book.hasInvoice($0.number) }
        guard !fresh.isEmpty else { return }
        let ledgerId = store.activeLedgerId
        if store.run({ _ = try $0.importInvoices(fresh, ledgerId: ledgerId, accountId: accountId, categoryId: categoryId) }) {
            status = T("已自動匯入 \(fresh.count) 張發票")
        }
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
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.load(URLRequest(url: Self.login))
        self.view = view
        return view
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        // Only the government platform may hand over invoices.
        let host = message.frameInfo.securityOrigin.host
        guard host == "einvoice.nat.gov.tw" || host.hasSuffix(".einvoice.nat.gov.tw"),
              let text = message.body as? String else { return }
        let known = Set(invoices.map(\.number))
        let new = EInvoice.parse(json: text).filter { !known.contains($0.number) }
        if !new.isEmpty { invoices = (invoices + new).sorted { $0.dayKey > $1.dayKey } }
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
    @State private var loaded = false

    var body: some View {
        SheetForm(title: T("匯入發票"), save: {
            guard !picked.isEmpty else { return T("請選擇發票") }
            let chosen = invoices.filter { picked.contains($0.number) }
            let ledgerId = store.activeLedgerId
            let result = store.formResult(store.run {
                _ = try $0.importInvoices(chosen, ledgerId: ledgerId, accountId: accountId, categoryId: categoryId)
            })
            if result == nil {
                UserDefaults.standard.set(accountId, forKey: "einvoice.account")
                UserDefaults.standard.set(categoryId, forKey: "einvoice.category")
            }
            return result
        }) {
            AccountPicker(title: T("帳戶"), selection: $accountId)
            GroupedPicker(title: T("分類"), selection: $categoryId, groups: categoryGroups(store.categories(kind: .expense)))
            ForEach(invoices) { invoice in
                let done = store.book.hasInvoice(invoice.number)
                Button {
                    if picked.contains(invoice.number) { picked.remove(invoice.number) } else { picked.insert(invoice.number) }
                } label: {
                    HStack {
                        Image(systemName: done ? "checkmark.seal" : picked.contains(invoice.number) ? "checkmark.circle.fill" : "circle")
                        VStack(alignment: .leading) {
                            Text(invoice.merchant.isEmpty ? invoice.number : invoice.merchant).foregroundColor(.primary)
                            Text(done ? T("\(invoice.dayKey) · 已匯入") : invoice.dayKey)
                                .font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Text("\(invoice.amount)").foregroundColor(.primary).monospacedDigit()
                    }
                }
                .disabled(done)
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            picked = Set(invoices.map(\.number).filter { !store.book.hasInvoice($0) })
        }
    }
}
