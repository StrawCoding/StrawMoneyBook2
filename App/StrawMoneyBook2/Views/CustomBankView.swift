import SwiftUI
import WebKit
import StrawCore

/// The banks the user added, kept on this phone.
final class CustomBanks: ObservableObject {
    static let shared = CustomBanks()
    private static let key = "bank.custom"

    @Published private(set) var all: [CustomBank]

    private init() {
        all = UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([CustomBank].self, from: $0) } ?? []
    }

    func save(_ bank: CustomBank) {
        if let index = all.firstIndex(where: { $0.id == bank.id }) { all[index] = bank } else { all.append(bank) }
        store()
    }

    func remove(_ bank: CustomBank) {
        all.removeAll { $0.id == bank.id }
        LoginVault.delete("bank-" + bank.id)
        store()
    }

    func reset() { all = [] }

    private func store() {
        UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: Self.key)
    }
}

/// The bank section of the sync screen: the added banks and the way to add one.
struct CustomBankRows: View {
    @ObservedObject private var banks = CustomBanks.shared
    @State private var adding = false
    @State private var name = ""
    @State private var url = "https://"

    var body: some View {
        ForEach(banks.all) { bank in
            NavigationLink { CustomBankView(bank: bank) } label: { FALabel(bank.name, "fa-building-columns") }
                .swipeActions { Button(T("刪除"), role: .destructive) { banks.remove(bank) } }
        }
        Button(T("新增銀行")) { (name, url, adding) = ("", "https://", true) }
            .sheet(isPresented: $adding) {
                NavigationView {
                    SheetForm(title: T("新增銀行"), save: {
                        let bank = CustomBank(name: name.trimmingCharacters(in: .whitespaces),
                                              url: url.trimmingCharacters(in: .whitespaces))
                        guard !bank.name.isEmpty else { return T("請輸入銀行名稱") }
                        guard bank.domain != nil else { return T("請輸入以 https:// 開頭的網路銀行網址") }
                        banks.save(bank)
                        return nil
                    }) {
                        TextField(T("銀行名稱"), text: $name)
                        TextField(T("網路銀行登入網址"), text: $url)
                            .keyboardType(.URL).textInputAutocapitalization(.never).disableAutocorrection(true)
                        Text(T("請確認是銀行的官方網址。帳密只會填入這個網域的頁面。")).font(.footnote).themeColor(\.muted)
                    }
                }
                .navigationViewStyle(.stack)
            }
    }
}

private struct CustomBankView: View {
    let bank: CustomBank

    @EnvironmentObject private var membership: Membership
    @StateObject private var portal: CustomPortal
    @State private var signed = Consent.record != nil
    @State private var settingLogin = false
    @State private var preview: BankPortal.Preview?
    @State private var report: Report?

    private struct Report: Identifiable {
        let id = UUID()
        let text: String
    }

    init(bank: CustomBank) {
        self.bank = bank
        _portal = StateObject(wrappedValue: CustomPortal(bank: bank))
    }

