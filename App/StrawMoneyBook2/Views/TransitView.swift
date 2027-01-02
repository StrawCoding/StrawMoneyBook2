import SwiftUI
import WebKit
import StrawCore

extension TransitCard {
    var name: String {
        switch self {
        case .easycard: return T("悠遊卡")
        case .ipass: return T("一卡通")
        case .icash: return "icash 2.0"
        }
    }

    var queryURL: URL {
        switch self {
        case .easycard: return URL(string: "https://ezweb.easycard.com.tw/search/CardSearch.php")!
        case .ipass: return URL(string: "https://www.i-pass.com.tw/Inquire/Index")!
        case .icash: return URL(string: "https://www.icash.com.tw/cardquery/cardhistory")!
        }
    }

    /// What the site asks for, in the order saved: label and whether it is secret.
    var fields: [(String, Bool)] {
        switch self {
        case .easycard: return [(T("卡片外觀卡號"), false), (T("生日月日 4 碼（記名卡）"), true)]
        case .ipass: return [(T("卡片背面卡號"), false), (T("身分證末 4 碼（記名卡）"), true)]
        case .icash: return [(T("卡片背面卡號 16 碼"), false), (T("身分證字號"), true)]
        }
    }

    /// The site's inputs for `fields`, and its longest ready-made period.
    fileprivate var selectors: [String] {
        switch self {
        case .easycard: return ["#cardIdInput", "#birthdayInput", "#date3m"]
        case .ipass: return ["#CardId", "#IDL4", "#gridRadios3"]
        case .icash: return ["#cardNo", "#twid", "input[name=period][value=\"3\"]"]
        }
    }

    /// The picture code, its field, the query button and the new-picture control. iPASS uses
    /// reCAPTCHA, which is left to the user.
    /// An unregistered card has no birthday or ID digits.
    var optionalFields: Set<Int> { self == .icash ? [] : [1] }

    fileprivate var captcha: [String]? {
        switch self {
        case .easycard: return ["#imgcode", "#checkword", "#btnSearch", "#reloadCaptcha"]
        case .ipass: return nil
        case .icash: return ["#CardHistoryCaptcha_CaptchaImage", "input[name=CaptchaCode]",
                             "input[type=submit][value=\"開始查詢\"]", "#CardHistoryCaptcha_ReloadLink"]
        }
    }

    var accountKey: String { "transit.\(rawValue).account" }
    var topUpKey: String { "transit.\(rawValue).topup" }

    /// What can be booked: a top-up needs the account it came from, and becomes a transfer.
    static func bookable(_ rows: [BankRow], accountId: String, topUpFrom: String) -> [BankRow] {
        rows.compactMap { row in
            guard row.isTopUp else { return row }
            guard !topUpFrom.isEmpty, topUpFrom != accountId else { return nil }
            var row = row
            row.transferFrom = topUpFrom
            return row
        }
    }
}

/// The app's own screen over the card company's query page, which stays underneath. Easycard and
/// icash run by themselves; for iPASS only the site's query button is left for the user to press.
struct TransitCardView: View {
    let card: TransitCard

    @EnvironmentObject private var membership: Membership
    @StateObject private var portal: TransitPortal
    @State private var settingCard = false
    @State private var showPage = false
    @State private var preview: BankPortal.Preview?
    @State private var code = ""
    @State private var signed = Consent.record != nil

    init(card: TransitCard) {
        self.card = card
        _portal = StateObject(wrappedValue: TransitPortal(card: card))
    }

