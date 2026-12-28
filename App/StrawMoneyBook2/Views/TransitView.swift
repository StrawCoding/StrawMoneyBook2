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

    var accountKey: String { "transit.\(rawValue).account" }
    var topUpKey: String { "transit.\(rawValue).topup" }
}

/// The card company's own query page. The app fills in the card; the user types the code and asks.
struct TransitCardView: View {
    let card: TransitCard

    @EnvironmentObject private var membership: Membership
    @StateObject private var portal: TransitPortal
    @State private var settingCard = false
    @State private var preview: BankPortal.Preview?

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
            } else {
                VStack(spacing: 0) {
                    Text(T("在下方網頁輸入驗證碼並按查詢，查到的紀錄可匯入。官網約三天前的交易才查得到。"))
                        .font(.footnote).themeColor(\.muted).padding(8)
                    TransitWebView(portal: portal)
                    HStack {
                        Button(T("擷取本頁明細")) { portal.scrapeByHand() }
                        Spacer()
                        Button(T("匯入查到的紀錄（\(portal.rows.count)）")) {
                            preview = BankPortal.Preview(rows: portal.rows, bankAccount: nil,
                                                         accountId: UserDefaults.standard.string(forKey: card.accountKey) ?? "",
                                                         card: card)
                        }
                        .disabled(portal.rows.isEmpty)
                    }
                    .padding(12)
                    if let note = portal.note { Text(note).font(.footnote).themeColor(\.muted).padding(.bottom, 8) }
                }
            }
        }
        .navigationTitle(card.name)
        .navigationBarTitleDisplayMode(.inline)
        .logged(card.rawValue)
        .toolbar {
            Menu {
                Button(T("卡片資料設定")) { settingCard = true }
                Button(T("重新連線")) { portal.reload() }
            } label: { Image(systemName: "ellipsis.circle") }
        }
        .sheet(isPresented: $settingCard, onDismiss: { portal.reload() }) {
            LoginForm(site: card.rawValue, fields: card.fields)
        }
        .sheet(item: $preview) { BankImportForm(preview: $0) }
        .themedPage()
        .task {
            while !Task.isCancelled {
                if membership.isMember { await portal.tick() }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }
}

@MainActor
private final class TransitPortal: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let card: TransitCard
    /// Everything found so far, so that turning the result's pages adds up.
    @Published private(set) var rows: [BankRow] = []
    @Published private(set) var note: String?
    private var logged = false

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
        note = nil
        view.load(URLRequest(url: card.queryURL))
    }

    private var onSite: Bool {
        view.url?.scheme == "https" && view.url?.host == card.queryURL.host
    }

    /// Fills what is saved into empty fields, then reads whatever result is showing.
    func tick() async {
        guard onSite, !view.isLoading else { return }
        if let saved = LoginVault.load(card.rawValue), saved.count == 2 {
            _ = await run(Self.fillScript + "(" + jsLiteral(card.selectors) + "," + jsLiteral(saved) + ")")
        }
        let tables = await tables()
        add(card.rows(tables: tables))
        // A result that cannot be read is logged once, contents blanked.
        if rows.isEmpty, !logged, tables.contains(where: { table in table.count > 1
            && table.contains { $0.joined().contains("金額") } }) {
            logged = true
            AppLog.shared.write("\(card.rawValue) 讀不到明細，表格結構：\(BankRow.layout(tables: tables))")
        }
    }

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
        let known = Set(rows.map(\.id))
        let new = found.filter { !known.contains($0.id) }
        if !new.isEmpty { rows = (rows + new).sorted { ($0.dayKey, $0.time ?? "") > ($1.dayKey, $1.time ?? "") } }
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