    var body: some View {
        Group {
            if !membership.isMember {
                VStack(spacing: 12) {
                    Text(T("銀行明細僅限會員使用"))
                    NavigationLink(T("會員權益")) { MembershipView() }
                }
            } else if !signed {
                ConsentView { signed = true }
            } else {
                VStack(spacing: 0) {
                    Text(portal.status).font(.footnote).themeColor(\.muted).padding(8)
                    CustomWebView(portal: portal)
                    HStack {
                        Button(T("回報給開發者")) { Task { report = Report(text: await portal.report()) } }
                        Spacer()
                        Button(T("匯入查到的紀錄（\(portal.rows.count)）")) {
                            preview = BankPortal.Preview(
                                rows: portal.rows, bankAccount: nil,
                                accountId: UserDefaults.standard.string(forKey: "bank.custom.\(bank.id)") ?? "",
                                remember: "bank.custom.\(bank.id)")
                        }
                        .disabled(portal.rows.isEmpty)
                    }
                    .padding(12)
                }
                .task {
                    while !Task.isCancelled {
                        await portal.tick()
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                    }
                }
            }
        }
        .navigationTitle(bank.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Button(T("自動登入設定")) { settingLogin = true }
                Button(T("忘記查詢步驟")) { portal.forgetSteps() }
                Button(T("重新連線")) { portal.reload() }
            } label: { Image(systemName: "ellipsis.circle") }
        }
        .sheet(isPresented: $settingLogin, onDismiss: { portal.reload() }) {
            LoginForm(site: "bank-" + bank.id,
                      fields: [(T("身分證字號"), true), (T("使用者代號"), false), (T("網路密碼"), true)])
        }
        .sheet(item: $preview) { BankImportForm(preview: $0) }
        .sheet(item: $report) { item in
            NavigationView {
                ScrollView { Text(item.text).font(.caption.monospaced()).padding().frame(maxWidth: .infinity, alignment: .leading) }
                    .navigationTitle(T("回報內容"))
                    .toolbar { Button(T("分享")) { portal.share = ShareText.file(item.text) } }
                    .sheet(item: $portal.share) { ShareSheet(url: $0.url) }
            }
            .navigationViewStyle(.stack)
        }
        .themedPage()
        .logged("自訂銀行")
        .onAppear { BackgroundSync.shared.hold("custom") }
        .onDisappear { BackgroundSync.shared.release("custom") }
    }
}

struct ShareText: Identifiable {
    let url: URL
    var id: String { url.path }

    static func file(_ text: String) -> ShareText? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("StrawMB-bank-report.txt")
        guard (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil else { return nil }
        return ShareText(url: url)
    }
}

