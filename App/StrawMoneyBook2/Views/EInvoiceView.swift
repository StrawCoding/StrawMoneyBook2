import SwiftUI
import WebKit
import StrawCore

/// 電子發票：在 App 內登入財政部平台查詢載具發票，勾選後記成支出。
/// Everything happens in Apple's WebKit on this device; StrawMB never sees or stores the password.
struct EInvoiceView: View {
    @EnvironmentObject private var store: BookStore
    @EnvironmentObject private var membership: Membership
    @StateObject private var portal = InvoicePortal()
    @State private var choosing = false

    var body: some View {
        Group {
            if membership.isMember {
                VStack(spacing: 0) {
                    Text(T("請在下方登入財政部電子發票平台，查詢「手機條碼發票」，查到的發票會列在按鈕上。"))
                        .font(.footnote).foregroundColor(.secondary).padding(8)
                    PortalWebView(portal: portal)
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
        .sheet(isPresented: $choosing) { InvoiceImportForm(invoices: portal.invoices) }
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

    func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.hook, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        configuration.userContentController.add(WeakHandler(self), name: "invoices")
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.load(URLRequest(url: Self.login))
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
            return store.formResult(store.run {
                _ = try $0.importInvoices(chosen, ledgerId: ledgerId, accountId: accountId, categoryId: categoryId)
            })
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
