import SwiftUI
import WebKit
import StrawCore

/// 華南銀行明細：使用者在網頁上自己登入並查詢，按「擷取」才讀目前頁面的明細表格。
/// The app never fills in or reads the login form, and keeps no cookies afterwards.
struct BankView: View {
    @EnvironmentObject private var membership: Membership

    @State private var signed = Consent.record != nil

    var body: some View {
        Group {
            if !membership.isMember {
                VStack(spacing: 12) {
                    Text(T("銀行明細僅限會員使用"))
                    NavigationLink(T("會員權益")) { MembershipView() }
                }
            } else if signed {
                BankPortalView(revoke: { Consent.revoke(); signed = false })
            } else {
                ConsentView { signed = true }
            }
        }
        .navigationTitle(T("華南銀行明細"))
        .navigationBarTitleDisplayMode(.inline)
        .logged("華南銀行")
        .task { await Consent.upload() }
    }
}

private struct ConsentView: View {
    let done: () -> Void

    @State private var adult = false
    @State private var agreed = false
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        Form {
            Section(T("使用前請閱讀")) { Text(Consent.terms).font(.footnote) }
            Section {
                Toggle(T("我已滿 18 歲，或已取得法定代理人同意"), isOn: $adult)
                Toggle(T("我已閱讀並同意上述條款"), isOn: $agreed)
            }
            Section {
                Button(T("以 Face ID／密碼簽署")) {
                    busy = true
                    message = nil
                    Task { @MainActor in
                        do {
                            try await Consent.sign()
                            done()
                        } catch {
                            message = L(error.localizedDescription)
                        }
                        busy = false
                    }
                }
                .disabled(!adult || !agreed || busy)
                if let message { Text(message).foregroundColor(.red) }
            }
        }
    }
}

private struct BankPortalView: View {
    let revoke: () -> Void

    @StateObject private var portal = BankPortal()
    @State private var found: [BankRow] = []
    @State private var choosing = false
    @State private var message: String?
    @State private var shared: SharedFile?

    private struct SharedFile: Identifiable {
        let url: URL
        var id: String { url.path }
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(T("請在下方登入華南網路銀行，進入帳務查詢的「明細」並查詢一個帳戶，看到結果後按「擷取」。"))
                .font(.footnote).foregroundColor(.secondary).padding(8)
            BankWebView(portal: portal)
            Button(T("擷取本頁明細")) {
                message = nil
                portal.scrape { rows in
                    if rows.isEmpty { message = T("這一頁沒有找到交易明細") } else { found = rows; choosing = true }
                }
            }
            .padding(12)
            if let message { Text(message).font(.footnote).foregroundColor(.red).padding(.bottom, 8) }
        }
        .toolbar {
            Menu {
                Button(T("匯出簽署紀錄")) { shared = Consent.export().map(SharedFile.init) }
                Button(T("撤回同意"), role: .destructive, action: revoke)
            } label: { Image(systemName: "ellipsis.circle") }
        }
        .sheet(isPresented: $choosing) { BankImportForm(rows: found) }
        .sheet(item: $shared) { ShareSheet(url: $0.url) }
    }
}

private struct BankImportForm: View {
    let rows: [BankRow]

    @EnvironmentObject private var store: BookStore
    @State private var accountId = ""

    var body: some View {
        SheetForm(title: T("匯入明細"), save: {
            guard !accountId.isEmpty else { return T("請選擇帳戶") }
            let ledgerId = store.activeLedgerId
            return store.formResult(store.run {
                _ = try $0.importBankRows(rows, ledgerId: ledgerId, accountId: accountId)
            })
        }) {
            AccountPicker(title: T("帳戶"), selection: $accountId)
            let fresh = Set(store.book.newBankRows(rows, accountId: accountId).map(\.id))
            Section {
                ForEach(rows) { row in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(row.summary)
                            Text(fresh.contains(row.id) ? row.dayKey : T("\(row.dayKey) · 已有紀錄"))
                                .font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Text(MoneyFormat.text(row.amountMinor, signed: true)).monospacedDigit()
                    }
                    .opacity(fresh.contains(row.id) ? 1 : 0.4)
                }
            } header: {
                Text(T("將新增 \(fresh.count) 筆"))
            }
        }
    }
}

/// The bank's website, kept to the bank's own hosts.
final class BankPortal: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    private static let login = URL(string: "https://netbank.hncb.com.tw/netbank/servlet/TrxDispatcher"
        + "?Recognition=private&state=prompt&target=InsAnTr&trx=com.lb.wibc.trx.Login")!

    /// Cell texts of every table in this page and its same-site frames. Form fields are not read.
    private static let tables = """
    (function(){
      var out = [];
      function visit(win) {
        try {
          win.document.querySelectorAll('table').forEach(function(table) {
            if (table.querySelector('table, input[type=password], select')) return;
            out.push(Array.from(table.rows).map(function(row) {
              return Array.from(row.cells).map(function(cell) { return (cell.innerText || '').trim(); });
            }));
          });
          for (var i = 0; i < win.frames.length; i++) visit(win.frames[i]);
        } catch (e) {}
      }
      visit(window);
      return out;
    })();
    """

    private lazy var view: WKWebView = {
        let configuration = WKWebViewConfiguration()
        // Nothing of the banking session stays on the phone.
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.load(URLRequest(url: Self.login))
        return view
    }()

    func webView() -> WKWebView { view }

    private static func isBank(_ host: String) -> Bool { host == "hncb.com.tw" || host.hasSuffix(".hncb.com.tw") }

    func scrape(_ done: @escaping ([BankRow]) -> Void) {
        guard let host = view.url?.host, Self.isBank(host) else { return done([]) }
        view.evaluateJavaScript(Self.tables) { result, _ in
            done(BankRow.huaNan(tables: result as? [[[String]]] ?? []))
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard action.targetFrame?.isMainFrame != false, let url = action.request.url, url.scheme != "about" else {
            return decisionHandler(.allow)
        }
        decisionHandler(url.scheme == "https" && Self.isBank(url.host ?? "") ? .allow : .cancel)
    }

    /// Links that open a new window stay in this one.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil { webView.load(action.request) }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        present(message, on: webView, actions: [(T("好"), completionHandler)], fallback: completionHandler)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        present(message, on: webView,
                actions: [(T("取消"), { completionHandler(false) }), (T("好"), { completionHandler(true) })],
                fallback: { completionHandler(false) })
    }

    private func present(_ message: String, on webView: WKWebView, actions: [(String, () -> Void)],
                         fallback: () -> Void) {
        var top = webView.window?.rootViewController
        while let next = top?.presentedViewController { top = next }
        guard let top else { return fallback() }
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        for (title, run) in actions { alert.addAction(UIAlertAction(title: title, style: .default) { _ in run() }) }
        top.present(alert, animated: true)
    }
}

private struct BankWebView: UIViewRepresentable {
    let portal: BankPortal
    func makeUIView(context: Context) -> WKWebView { portal.webView() }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