/// Fills the login, remembers which look-up links the user presses, presses them again next time,
/// and reads any statement that shows. Signing in stays with the user.
@MainActor
private final class CustomPortal: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    private var bank: CustomBank
    @Published private(set) var rows: [BankRow] = []
    @Published var status = T("請登入。走到交易明細頁一次，下次就會自動前往。")
    @Published var share: ShareText?
    private var next = 0
    private var idle = 0
    private var filled = false

    init(bank: CustomBank) {
        self.bank = CustomBanks.shared.all.first { $0.id == bank.id } ?? bank
    }

    lazy var view: WKWebView = {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.watch, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        configuration.userContentController.add(Weak(self), name: "step")
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self
        view.uiDelegate = self
        load(view)
        return view
    }()

    private func load(_ view: WKWebView) {
        if let url = URL(string: bank.url) { view.load(URLRequest(url: url)) }
    }

    func reload() {
        (next, idle, filled, rows) = (0, 0, false, [])
        load(view)
    }

    func forgetSteps() {
        bank.steps = []
        CustomBanks.shared.save(bank)
        reload()
    }

    private var onSite: Bool { view.url?.scheme == "https" && bank.owns(host: view.url?.host ?? "") }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard bank.owns(host: message.frameInfo.securityOrigin.host), let label = message.body as? String,
              CustomBank.isSafeStep(label), rows.isEmpty, bank.steps.count < 8, bank.steps.last != label else { return }
        // A press by hand while replaying starts the path again from where it differs.
        bank.steps = Array(bank.steps.prefix(next)) + [label]
        next = bank.steps.count
        CustomBanks.shared.save(bank)
    }

    func tick() async {
        guard onSite, !view.isLoading else { return }
        let found = bank.rows(tables: await tables())
        // Only the page on screen: two accounts looked at in turn are never mixed.
        rows = found
        if !found.isEmpty {
            status = T("找到明細，可以匯入。")
            return
        }
        if await run("!!(" + Self.password + ")") as? Bool == true {
            next = 0
            if !filled, let saved = LoginVault.load("bank-" + bank.id), saved.count == 3 {
                filled = true
                _ = await run(Self.fill + "(" + jsLiteral(saved) + ")")
                status = T("帳密已填好，請檢查後完成驗證並登入。")
            }
            return
        }
        guard next < bank.steps.count else { return }
        idle += 1
        if await run(Self.press + "(" + jsLiteral(bank.steps[next]) + ")") as? Bool == true {
            (next, idle) = (next + 1, 0)
            status = T("自動前往明細頁…")
        } else if idle > 10 {
            status = T("找不到上次的按鈕，請手動前往明細頁。")
        }
    }

    /// Names and shapes only: no values, amounts or account numbers.
    func report() async -> String {
        let fields = await run("(function(){" + Self.docs
            + "return docs.map(function(d){ return d.location.pathname + ' [' + Array.from(d.querySelectorAll('input:not([type=hidden]),select'))"
            + ".slice(0,30).map(function(e){ return (e.name || e.id) + ':' + e.type; }).join(',') + ']'; }).join('\\n'); })()") as? String ?? ""
        let tables = await tables()
        let masked = fields.replacingOccurrences(of: "[0-9]{4,}", with: "9999", options: .regularExpression)
        let text = """
        StrawMB \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
        銀行：\(bank.name)
        網域：\(bank.domain ?? "")
        查詢步驟：\(bank.steps.joined(separator: " → "))
        讀到明細：\(rows.count) 筆
        頁面與欄位：
        \(masked)
        \(BankRow.layout(tables: tables))
        """
        return text.replacingOccurrences(of: "[0-9]{6,}", with: "999999", options: .regularExpression)
    }

    private func tables() async -> [[[String]]] {
        await run("(function(){" + DirectRequest.grid + Self.docs
            + "var out=[]; docs.forEach(function(d){ d.querySelectorAll('table').forEach(function(t){ out.push(smbGrid(t)); }); }); return out; })()")
            as? [[[String]]] ?? []
    }

    private func run(_ script: String) async -> Any? {
        await withCheckedContinuation { done in
            view.evaluateJavaScript(script) { result, _ in done.resume(returning: result) }
        }
    }

    private static let docs = """
    var docs = []; (function visit(w) { try { docs.push(w.document); for (var i = 0; i < w.frames.length; i++) visit(w.frames[i]); } catch (e) {} })(window);
    """

    private static let password = "(function(){" + docs
        + "return docs.some(function(d){ return d.querySelector('input[type=password]'); }); })()"

    /// The boxes before the password, nearest last, take the ID and user code.
    private static let fill = "(function(v){" + docs + """
    for (var i = 0; i < docs.length; i++) {
      var all = Array.from(docs[i].querySelectorAll('input')).filter(function(e){
        return e.offsetParent && /^(text|tel|password|)$/.test(e.getAttribute('type') || ''); });
      var p = all.findIndex(function(e){ return e.type === 'password'; });
      if (p < 0) continue;
      var boxes = all.slice(Math.max(0, p - 2), p + 1), values = v.slice(3 - boxes.length);
      boxes.forEach(function(e, k){ e.value = values[k];
        e.dispatchEvent(new Event('input', {bubbles: true})); e.dispatchEvent(new Event('change', {bubbles: true})); });
      return true;
    }
    return false; })
    """

    private static let press = "(function(label){" + docs + """
    for (var i = 0; i < docs.length; i++) {
      var found = Array.from(docs[i].querySelectorAll('a,button,input[type=button]')).find(function(e){
        return (e.innerText || e.value || '').replace(/\\s/g, '') === label && e.offsetParent; });
      if (found) { found.click(); return true; }
    }
    return false; })
    """

    /// Reports the label of a link the user's own finger pressed.
    private static let watch = """
    document.addEventListener('click', function(event) {
      if (!event.isTrusted) return;
      var e = event.target.closest && event.target.closest('a,button,input[type=button]');
      if (e) try { window.webkit.messageHandlers.step.postMessage((e.innerText || e.value || '').replace(/\\s/g, '')); } catch (x) {}
    }, true);
    """

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let scheme = action.request.url?.scheme
        decisionHandler(scheme == "https" || scheme == "about" ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        // A link that wants a new window opens here.
        if action.request.url?.scheme == "https" { webView.load(action.request) }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        status = message
        completionHandler()
    }

    private final class Weak: NSObject, WKScriptMessageHandler {
        weak var target: CustomPortal?
        init(_ target: CustomPortal) { self.target = target }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            target?.userContentController(controller, didReceive: message)
        }
    }
}

private struct CustomWebView: UIViewRepresentable {
    let portal: CustomPortal
    func makeUIView(context: Context) -> WKWebView { portal.view }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