    var body: some View {
        Group {
            if !membership.isMember {
                VStack(spacing: 12) {
                    Text(T("電子票證同步僅限會員使用"))
                    NavigationLink(T("會員權益")) { MembershipView() }
                }
            } else if !signed {
                ConsentView { signed = true }
            } else {
                VStack(spacing: 0) {
                    if portal.waitingTap && !showPage {
                        Text(T("請按下方的查詢")).font(.headline).padding(12)
                    }
                    ZStack {
                        // Kept on screen underneath so that its scripts keep running.
                        TransitWebView(portal: portal).accessibilityHidden(covered)
                        if covered { cover }
                    }
                    if !covered, let note = portal.note { Text(note).font(.footnote).themeColor(\.muted).padding(8) }
                    if showPage || !covered && !login { Button(T("擷取本頁明細")) { portal.scrapeByHand() }.padding(12) }
                }
            }
        }
        .navigationTitle(card.name)
        .navigationBarTitleDisplayMode(.inline)
        .logged(card.rawValue)
        .toolbar {
            Menu {
                Button(T("卡片資料設定")) { settingCard = true }
                Button(T("重新查詢")) { portal.reload() }
                Button(showPage ? T("隱藏網頁") : T("顯示網頁（疑難排解）")) { showPage.toggle() }
            } label: { Image(systemName: "ellipsis.circle") }
        }
        .sheet(isPresented: $settingCard, onDismiss: { portal.reload() }) {
            SourceSettingsSheet(site: .card(card))
        }
        .sheet(item: $preview) { BankImportForm(preview: $0) }
        .themedPage()
        .onAppear { BackgroundSync.shared.hold("card") }
        .onDisappear { BackgroundSync.shared.release("card") }
        // A new picture makes what was typed useless.
        .onChange(of: portal.picture?.pngData()) { _ in code = "" }
        .task {
            while !Task.isCancelled {
                if membership.isMember && signed {
                    await portal.tick()
                    // "No records" is an answer too: an earlier failure is over.
                    if portal.empty { AutoSync.succeeded(.card(portal.card)) }
                }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }

    private var covered: Bool { !showPage && !portal.waitingTap && (login || portal.answered || !portal.rows.isEmpty) }

    /// Off: the website is used by hand until it shows a result.
    private var login: Bool { Automation.login(card.rawValue) }

    @ViewBuilder
    private var cover: some View {
        if login && !LoginVault.has(card.rawValue) {
            VStack(spacing: 16) {
                Text(T("先儲存卡片資料，之後自動查詢。")).multilineTextAlignment(.center)
                Button(T("卡片資料設定")) { settingCard = true }.buttonStyle(PrimaryButtonStyle())
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .themedPage()
        } else {
            ThemedList {
                if let picture = portal.picture {
                    Section(T("請輸入驗證碼")) {
                        Image(uiImage: picture).resizable().scaledToFit().frame(height: 60)
                        TextField(T("驗證碼"), text: $code)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                        Button(T("查詢")) { portal.submit(code); code = "" }.disabled(code.isEmpty)
                    }
                }
                if let note = portal.note { Text(note).themeColor(\.muted) }
                if portal.rows.isEmpty {
                    if portal.answered {
                        Text(T("沒有查到可匯入的紀錄"))
                    } else if portal.picture == nil {
                        HStack { ProgressView(); Text(T("查詢中…")) }
                    }
                } else {
                    Section {
                        Button(T("匯入查到的紀錄（\(portal.rows.count)）")) {
                            preview = BankPortal.Preview(
                                rows: portal.rows, bankAccount: nil,
                                accountId: UserDefaults.standard.string(forKey: card.accountKey) ?? "", card: card)
                        }
                    }
                    Section {
                        ForEach(portal.rows) { row in
                            EntryRow(title: row.summary, detail: row.dayKey,
                                     amount: MoneyFormat.text(row.amountMinor, signed: true),
                                     tone: row.amountMinor < 0 ? \.danger : \.ok)
                        }
                    }
                }
                Text(T("官網約三天前的交易才查得到。")).font(.footnote).themeColor(\.muted)
            }
        }
    }
}

@MainActor
final class TransitPortal: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let card: TransitCard
    /// Everything found so far, so that turning the result's pages adds up.
    @Published private(set) var rows: [BankRow] = []
    @Published private(set) var note: String?
    private var logged = false
    /// A few tries per visit; after that the code is the user's to type.
    private var tries = 0
    /// Grows on every reload, so that what an earlier page still answers is dropped.
    private var visit = 0
    private var asked = false
    private var missing = 0
    /// The site itself says there is nothing to show.
    private(set) var empty = false

    /// A "next page" control that can be pressed. Easycard keeps all its pages in one document.
    func hasMorePages() async -> Bool {
        guard card != .easycard else { return false }
        return await run("""
        Array.from(document.querySelectorAll('a,button,input[type=button]')).some(function(e){
          return /^(下一頁|下頁|Next|›|»)$/.test((e.innerText || e.value || '').trim()) && e.offsetParent
            && !e.disabled && !/disabled/.test(e.className + (e.parentElement ? e.parentElement.className : '')); })
        """) as? Bool == true
    }
    private var tried = ""
    @Published private(set) var answered = false
    /// The picture code, when reading it did not work and the user has to type it.
    @Published private(set) var picture: UIImage?
    /// iPASS: the site's query button is showing and waits for the user's finger.
    @Published private(set) var waitingTap = false

    init(card: TransitCard) { self.card = card }

    lazy var view: WKWebView = {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.load(URLRequest(url: card.queryURL))
        return view
    }()

    func reload() {
        visit += 1
        (asked, missing, empty) = (false, 0, false)
        (note, tries, tried, answered) = (nil, 0, "", false)
        (picture, waitingTap, rows) = (nil, false, [])
        view.load(URLRequest(url: card.queryURL))
    }

    private var onSite: Bool {
        view.url?.scheme == "https" && view.url?.host == card.queryURL.host
    }

    /// Fills what is saved into empty fields, then reads whatever result is showing.
    func tick() async {
        guard onSite, !view.isLoading else { return }
        // Off: the card is typed and asked for on the page by hand.
        let login = Automation.login(card.rawValue)
        if login, let saved = LoginVault.load(card.rawValue), saved.count == 2 {
            _ = await run(Self.fillScript + "(" + jsLiteral(card.selectors) + "," + jsLiteral(saved) + ")")
        }
        let current = visit
        let tables = await tables()
        guard current == visit else { return }
        add(card.rows(tables: tables))
        // A result table, readable or not, ends the automatic asking.
        if tables.contains(where: { table in table.count > 1 && table.contains { $0.joined().contains("金額") } }) {
            answered = true
        }
        if asked, await run("/查無資料|查無交易|查無紀錄|查無相關|沒有交易/.test(document.body.innerText.replace(/[ 　]/g, ''))") as? Bool == true {
            (answered, empty) = (true, true)
        }
        if !answered && !asked && rows.isEmpty {
            let present = await run("!!document.querySelector(" + jsLiteral(card.selectors[0]) + ")") as? Bool ?? false
            missing = present ? 0 : missing + 1
            if missing == 10 {
                note = T("官網可能已改版，請在右上角顯示網頁自行查詢。")
                AppLog.shared.write("\(card.rawValue) 找不到卡號欄位")
            }
        }
        if answered || !rows.isEmpty {
            (picture, waitingTap) = (nil, false)
        } else if !login {
            (picture, waitingTap) = (nil, false)
        } else if card.captcha != nil {
            await solve()
        } else if LoginVault.has(card.rawValue) {
            waitingTap = await run(Self.buttonOnly) as? String == "ready"
        }
        // A result that cannot be read is logged once, contents blanked.
        if rows.isEmpty, !logged, tables.contains(where: { table in table.count > 1
            && table.contains { $0.joined().contains("金額") } }) {
            logged = true
            AppLog.shared.write("\(card.rawValue) 讀不到明細，表格結構：\(BankRow.layout(tables: tables))")
        }
    }

    /// Reads the picture code on the phone and asks; after a few failures it is shown to the user.
    private func solve() async {
        guard let q = card.captcha, LoginVault.load(card.rawValue)?.count == 2,
              let source = await run("(function(){ var i = document.querySelector(" + jsLiteral(q[0])
                  + "); return i && i.complete && i.naturalWidth ? i.src : ''; })();") as? String,
              !source.isEmpty, source != tried,
              let image = await view.captchaImage(q[0]) else { return }
        tried = source
        guard tries < 3 else {
            picture = image
            return
        }
        tries += 1
        let code = await image.readCode()
        guard (4...8).contains(code.count) else {
            _ = await run("var r = document.querySelector(" + jsLiteral(q[3]) + "); if (r) r.click();")
            return
        }
        AppLog.shared.write("\(card.rawValue) 自動輸入驗證碼（第 \(tries) 次）")
        submit(code)
    }

    /// The card is written again: a site may have left its encrypted form in the fields.
    func submit(_ code: String) {
        guard onSite, let q = card.captcha, let saved = LoginVault.load(card.rawValue), saved.count == 2 else { return }
        (picture, note) = (nil, nil)
        asked = true
        view.evaluateJavaScript(Self.askScript + "(" + jsLiteral(card.selectors) + "," + jsLiteral(saved) + ","
            + jsLiteral(q) + "," + jsLiteral(code) + ")", completionHandler: nil)
    }

    /// Leaves only the site's query button (and any check it opens) on screen. Not applied to a page
    /// with results: hidden text cannot be read.
    private static let buttonOnly = """
    (function(){
      var b = document.querySelector('.g-recaptcha');
      var result = Array.from(document.querySelectorAll('table')).some(function(t){ return /金額/.test(t.textContent); });
      if (!b || result) return '';
      if (!document.getElementById('smb-only')) {
        var style = document.createElement('style');
        style.id = 'smb-only';
        style.textContent = 'html,body{overflow:hidden!important;background:#fff!important}body *{visibility:hidden!important}'
          + 'iframe[src*="recaptcha"],iframe[title*="recaptcha"],.g-recaptcha{visibility:visible!important}'
          + '.g-recaptcha{position:fixed!important;left:16px!important;top:16px!important;width:calc(100% - 32px)!important;'
          + 'height:52px!important;z-index:1000!important}';
        document.head.appendChild(style);
        window.scrollTo(0, 0);
      }
      return 'ready';
    })();
    """

    private static let askScript = """
    (function(q, v, c, code){
      function set(s, value) { var el = document.querySelector(s); if (!el || !value) return;
        el.value = value; el.dispatchEvent(new Event('input', {bubbles: true})); el.dispatchEvent(new Event('change', {bubbles: true})); }
      set(q[0], v[0]); set(q[1], v[1]); set(c[1], code);
      var b = document.querySelector(c[2]); if (b) b.click();
    })
    """

    func scrapeByHand() {
        Task { @MainActor in
            guard onSite else { return }
            let tables = await tables()
            add(card.rows(tables: tables))
            if rows.isEmpty {
                AppLog.shared.write("\(card.rawValue) 讀不到明細，表格結構：\(BankRow.layout(tables: tables))")
                note = T("找不到明細。已記錄頁面結構，請到 設定 → 執行紀錄 分享給開發者。")
            }
        }
    }

    private func add(_ found: [BankRow]) {
        let merged = BankRow.merge(rows, found)
        if merged.count != rows.count { rows = merged.sorted { ($0.dayKey, $0.time ?? "") > ($1.dayKey, $1.time ?? "") } }
    }

    private func tables() async -> [[[String]]] {
        let script = "(function(){" + DirectRequest.grid
            + "\nreturn Array.from(document.querySelectorAll('table')).map(smbGrid); })();"
        return await run(script) as? [[[String]]] ?? []
    }

    private func run(_ script: String) async -> Any? {
        await withCheckedContinuation { done in
            view.evaluateJavaScript(script) { result, _ in done.resume(returning: result) }
        }
    }

    /// Once per page; an entry the user has cleared or the site has rewritten is left alone.
    private static let fillScript = """
    (function(q, v){
      if (window.__smbFilled) return;
      var fields = [document.querySelector(q[0]), document.querySelector(q[1])];
      if (!fields[0]) return;
      window.__smbFilled = true;
      fields.forEach(function(el, i){ if (!el || el.value || !v[i]) return;
        el.value = v[i]; el.dispatchEvent(new Event('input', {bubbles: true})); el.dispatchEvent(new Event('change', {bubbles: true})); });
      var period = document.querySelector(q[2]); if (period) period.click();
      fields[0].scrollIntoView({block: 'start'});
    })
    """

    /// The page itself stays on the card company's site; the verification widgets are frames.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard action.targetFrame?.isMainFrame != false, let url = action.request.url, url.scheme != "about" else {
            return decisionHandler(.allow)
        }
        decisionHandler(url.scheme == "https" && url.host == card.queryURL.host ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        note = T("無法連線：\(error.localizedDescription)")
        AppLog.shared.write("\(card.rawValue) 連線失敗：\(error.localizedDescription)")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { reload() }

    /// The sites report a wrong code with an alert.
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        note = message
        completionHandler()
    }
}

private struct TransitWebView: UIViewRepresentable {
    let portal: TransitPortal
    func makeUIView(context: Context) -> WKWebView { portal.view }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
