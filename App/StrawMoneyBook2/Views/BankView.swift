import SwiftUI
import WebKit
import StrawCore

/// 同步與匯入：待確認的明細、各個來源與設定放在一起。
struct SyncHubView: View {
    @ObservedObject private var inbox = PendingInbox.shared

    var body: some View {
        ThemedList {
            Section {
                NavigationLink { PendingView() } label: {
                    HStack {
                        FALabel(T("待匯入清單"), "fa-receipt")
                        Spacer()
                        Text("\(inbox.items.count)").themeColor(\.muted)
                    }
                }
                NavigationLink { ImportLogView() } label: { FALabel(T("匯入紀錄"), "fa-clock-rotate-left") }
            }
            Section(T("銀行")) {
                NavigationLink { BankView() } label: { FALabel(T("華南銀行"), "fa-building-columns") }
                NavigationLink { CardRangeView() } label: { FALabel(T("刷卡查詢期別"), "fa-credit-card") }
                CustomBankRows()
            }
            Section(T("發票")) {
                NavigationLink { EInvoiceView() } label: { FALabel(T("電子發票"), "fa-receipt") }
            }
            Section(T("電子票證")) {
                ForEach(TransitCard.allCases) { card in
                    NavigationLink { TransitCardView(card: card) } label: { FALabel(card.name, "fa-credit-card") }
                }
            }
            Section {
                NavigationLink { AutomationView() } label: { FALabel(T("自動登入與同步設定"), "fa-gear") }
            }
        }
        .navigationTitle(T("同步與匯入"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Which periods of the debit card statement a sync asks for (the page's 期別 box).
struct CardRangeView: View {
    @State private var picked = BankPortal.cardRanges

    var body: some View {
        ThemedList {
            Section {
                // The values of the page's own options, 0 to 3.
                ForEach(Array([T("未入帳"), T("本期"), T("上一期"), T("前二期")].enumerated()), id: \.offset) { range, name in
                    Button {
                        if !picked.contains(range) { picked.append(range) }
                        else if picked.count > 1 { picked.removeAll { $0 == range } }
                        BankPortal.cardRanges = picked
                    } label: {
                        HStack {
                            SelectMark(on: picked.contains(range))
                            Text(name).themeColor(\.text)
                        }
                    }
                }
            } footer: {
                Text(T("查詢簽帳金融卡帳單，不含信用卡。至少選一個。"))
            }
        }
        .navigationTitle(T("刷卡查詢期別"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 華南銀行：App 填好帳密，使用者輸入驗證碼登入；登入後自動查詢並匯入。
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
        .navigationTitle(T("華南銀行"))
        .navigationBarTitleDisplayMode(.inline)
        .logged("華南銀行")
        .modifier(LearningPrompt())
        .task { await Consent.upload() }
        .onAppear { BackgroundSync.shared.hold("bank") }
        .onDisappear { BackgroundSync.shared.release("bank") }
    }
}

struct ConsentView: View {
    let done: () -> Void

    @State private var adult = false
    @State private var agreed = false
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        ThemedForm {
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
                if let message { Text(message).themeColor(\.danger) }
            }
        }
    }
}

private struct BankPortalView: View {
    let revoke: () -> Void

    @EnvironmentObject private var store: BookStore
    @StateObject private var portal = BankPortal()
    @State private var showPage = false

    /// The website shows only when asked for, or when automatic sync is off and it must be used by hand.
    private var hidden: Bool { Automation.sync && !showPage }
    @State private var settingLogin = false
    @State private var settingRanges = false
    @State private var shared: SharedFile?

    private struct SharedFile: Identifiable {
        let url: URL
        var id: String { url.path }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !hidden { Text(portal.status).font(.footnote).themeColor(\.muted).padding(8) }
            if portal.needsConfirm {
                Text(T("上次登入沒有成功。請確認帳密後再送出。")).font(.footnote).themeColor(\.danger).padding(8)
                Button(T("用已儲存的帳密登入")) { portal.confirmLogin() }.padding(.bottom, 8)
            }
            let checking = hidden && portal.verifying && !portal.needsStart
            if checking {
                Spacer()
                StartDateRow(start: $portal.start, earliest: BankPortal.earliest).padding(.bottom, 12)
                Text(T("請勾選下方的驗證")).font(.headline).padding(.bottom, 8)
            }
            ZStack {
                // Kept on screen underneath so that its scripts keep running.
                BankWebView(portal: portal)
                    .frame(height: checking ? 90 : nil)
                    .accessibilityHidden(hidden && !checking)
                if hidden && !checking {
                    PortalCover(status: portal.status, captcha: nil, finished: portal.finished,
                                hasLogin: Automation.login && LoginVault.has(BankPortal.site),
                                submit: { _ in }, setUpLogin: { settingLogin = true },
                                reload: { portal.reload() }, start: $portal.start, earliest: BankPortal.earliest,
                                needsStart: portal.needsStart, confirmStart: { portal.confirmStart() })
                }
            }
            if checking {
                Button(T("登入並同步")) { portal.submit() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!portal.verified)
                    .padding([.top, .horizontal], 16)
                Button(T("重新連線")) { portal.reload() }.font(.footnote).padding(8)
                Spacer()
                NavigationLink { AutomationView() } label: { FALabel(T("自動登入與同步設定"), "fa-gear") }.padding()
            }
            if !hidden { Button(T("擷取本頁明細")) { portal.scrapeByHand() }.padding(12) }
        }
        .toolbar {
            Menu {
                Button(T("自動登入設定")) { settingLogin = true }
                Button(showPage ? T("隱藏網頁") : T("顯示網頁（疑難排解）")) { showPage.toggle() }
                Button(T("重設帳戶對應")) { portal.resetMapping() }
                Button(T("刷卡查詢期別")) { settingRanges = true }
                Button(T("匯出簽署紀錄")) { shared = Consent.export().map(SharedFile.init) }
                Menu(T("撤回同意")) {
                    Button(T("撤回並刪除已存帳密"), role: .destructive) {
                        LoginVault.deleteAll()
                        revoke()
                    }
                }
            } label: { Image(systemName: "ellipsis.circle") }
        }
        .sheet(isPresented: $settingLogin, onDismiss: { portal.restartIfChanged() }) {
            LoginForm(site: BankPortal.site, fields: [(T("身分證字號"), true), (T("使用者代號"), false), (T("網路密碼"), true)])
        }
        .sheet(isPresented: $settingRanges, onDismiss: { portal.restartIfChanged() }) {
            NavigationView {
                CardRangeView()
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button(T("完成")) { settingRanges = false } } }
            }
            .navigationViewStyle(.stack)
        }
        .themedPage()
        .onAppear { portal.restartIfChanged() }
        .sheet(item: $portal.preview) { BankImportForm(preview: $0) }
        .sheet(isPresented: $portal.needsMapping) { BankMappingForm(portal: portal) }
        .sheet(item: $shared) { ShareSheet(url: $0.url) }
        .task {
            portal.store = store
            while !Task.isCancelled {
                await portal.tick()
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }
}

/// Which book account each bank account goes into.
private struct BankMappingForm: View {
    @ObservedObject var portal: BankPortal

    @State private var picked: [String: String] = [:]

    var body: some View {
        SheetForm(title: T("帳戶對應"), save: {
            portal.map(picked)
            return nil
        }) {
            ForEach(portal.bankAccounts) { account in
                Section(account.name) {
                    AccountPicker(title: T("匯入到"), selection: Binding(
                        get: { picked[account.id] ?? "" }, set: { picked[account.id] = $0 }))
                }
            }
            Text(T("不選擇的帳戶不會同步。"))
        }
        .onAppear { picked = portal.mapping }
    }
}

struct BankImportForm: View {
    let preview: BankPortal.Preview

    @EnvironmentObject private var store: BookStore
    @State private var accountId = ""
    @State private var suggested: [String: ImportChoice] = [:]
    @State private var edited: [String: ImportChoice] = [:]
    @State private var skipped: Set<String> = []
    /// The account a stored-value card's top-ups come from; "" leaves top-ups out.
    @State private var topUpFrom = ""

    private var rows: [BankRow] {
        TransitCard.bookable(preview.rows, accountId: accountId, topUpFrom: topUpFrom)
    }

    var body: some View {
        SheetForm(title: T("確認匯入明細"), save: {
            guard !accountId.isEmpty else { return T("請選擇帳戶") }
            let ledgerId = store.activeLedgerId
            let result = store.formResult(store.run {
                _ = try $0.importBankRows(rows, ledgerId: ledgerId, accountId: accountId, learn: Automation.learn,
                                          choices: suggested.merging(edited) { $1 }, skip: skipped)
            })
            if result == nil, let bank = preview.bankAccount { BankPortal.synced(bank) }
            if result == nil, let key = preview.remember { UserDefaults.standard.set(accountId, forKey: key) }
            if result == nil, let card = preview.card {
                UserDefaults.standard.set(accountId, forKey: card.accountKey)
                UserDefaults.standard.set(topUpFrom, forKey: card.topUpKey)
            }
            return result
        }) {
            AccountPicker(title: T("帳戶"), selection: $accountId)
            if preview.rows.contains(where: \.isTopUp) {
                Section {
                    GroupedPicker(title: T("加值扣款帳戶"), selection: $topUpFrom,
                                  groups: accountGroups(store.activeAccounts), emptyLabel: T("不匯入加值"))
                }
            }
            let fresh = Set(store.book.newBankRows(rows, accountId: accountId).map(\.id))
            Section {
                Text(T("將新增 \(fresh.subtracting(skipped).count) 筆"))
            }
            ForEach(rows) { row in
                let new = fresh.contains(row.id)
                Section {
                    Button {
                        if skipped.contains(row.id) { skipped.remove(row.id) } else { skipped.insert(row.id) }
                    } label: {
                        HStack {
                            SelectMark(on: !skipped.contains(row.id), done: !new)
                            EntryRow(title: row.summary, detail: new ? row.dayKey : T("\(row.dayKey) · 已有紀錄"),
                                     amount: MoneyFormat.text(row.amountMinor, signed: true),
                                     tone: row.amountMinor < 0 ? \.danger : \.ok)
                        }
                    }
                    .disabled(!new)
                    if new && !skipped.contains(row.id) && !row.isTopUp {
                        let income = row.amountMinor >= 0
                        ChoiceRows(categories: store.categories(kind: income ? .income : .expense), income: income,
                                   choice: binding(row.id))
                    }
                }
                .opacity(new ? 1 : 0.4)
            }
        }
        .onAppear {
            if accountId.isEmpty { accountId = preview.accountId }
            if let card = preview.card { topUpFrom = UserDefaults.standard.string(forKey: card.topUpKey) ?? "" }
            suggest()
        }
        .onChange(of: accountId) { _ in suggest() }
    }

    private func suggest() {
        suggested = store.book.bankChoices(preview.rows, ledgerId: store.activeLedgerId, accountId: accountId,
                                           learn: Automation.learn)
    }

    private func binding(_ id: String) -> Binding<ImportChoice> {
        Binding(get: { edited[id] ?? suggested[id] ?? ImportChoice(categoryId: "", reimbursable: false) },
                set: { edited[id] = $0 })
    }
}

/// The bank's website, kept to the bank's own hosts.
@MainActor
final class BankPortal: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    private static let login = URL(string: "https://netbank.hncb.com.tw/netbank/servlet/TrxDispatcher"
        + "?Recognition=private&state=prompt&target=InsAnTr&trx=com.lb.wibc.trx.Login")!

    /// Cell texts of every table in this page and its same-site frames, merged cells repeated so
    /// that columns line up. Form fields are not read.
    private static let tables = """
    (function(){
      \(DirectRequest.grid)
      var out = [];
      function visit(win) {
        try {
          win.document.querySelectorAll('table').forEach(function(table) {
            if (window.__smbFresh && table.hasAttribute('data-smb-old')) return;
            out.push(smbGrid(table));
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

    // MARK: Automatic sync

    static let site = "hncb"
    private static let mapKey = "bank.hncb.map"
    private static let lastKey = "bank.hncb.last"
    private static let runKey = "bank.hncb.lastRun"
    private static let firstKey = "bank.hncb.first"

    /// How far back the date can be set.
    static var earliest: Date { Taipei.calendar.date(byAdding: .year, value: -1, to: Date()) ?? Date() }

    private static func saved(_ key: String) -> Date? {
        let time = UserDefaults.standard.double(forKey: key)
        return time > 0 ? Date(timeIntervalSince1970: time) : nil
    }

    /// The day the user set for this run; accounts otherwise continue from their last sync.
    private var picked: Date?
    /// What the date field shows.
    /// The last sync; before any has finished, the day chosen then.
    @Published var start = BankPortal.saved(BankPortal.runKey) ?? BankPortal.saved(BankPortal.firstKey)
        ?? Taipei.calendar.dateInterval(of: .month, for: Date())?.start ?? Date() {
        didSet {
            picked = start
            // Kept even if this run fails or is closed half way.
            if BankPortal.saved(BankPortal.runKey) == nil {
                UserDefaults.standard.set(start.timeIntervalSince1970, forKey: BankPortal.firstKey)
            }
        }
    }
    @Published private(set) var needsStart = BankPortal.saved(BankPortal.runKey) == nil
        && BankPortal.saved(BankPortal.firstKey) == nil

    func confirmStart() {
        picked = start
        UserDefaults.standard.set(start.timeIntervalSince1970, forKey: Self.firstKey)
        needsStart = false
    }

    /// For now a run reads only the card statement, for the periods the user picked; the account
    /// statements are kept for a later step.
    private static let cardOnly = true

    private var part = 0
    private var collected: [BankRow] = []

    struct BankAccount: Identifiable {
        let id: String
        let name: String
    }

    struct Preview: Identifiable {
        let id = UUID()
        let rows: [BankRow]
        let bankAccount: String?
        let accountId: String
        var card: TransitCard? = nil
        /// Where to keep the account chosen for this source.
        var remember: String? = nil
    }

    weak var store: BookStore?
    /// Running behind the app: the site's messages are answered without being shown.
    var quiet = false
    @Published var status = T("正在連線…")
    @Published var preview: Preview?
    @Published var needsMapping = false
    @Published private(set) var verifying = false
    @Published private(set) var verified = false
    private var idle = 0
    var seen = BankPortal.settings

    static var settings: String { "\(LoginVault.revision)-\(Automation.login)-\(Automation.sync)-\(cardRanges)" }

    private static let rangesKey = "bank.hncb.card.ranges"
    /// Never empty, in the page's order; only the unposted lines until the user picks more.
    static var cardRanges: [Int] {
        get {
            let saved = (UserDefaults.standard.array(forKey: rangesKey) as? [Int] ?? []).filter((0...3).contains).sorted()
            return saved.isEmpty ? [0] : saved
        }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: rangesKey) }
    }

    /// Starts over when the saved login or the switches changed while another screen was up.
    func restartIfChanged() {
        guard seen != Self.settings else { return }
        seen = Self.settings
        reload()
    }
    @Published private(set) var finished = false
    @Published private(set) var bankAccounts: [BankAccount] = []

    private var filled = false
    /// The saved login is in the page's boxes; without it the page is left as it is.
    private var entered = false
    /// Submit once after the user completes Turnstile; the challenge itself stays user-operated.
    private var verificationSubmitted = false
    private var asked = false
    private var queried: String?
    /// Set once a background request has failed; the page is then submitted the ordinary way.
    private var directOff = false
    private var waited = 0
    private var clicks = 0
    private var done: Set<String> = []
    private(set) var added = 0
    /// Why this run did not get everything, for the sync that runs unseen.
    private(set) var problem: String?
    /// The saved login did not get in last time: it is sent again only when the user says so.
    @Published private(set) var needsConfirm = false

    func confirmLogin() {
        LoginGate.clear(Self.site)
        needsConfirm = false
    }

    // The debit card statement page, read after the accounts.
    private var cardRange = BankPortal.cardRanges[0]
    private var cardSubmitted = false
    private var cardTries = 0
    /// When the current try at the card page began; after 30 seconds the page is loaded again, twice at most.
    private var cardStarted: Date?
    private var cardRetries = 0
    private var cardReload = false
    /// The bank said it is busy: nothing is asked until the page is loaded again.
    private var cardBusy = false
    /// The bank refused because the page already shows the period asked for.
    private var cardSame = false
    /// Times the statement page was asked for, for the period being read.
    private var cardOpens = 0
    private var cardRows: [BankRow] = []
    private var cardDone = false
    /// Where the card's purchases go, and the first day wanted.
    private var cardAccount: (bank: String, since: String)?

    var mapping: [String: String] {
        UserDefaults.standard.dictionary(forKey: Self.mapKey) as? [String: String] ?? [:]
    }

    /// After a restore the older book needs its days asked for again.
    static func forgetProgress() {
        for key in UserDefaults.standard.dictionaryRepresentation().keys
        where key.hasPrefix(lastKey) || key == runKey { UserDefaults.standard.removeObject(forKey: key) }
    }

    static func synced(_ bankAccount: String) {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "\(lastKey).\(bankAccount)")
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: runKey)
    }

    func map(_ picked: [String: String]) {
        // Unpicked accounts are stored as "" so the question is not asked again.
        let all = Dictionary(bankAccounts.map { ($0.id, picked[$0.id] ?? "") }, uniquingKeysWith: { a, _ in a })
        UserDefaults.standard.set(all, forKey: Self.mapKey)
        needsMapping = false
    }

    func resetMapping() {
        UserDefaults.standard.removeObject(forKey: Self.mapKey)
        for account in bankAccounts { UserDefaults.standard.removeObject(forKey: "\(Self.lastKey).\(account.id)") }
        UserDefaults.standard.removeObject(forKey: Self.runKey)
        UserDefaults.standard.removeObject(forKey: Self.firstKey)
        needsStart = true
        (done, part, collected) = ([], 0, [])
        resetCards()
        clicks = 0
        asked = false
    }

    func fillAgain() { filled = false }

    func reload() {
        (queried, done, clicks, added, filled, finished, verifying, idle) = (nil, [], 0, 0, false, false, false, 0)
        verificationSubmitted = false
        (entered, needsConfirm) = (false, false)
        problem = nil
        (part, collected) = (0, [])
        resetCards()
        status = T("正在連線…")
        view.load(URLRequest(url: Self.login))
    }

    /// One step of the script per call: fill the login, open the inquiry, query, read.
    func tick() async {
        let syncing = Automation.sync
        // Checked before waiting on the page, so that one that never finishes loading is retried too.
        if syncing, !cardDone, preview == nil, !needsMapping,
           let began = cardStarted, Date().timeIntervalSince(began) > 30 {
            return await retryCards()
        }
        guard let host = view.url?.host, Self.isBank(host), !view.isLoading,
              preview == nil, !needsMapping else { return }
        if let account = queried { return await readResult(account) }
        if Self.cardOnly, syncing, cardAccount != nil, !finished { return await readCardsOnly() }
        let mapped = mapping
        let next = !syncing || needsStart ? nil
            : bankAccounts.first { !(mapped[$0.id] ?? "").isEmpty && !done.contains($0.id) }
        let range = next.map { windows(for: $0.id) }.map { Self.roc($0[min(part, $0.count - 1)]) }
        if syncing, !Self.cardOnly, next == nil, !done.isEmpty, !finished {
            if !cardDone { return await readCards() }
            finished = true
        }
        let step = await send(Self.stepScript + "(cfg)", ["cfg": [
            "submit": !Self.cardOnly && next != nil, "account": next?.id ?? "", "direct": !directOff,
            "start": range?.start ?? [], "end": range?.end ?? [], "click": syncing && !finished && clicks < 8,
        ] as [String: Any]])
        switch step["state"] as? String {
        case "login":
            (done, added, clicks, finished, part, collected) = ([], 0, 0, false, 0, [])
            resetCards()
            idle = 0
            await fill()
            let check = entered ? await run(Self.verifyScript) as? String ?? "none" : "none"
            verifying = entered
            verified = check != "wait"
            if check == "ok", !verificationSubmitted, LoginGate.blocked(Self.site) {
                needsConfirm = true
                status = T("上次登入沒有成功。請確認帳密後再送出。")
            } else if check == "ok", !verificationSubmitted {
                verificationSubmitted = true
                LoginGate.attempt(Self.site)
                status = T("驗證完成，正在登入並同步…")
                submit()
            }
        case "clicked":
            needsConfirm = false
            LoginGate.clear(Self.site)
            verifying = false
            clicks += 1
            status = T("正在開啟帳務查詢…")
        case "form":
            needsConfirm = false
            LoginGate.clear(Self.site)
            (verifying, idle) = (false, 0)
            guard syncing else {
                status = T("自動同步已關閉：查詢後按「擷取本頁明細」。")
                break
            }
            let found = (step["accounts"] as? [[String]] ?? []).compactMap {
                $0.count == 2 && !$0[0].isEmpty ? BankAccount(id: $0[0], name: $0[1]) : nil
            }
            if bankAccounts.map(\.id) != found.map(\.id) { bankAccounts = found }
            if !found.isEmpty, found.allSatisfy({ mapping[$0.id] == nil }), !asked {
                (asked, needsMapping) = (true, true)   // cancelling does not bring it straight back
            }
            if Self.cardOnly, !needsStart, !needsMapping, !finished { await readCardsOnly() }
        case "submitted":
            queried = next?.id
            waited = 0
            status = T("查詢中…")
        case "answer":
            guard let account = next?.id else { break }
            let tables = step["tables"] as? [[[String]]] ?? []
            let found = BankRow.huaNan(tables: tables)
            let empty = step["empty"] as? Bool ?? false
            guard !found.isEmpty || empty else {
                directOff = true
                AppLog.shared.write("華南直接查詢讀不到明細，表格結構：\(BankRow.layout(tables: tables))")
                break
            }
            AppLog.shared.write("華南直接查詢 \(found.count) 筆")
            (verifying, clicks) = (false, 0)
            await take(found, failed: false, account: account)
        default:
            verifying = false
            idle += 1
            if idle == 20 && !finished {
                let inputs = await run("Array.from(document.querySelectorAll('input:not([type=hidden])')).map(function(e){return e.name}).join(',')")
                AppLog.shared.write("華南停在未知頁面：\(view.url?.path ?? "") 欄位=\(inputs as? String ?? "")")
                status = T("找不到登入頁或明細頁。可按「重新連線」，或在右上角顯示網頁查看。")
            }
        }
    }

    /// Calls the bank page's own login handler after the user completes Turnstile.
    func submit() {
        verifying = false
        view.evaluateJavaScript("if (typeof doSubmit === 'function') doSubmit();")
    }

    /// Leaves only the "are you human" box of the login page on screen; the user ticks it.
    private static let verifyScript = """
    (function(){
      var box = document.querySelector('.turnstile-region');
      if (!box) return 'none';
      if (!document.getElementById('smb-only')) {
        var style = document.createElement('style');
        style.id = 'smb-only';
        style.textContent = 'html,body{overflow:hidden!important;background:#fff!important}body *{visibility:hidden!important}'
          + '.turnstile-region,.turnstile-region *{visibility:visible!important}'
          + '.turnstile-region{position:fixed!important;left:0;top:0;z-index:2147483647;transform-origin:0 0;'
          + 'transform:scale(' + (window.innerWidth / 320) + ')}';
        document.head.appendChild(style);
        window.scrollTo(0, 0);
      }
      var token = document.querySelector('[name="verifyResponse"]');
      return token && token.value ? 'ok' : 'wait';
    })();
    """

    private func fill() async {
        guard !filled, Automation.login, LoginVault.has(Self.site) else {
            if !filled { status = T("請登入；可在右上角設定自動登入。") }
            return
        }
        filled = true   // once per page visit, so a cancelled Face ID is not asked again and again
        guard let fields = LoginVault.load(Self.site), fields.count == 3,
              let host = view.url?.host, Self.isBank(host) else { return }
        _ = await run(Self.fillScript + "(" + jsLiteral(fields) + ")")
        entered = true
        status = T("帳密已填好，請完成驗證後按登入。")
    }

    private func readResult(_ account: String) async {
        let rows = await rows(fresh: true)
        let empty = await run(Self.nothingFound) as? Bool ?? false
        waited += 1
        guard !rows.isEmpty || empty || waited > 12 else { return }
        queried = nil
        clicks = 0
        // No result after the handler ran here: try the page as it is next time.
        if rows.isEmpty && !empty { directOff = true }
        await take(rows, failed: rows.isEmpty && !empty, account: account)
    }

    /// One period of one account has been read; books the account after its last period.
    private func take(_ rows: [BankRow], failed: Bool, account: String) async {
        collected += rows
        // Statements post about a week late, so a little before the last sync is asked for too.
        let since = Self.saved("\(Self.lastKey).\(account)").map { $0.addingTimeInterval(-10 * 86400) }
        let from = Taipei.day(picked ?? since ?? Self.saved(Self.firstKey) ?? start).description
        // A long range is asked for three months at a time.
        if !failed, part + 1 < windows(for: account).count {
            part += 1
            return
        }
        let found = collected
        (part, collected) = (0, [])
        done.insert(account)
        // The card belongs to the account that shows card payments, else the first one.
        if !(mapping[account] ?? "").isEmpty,
           cardAccount == nil || found.contains(where: { $0.summary.contains("簽帳扣") || $0.isCardRecord == true }) {
            cardAccount = (account, from)
        }
        if failed {
            problem = T("這一頁沒有找到交易明細")
            let tables = await run(Self.tables) as? [[[String]]] ?? []
            AppLog.shared.write("華南自動查詢 0 筆，表格結構：\(BankRow.layout(tables: tables))")
        }
        if found.isEmpty {
            if !failed { Self.synced(account) }
            status = failed ? T("這一頁沒有找到交易明細") : T("這個帳戶沒有新明細")
            return
        }
        book(found, bankAccount: account, complete: !failed)
    }

    private func book(_ found: [BankRow], bankAccount: String, complete: Bool) {
        guard let store, let accountId = mapping[bankAccount] else { return }
        if Automation.write {
            let ledgerId = store.book.accounts.first { $0.id == accountId }?.ledgerId ?? store.activeLedgerId
            var count = 0
            // What an invoice seems to have booked waits for the user instead.
            let gone = Set(found.map(\.id)).subtracting(PendingInbox.shared.items.wanted(found, accountId: accountId).map(\.id))
            let doubtful = store.book.doubtful(found).union(store.book.doubtfulTopUps(found, accountId: accountId))
            if store.run({ count = try $0.importBankRows(found, ledgerId: ledgerId, accountId: accountId,
                                                         learn: Automation.learn, skip: doubtful.union(gone)) }) {
                PendingInbox.shared.change { $0.add(found.filter { doubtful.contains($0.id) }, accountId: accountId, book: store.book) }
                // An unfinished range is asked for again next time.
                if complete { Self.synced(bankAccount) }
                added += count
                status = T("已自動匯入 \(added) 筆")
            } else {
                problem = store.takeError() ?? T("儲存失敗")
                status = problem ?? ""
            }
        } else {
            // Entries already in the book still take the statement's date.
            var moved = store.book
            moved.redateCardEntries(found, accountId: accountId)
            if moved != store.book { _ = store.run { $0.redateCardEntries(found, accountId: accountId) } }
            PendingInbox.shared.change { $0.add(found, accountId: accountId, book: store.book) }
            // Kept on the phone from here on, so the next run can continue after it.
            if complete { Self.synced(bankAccount) }
            status = T("已放入暫存清單，共 \(PendingInbox.shared.items.count) 筆待確認")
        }
    }

    private func resetCards() {
        (cardRange, cardSubmitted, cardTries, cardOpens, cardRows, cardDone, cardAccount) = (Self.cardRanges[0], false, 0, 0, [], false, nil)
        (cardStarted, cardRetries, cardReload) = (nil, 0, false)
        (cardBusy, cardSame) = (false, false)
    }

    /// Loads the page again in a few seconds, counted as one of the two reloads.
    private func holdCards() {
        AppLog.shared.write("華南主機忙碌中（期別 \(cardRange)），稍後重新載入")
        cardBusy = true
        cardStarted = Date(timeIntervalSinceNow: -25)
    }

    /// A page that already shows the period has to be loaded afresh before it takes the query.
    private func reloadShownCards() -> Bool {
        guard cardSame else { return false }
        (cardSame, cardSubmitted, cardOpens, cardReload) = (false, false, 0, true)
        return true
    }

    /// Card purchases go to the mapped account that already holds some, else the first mapped one.
    private func readCardsOnly() async {
        if cardAccount == nil {
            let mapped = bankAccounts.filter { !(mapping[$0.id] ?? "").isEmpty }
            let used = mapped.first { bank in
                store?.book.transactions.contains {
                    $0.accountId == mapping[bank.id] && $0.id.hasPrefix("bank-hncb-")
                        && ($0.note.hasPrefix("刷卡") || $0.note.contains("簽帳扣"))
                } == true
            }
            guard let account = (used ?? mapped.first)?.id else { return }
            // The picked periods say how far back to go; a date set for this run still narrows them.
            cardAccount = (account, self.picked.map { Taipei.day($0).description } ?? "")
        }
        if !cardDone { await readCards() }
        if cardDone { finished = true }
    }

    /// One step per call: open the statement page, then ask for each picked period.
    private func readCards() async {
        guard cardAccount != nil else { cardDone = true; return }
        status = T("讀取簽帳卡刷卡紀錄…")
        if cardStarted == nil { cardStarted = Date() }
        if cardBusy || reloadShownCards() { return }
        cardTries += 1
        if cardSubmitted {
            _ = await run("window.__smbFresh = true")
            let tables = await run(Self.tables) as? [[[String]]] ?? []
            var answered = BankRow.hasCardStatement(tables: tables)
            // A period without purchases may come back as a plain "no data" page.
            if !answered, cardTries > 2 { answered = await run(Self.nothingFound) as? Bool ?? false }
            if answered {
                takeCards(tables)
                return
            }
            if await run(Self.hostBusy) as? Bool == true { return holdCards() }
        } else {
            let step = await send(Self.cardScript + "(range, open, direct, reload)",
                                  ["range": cardRange, "open": cardOpens == 0, "direct": !directOff,
                                   "reload": cardReload])
            if reloadShownCards() { return }
            switch step["state"] as? String {
            case "submitted": (cardSubmitted, cardTries) = (true, 0)
            case "busy": holdCards()
            case "answer":
                let tables = step["tables"] as? [[[String]]] ?? []
                if BankRow.hasCardStatement(tables: tables) || step["empty"] as? Bool == true {
                    takeCards(tables)
                } else {
                    directOff = true
                    AppLog.shared.write("華南直接查詢讀不到刷卡紀錄，表格結構：\(BankRow.layout(tables: tables))")
                }
                return
            case "opened": (cardOpens, cardReload) = (cardOpens + 1, false)
            case "login": finishCards(complete: false)
            default: break
            }
        }
    }

    /// Loads the statement page afresh, or gives up after the second reload.
    private func retryCards() async {
        if cardRetries < 2 {
            cardRetries += 1
            (cardBusy, cardSame) = (false, false)
            (cardSubmitted, cardTries, cardOpens, cardReload, cardStarted) = (false, 0, 0, true, Date())
            view.stopLoading()
            AppLog.shared.write("華南刷卡紀錄沒有結果，重新載入（第 \(cardRetries) 次）")
            return
        }
        let tables = await run(Self.tables) as? [[[String]]] ?? []
        let page = await run(Self.cardShape) as? String ?? ""
        AppLog.shared.write("華南刷卡紀錄讀取失敗（期別 \(cardRange)，已送出 \(cardSubmitted)），頁面：\(page)，表格結構：\(BankRow.layout(tables: tables))")
        finishCards(complete: false)
        finished = true
    }

    /// One period of the statement has been read.
    private func takeCards(_ tables: [[[String]]]) {
        cardRows += BankRow.huaNan(tables: tables).filter { $0.summary.hasPrefix("刷卡") }
        (cardSubmitted, cardTries, cardOpens) = (false, 0, 0)
        (cardStarted, cardRetries, cardReload) = (nil, 0, false)
        (cardBusy, cardSame) = (false, false)
        if let next = Self.cardRanges.first(where: { $0 > cardRange }) { cardRange = next }
        else { finishCards(complete: true) }
    }

    private func finishCards(complete: Bool) {
        cardDone = true
        guard let target = cardAccount else { return }
        let found = cardRows.filter { $0.dayKey >= target.since }
        cardRows = []
        if !found.isEmpty { book(found, bankAccount: target.bank, complete: false) }
        else if added == 0 && complete { status = T("刷卡紀錄沒有新明細") }
        if !complete { problem = T("簽帳卡刷卡紀錄沒有讀完，下次同步會再試") }
        if !complete { status = T("簽帳卡刷卡紀錄沒有讀完，下次同步會再試") }
    }

    func scrapeByHand() {
        Task { @MainActor in
            let found = await rows()
            if found.isEmpty { status = T("找不到明細。已記錄頁面結構，請到 設定 → 執行紀錄 分享給開發者。") }
            else { preview = Preview(rows: found, bankAccount: nil, accountId: "") }
        }
    }

    private func rows(fresh: Bool = false) async -> [BankRow] {
        guard let host = view.url?.host, Self.isBank(host) else { return [] }
        _ = await run("window.__smbFresh = \(fresh)")
        let tables = await run(Self.tables) as? [[[String]]] ?? []
        let rows = BankRow.huaNan(tables: tables)
        // Without a real sample of the page, this is what a fix is made from. No contents.
        if rows.isEmpty && !fresh { AppLog.shared.write("華南擷取 0 筆，表格結構：\(BankRow.layout(tables: tables))") }
        return rows
    }

    private func send(_ call: String, _ arguments: [String: Any]) async -> [String: Any] {
        let result = await DirectRequest.call(view, DirectRequest.bank + "\nreturn await " + call + ";", arguments)
        if result.isEmpty { directOff = true }
        if let why = result["why"] as? String {
            directOff = true
            AppLog.shared.write("華南直接查詢改用一般送出：\(why)")
        }
        return result
    }

    private func run(_ script: String) async -> Any? {
        await withCheckedContinuation { done in
            view.evaluateJavaScript(script) { result, _ in done.resume(returning: result) }
        }
    }

    private func windows(for account: String) -> [DayRange] {
        let since = picked ?? Self.saved("\(Self.lastKey).\(account)") ?? Self.saved(Self.firstKey) ?? start
        return SyncRange.split(from: Taipei.day(max(since, Self.earliest)), to: Taipei.day(Date()), days: 89)
    }

    /// ROC year, month, day of both ends, as the bank's form wants them.
    private static func roc(_ range: DayRange) -> (start: [Int], end: [Int]) {
        func parts(_ day: CivilDate) -> [Int] { [day.year - 1911, day.month, day.day] }
        return (parts(range.start), parts(range.end))
    }

    private static let nothingFound = """
    (function visit(win) {
      try {
        var body = win.document.body;
        if (body && !body.hasAttribute('data-smb-old') && /查無資料|沒有資料/.test(body.innerText)) return true;
        for (var i = 0; i < win.frames.length; i++) if (visit(win.frames[i])) return true;
      } catch (e) {}
      return false;
    })(window);
    """

    private static let hostBusy = """
    (function visit(win) {
      try {
        var body = win.document.body;
        if (body && !body.hasAttribute('data-smb-old') && /主機忙/.test(body.innerText)) return true;
        for (var i = 0; i < win.frames.length; i++) if (visit(win.frames[i])) return true;
      } catch (e) {}
      return false;
    })(window);
    """

    /// Fills the login form; pressing the button stays with the user.
    private static let fillScript = """
    (function(f){
      function set(q, v) { var el = document.querySelector(q); if (!el) return;
        el.value = v; el.dispatchEvent(new Event('input', {bubbles: true})); el.dispatchEvent(new Event('change', {bubbles: true})); }
      set('#USERIDTEXT, input[name="USERIDTEXT"]', f[0]);
      if (typeof window.syncHiddenUSERID === 'function') window.syncHiddenUSERID();
      set('#USERID, input[name="USERID"]', f[0]);
      set('#NICKNAME, input[name="NICKNAME"]', f[1]);
      set('#password, input[name="PASSWORD"]', f[2]);
      return true;
    })
    """

    /// Asks for one period of the debit card statement. When the page is not there yet and `open` is
    /// set, goes to it; a page already showing is never loaded again.
    private static let cardScript = """
    (async function(range, open, direct, reload){
      var docs = [];
      (function visit(win) { try { docs.push([win.document, win]); for (var i = 0; i < win.frames.length; i++) visit(win.frames[i]); } catch (e) {} })(window);
      if (docs.some(function(d){ return d[0].querySelector('#USERIDTEXT, input[name="USERIDTEXT"]'); })) return {state: 'login'};
      var inquiry = '/netbank/servlet/TrxDispatcher?trx=com.lb.wibc.trx.CrdDetailInq&state=prompt';
      function stale(doc) { return doc.body && doc.body.hasAttribute('data-smb-stale'); }
      if (reload) {
        // The pages on screen are marked, so that a slow load is not mistaken for the fresh page.
        docs.forEach(function(d){ if (d[0].body) d[0].body.setAttribute('data-smb-stale', '1'); });
        var again = null;
        docs.forEach(function(d){ again = again || d[0].querySelector('a[href*="CrdDetailInq"]'); });
        if (window.frames['main']) window.frames['main'].location.href = inquiry;
        else if (again) again.click();
        else window.location.reload();
        return {state: 'opened'};
      }
      for (var i = 0; i < docs.length; i++) {
        var doc = docs[i][0], win = docs[i][1];
        if (stale(doc)) continue;
        var type = doc.querySelector('select[name="TYPE"]'), period = doc.querySelector('select[name="RANGE"]');
        if (!type || !period || !type.querySelector('option[value="002"]')) continue;
        type.value = '002'; type.dispatchEvent(new Event('change', {bubbles: true}));
        period.value = String(range); period.dispatchEvent(new Event('change', {bubbles: true}));
        docs.forEach(function(d){ d[0].querySelectorAll('table, body').forEach(function(t){ t.setAttribute('data-smb-old', '1'); }); });
        var link = doc.querySelector('a[href*="submitForm"], a[onclick*="submitForm"]');
        var trigger = function(){
          try {
            if (typeof win.submitForm === 'function') win.submitForm();
            else if (link && direct) smbPress(win, link);
            else if (link) link.click();
            else period.form.submit();
          } catch (e) {
            if (link) link.click();
          }
        };
        if (direct) return await smbSend(docs, trigger);
        trigger();
        return {state: 'submitted'};
      }
      if (docs.some(function(d){ return !stale(d[0]) && String(d[1].location.href).indexOf('CrdDetailInq') >= 0; })) return {state: 'present'};
      if (!open) return {state: 'waiting'};
      var menu = null;
      docs.forEach(function(d){ menu = menu || d[0].querySelector('a[href*="CrdDetailInq"]'); });
      if (menu) menu.click();
      else if (window.frames['main']) window.frames['main'].location.href = inquiry;
      else return {state: 'waiting'};
      return {state: 'opened'};
    })
    """

    /// What the frames hold, by names only, for a bug report.
    private static let cardShape = """
    (function(){
      var out = [];
      (function visit(win, name) {
        try {
          var doc = win.document;
          var selects = Array.from(doc.querySelectorAll('select')).map(function(e){ return e.name; }).join(',');
          out.push(name + ' ' + win.location.pathname + ' select=' + selects + ' submitForm=' + typeof win.submitForm);
          for (var i = 0; i < win.frames.length; i++) visit(win.frames[i], name + '.' + (win.frames[i].name || i));
        } catch (e) { out.push(name + ' (other site)'); }
      })(window, 'top');
      return out.join(' | ');
    })();
    """

    /// Ported from SMB `HuaNanBankAutomation`: find the inquiry form, or click towards it.
    private static let stepScript = """
    (async function(cfg){
      var docs = [];
      (function visit(win) { try { docs.push([win.document, win]); for (var i = 0; i < win.frames.length; i++) visit(win.frames[i]); } catch (e) {} })(window);
      if (docs.some(function(d){ return d[0].querySelector('#USERIDTEXT, input[name="USERIDTEXT"]'); })) return {state: 'login'};
      for (var i = 0; i < docs.length; i++) {
        var doc = docs[i][0], win = docs[i][1];
        var acct = doc.querySelector('#acct1, select[name="acct1"]');
        if (!acct) continue;
        var accounts = Array.from(acct.options).map(function(o){ return [o.value, (o.textContent || '').trim()]; });
        if (!cfg.submit) return {state: 'form', accounts: accounts};
        function fire(el) { el.dispatchEvent(new Event('change', {bubbles: true})); }
        function pick(name, v) { var el = doc.querySelector('select[name="' + name + '"]'); if (!el) return false;
          var m = Array.from(el.options).find(function(o){ return parseInt(o.value, 10) === v || parseInt(o.textContent, 10) === v; });
          if (!m) return false; el.value = m.value; fire(el); return true; }
        acct.value = cfg.account; fire(acct);
        if (typeof win.changeAcct === 'function') try { win.changeAcct(0); } catch (e) {}
        var radio = doc.querySelector('input[type="radio"][name="inqtype"][value="3"]');
        if (radio) radio.click();
        if (typeof win.changeInqType === 'function') try { win.changeInqType(); } catch (e) {}
        var ok = pick('S_Year', cfg.start[0]) && pick('S_Month', cfg.start[1]) && pick('S_Date', cfg.start[2])
          && pick('E_Year', cfg.end[0]) && pick('E_Month', cfg.end[1]) && pick('E_Date', cfg.end[2]);
        if (!ok) return {state: 'form', accounts: accounts};
        docs.forEach(function(d){ d[0].querySelectorAll('table, body').forEach(function(t){ t.setAttribute('data-smb-old', '1'); }); });
        var link = doc.querySelector('a[href*="doSubmit"]');
        var handler = typeof win.doSubmit === 'function';
        if (!handler && !link) return {state: 'form', accounts: accounts};
        var trigger = function(){ if (handler) win.doSubmit(); else if (cfg.direct) smbPress(win, link); else link.click(); };
        if (cfg.direct) return await smbSend(docs, trigger);
        trigger();
        return {state: 'submitted'};
      }
      if (!cfg.click) return {state: 'idle'};
      var wanted = ['a[href*="InqMain"]', 'a[href*="InqAcctParent"], a[onclick*="InqAcctParent"]'];
      for (var j = 0; j < wanted.length; j++) {
        for (var k = 0; k < docs.length; k++) {
          var node = docs[k][0].querySelector(wanted[j]);
          if (node) { node.click(); return {state: 'clicked'}; }
        }
      }
      return {state: 'idle'};
    })
    """

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { reload() }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard action.targetFrame?.isMainFrame != false, let url = action.request.url, url.scheme != "about" else {
            return decisionHandler(.allow)
        }
        decisionHandler(url.scheme == "https" && Self.isBank(url.host ?? "") ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { filled = false }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        // -999: replaced by another navigation.
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        status = T("無法連線：\(error.localizedDescription)")
        AppLog.shared.write("華南連線失敗：\(error.localizedDescription)")
    }

    /// Links that open a new window stay in this one.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil { webView.load(action.request) }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        // Left open it freezes the page, and there is nothing for the user to decide.
        if cardStarted != nil, !cardDone, message.contains("查詢結果和查詢條件相符") {
            cardSame = true
            return completionHandler()
        }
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
        guard !quiet, let top else { return fallback() }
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
