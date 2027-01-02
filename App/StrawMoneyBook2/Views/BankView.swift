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
                NavigationLink { BankView() } label: { SourceLabel(site: .bank) }
                CustomBankRows()
            }
            Section(T("發票")) {
                NavigationLink { EInvoiceView() } label: { SourceLabel(site: .invoice) }
            }
            Section(T("電子票證")) {
                ForEach(TransitCard.allCases) { card in
                    NavigationLink { TransitCardView(card: card) } label: { SourceLabel(site: .card(card)) }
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
    @StateObject private var portal = BankPortal(asking: true)
    @State private var showPage = false

    /// The website shows only when asked for, or when automatic sync is off and it must be used by hand.
    private var hidden: Bool { Automation.sync(BankPortal.site) && !showPage }
    @State private var settingLogin = false
    @State private var shared: SharedFile?

    private struct SharedFile: Identifiable {
        let url: URL
        var id: String { url.path }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !hidden { Text(portal.status).font(.footnote).themeColor(\.muted).padding(8) }
            if !hidden, portal.needsStart, Automation.sync(BankPortal.site) {
                Button(T("開始同步")) { portal.confirmStart() }.padding(.bottom, 8)
            }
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
                                hasLogin: Automation.login(BankPortal.site) && LoginVault.has(BankPortal.site),
                                submit: { _ in }, setUpLogin: { settingLogin = true },
                                reload: { portal.reload() }, start: $portal.start, earliest: BankPortal.earliest,
                                needsStart: portal.needsStart, confirmStart: { portal.confirmStart() },
                                note: BankPortal.cardClosed ? T("每月 1 號華南暫停簽帳卡查詢，刷卡紀錄明天再同步") : portal.cardNote)
                }
            }
            if checking {
                Button(T("登入並同步")) { portal.submit() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!portal.verified)
                    .padding([.top, .horizontal], 16)
                Button(T("重新連線")) { portal.reload() }.font(.footnote).padding(8)
                Spacer()
                Button { settingLogin = true } label: { FALabel(T("帳號設定"), "fa-gear") }.padding()
            }
            if !hidden { Button(T("擷取本頁明細")) { portal.scrapeByHand() }.padding(12) }
        }
        .toolbar {
            Menu {
                Button(T("帳號設定")) { settingLogin = true }
                Button(showPage ? T("隱藏網頁") : T("顯示網頁（疑難排解）")) { showPage.toggle() }
                Button(T("重設帳戶對應")) { portal.resetMapping() }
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
            SourceSettingsSheet(site: .bank)
        }
        .themedPage()
        .onAppear {
            portal.restartIfChanged()
            portal.refreshStart()
        }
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
                let had = Set($0.transactions.map(\.id))
                _ = try $0.importBankRows(rows, ledgerId: ledgerId, accountId: accountId, learn: Automation.learn,
                                          choices: suggested.merging(edited) { $1 }, skip: skipped)
                // Seen and accepted in this form.
                $0.markConfirmed(ids: Set($0.transactions.map(\.id)).subtracting(had))
            })
            if result == nil, let bank = preview.bankAccount { BankPortal.synced(bank) }
            if result == nil, let key = preview.remember { UserDefaults.standard.set(accountId, forKey: key) }
            if result == nil, let card = preview.card {
                AutoSync.succeeded(.card(card))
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

    /// What the date field shows: the day of the last finished sync, or the day the user chose since.
    @Published var start = BankPortal.saved(BankPortal.syncedKey) ?? BankPortal.saved(BankPortal.floorKey) ?? BankPortal.saved(BankPortal.firstKey)
        ?? Taipei.calendar.dateInterval(of: .month, for: Date())?.start ?? Date() {
        didSet {
            guard !advancing else { return }
            UserDefaults.standard.set(start.timeIntervalSince1970, forKey: BankPortal.floorKey)
            UserDefaults.standard.removeObject(forKey: BankPortal.syncedKey)
            BankPortal.rangeRevision += 1
            // Another first day asks for other lines of the periods already read.
            UserDefaults.standard.removeObject(forKey: BankPortal.cardReadKey)
            if !cardStarted { resetCards() }
            cardNote = nil
            // Kept even if this run fails or is closed half way.
            if BankPortal.saved(BankPortal.runKey) == nil {
                UserDefaults.standard.set(start.timeIntervalSince1970, forKey: BankPortal.firstKey)
            }
        }
    }
    @Published private(set) var needsStart = BankPortal.saved(BankPortal.runKey) == nil
        && BankPortal.saved(BankPortal.firstKey) == nil

    /// The screen: every visit waits for the user to look at the day and press the button. A run
    /// behind the app does not.
    convenience init(asking: Bool) {
        self.init()
        if asking { needsStart = true }
    }

    func confirmStart() {
        finished = false
        // The day shown may be the last sync's; the chosen one stays what it was.
        if Self.floorDay == nil {
            UserDefaults.standard.set(start.timeIntervalSince1970, forKey: Self.floorKey)
        }
        // Tells a run behind the app that the first one has been started by hand.
        if Self.saved(Self.firstKey) == nil {
            UserDefaults.standard.set((Self.saved(Self.floorKey) ?? start).timeIntervalSince1970, forKey: Self.firstKey)
        }
        needsStart = false
        // A login page left open for long may have run out.
        if !signedIn, Date().timeIntervalSince(loadedAt) > 180 { reload() }
    }
    private var loadedAt = Date()

    private static let floorKey = "bank.hncb.floor"
    /// The day of the last sync that read everything; gone once the user picks a day.
    private static let syncedKey = "bank.hncb.synced"
    private var advancing = false

    /// The date field moves on to today. What is taken from the bank still starts at the chosen day,
    /// as a card purchase may show up days after it was made.
    private func advance() {
        let now = Date()
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: Self.syncedKey)
        show(now)
    }

    /// Sets the field without it counting as a day picked by the user.
    private func show(_ day: Date) {
        advancing = true
        start = day
        advancing = false
    }

    /// A screen left open may have been overtaken by a run behind the app.
    func refreshStart() {
        guard needsStart || finished,
              let day = Self.saved(Self.syncedKey) ?? Self.saved(Self.floorKey) ?? Self.saved(Self.firstKey),
              day != start else { return }
        show(day)
    }

    /// The day the user chose to start from: nothing dated before it is taken from the bank.
    static var floorDay: String? {
        (saved(floorKey) ?? saved(firstKey)).map { Taipei.day($0).description }
    }

    /// Accounts whose page showed 簽帳扣 lines, or card records, in this run.
    private var advanceAccounts: Set<String> = [], recordAccounts: Set<String> = []
    /// Accounts whose query brought no answer in this run.
    private var unread: Set<String> = []

    /// The card is read first. Its lines wait here when which account they belong to can only be
    /// told from the account pages.
    private var cardRows: [BankRow]?
    private var cardStarted = false

    /// How much of a run is read: the card's periods, then the accounts.
    var progress: Double {
        let ranges = card.ranges
        let accounts = mappedAccounts
        guard !accounts.isEmpty else { return 0 }
        let cards = cardDone ? ranges.count : cardStarted ? ranges.firstIndex(of: card.range) ?? 0 : 0
        var read = Double(accounts.filter(done.contains).count)
        if !spans.isEmpty { read += Double(part) / Double(spans.count) }
        return (Double(cards) + read) / Double(ranges.count + accounts.count)
    }

    private var mappedAccounts: [String] { bankAccounts.map(\.id).filter { !(mapping[$0] ?? "").isEmpty } }

    /// The account known to be the card's before any account page is read: the one whose entries
    /// already hold card purchases, or the only book account there is.
    private var sureCardAccount: String? {
        let held = mappedAccounts.first { bank in
            store?.book.transactions.contains {
                $0.accountId == mapping[bank] && $0.id.hasPrefix("bank-hncb-")
                    && ($0.note.hasPrefix("刷卡") || $0.note.contains("簽帳扣"))
            } == true
        }
        return held ?? (Set(mappedAccounts.compactMap { mapping[$0] }).count == 1 ? mappedAccounts.first : nil)
    }

    private func bookWaitingCard() {
        guard let found = cardRows else { return }
        // A wrong guess would stick, so nothing is guessed before every account has been read.
        let allRead = mappedAccounts.allSatisfy(done.contains) && unread.isEmpty
        let account = sureCardAccount ?? mappedAccounts.first(where: advanceAccounts.contains)
            ?? (allRead ? mappedAccounts.first(where: recordAccounts.contains) ?? mappedAccounts.first : nil)
        guard let account else { return }
        cardRows = nil
        if book(found, bankAccount: account, complete: false) { noteCardsRead() }
    }

    /// The available balance shown for the account being read (unbilled card purchases taken off).
    private var balance: MinorAmount?

    private func readAvailable(_ tables: [[[String]]], account: String) async {
        if let found = BankRow.availableBalance(tables: tables, account: account) { balance = found; return }
        let text = await run(Self.availableText) as? String ?? ""
        if let found = BankRow.amount(text) { balance = found }
    }

    /// "可用餘額 1,234" written outside a table, in any frame.
    private static let availableText = """
    (function visit(win) {
      try {
        var body = win.document.body;
        var found = body && body.innerText.match(/可用餘額[ \\t：:新臺台幣NTD$元()（）]{0,12}(-?[0-9][0-9,]*(\\.[0-9]+)?)(?![-0-9])/);
        if (found) return found[1];
        for (var i = 0; i < win.frames.length; i++) { var inner = visit(win.frames[i]); if (inner) return inner; }
      } catch (e) {}
      return '';
    })(window);
    """

    private var part = 0
    /// Where the account being read was asked from.
    private var askedFrom: CivilDate?
    /// Grows whenever what has been read so far no longer counts.
    private static var rangeRevision = 0
    /// Its value when the run's range was fixed.
    private var askedRevision: Int?
    private var spans: [DayRange] = []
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
    @Published private(set) var verifying = false {
        // No white slab around the box on a dark theme; the bank's own pages keep their white.
        didSet {
            view.isOpaque = !verifying
            view.backgroundColor = verifying ? .clear : .white
            view.scrollView.backgroundColor = view.backgroundColor
        }
    }
    @Published private(set) var verified = false
    private var idle = 0
    var seen = BankPortal.settings

    static var settings: String { "\(LoginVault.revision)-\(Automation.login(site))-\(Automation.sync(site))-\(cardRanges)" }

    private static let rangesKey = "bank.hncb.card.ranges"
    /// Never empty, in the page's order; only the unposted lines until the user picks more.
    static var cardRanges: [Int] {
        get {
            let saved = (UserDefaults.standard.array(forKey: rangesKey) as? [Int] ?? []).filter((0...3).contains).sorted()
            return saved.isEmpty ? [0] : saved
        }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: rangesKey) }
    }

    /// A new name: earlier versions also wrote the old ones when the page had only not loaded yet, or
    /// when every line was from before the chosen day.
    private static let cardReadKey = "bank.hncb.currentReached"

    /// The picked periods, and the ones a new statement period calls for.
    private static var rangesToRead: [Int] {
        CardSync.ranges(picked: cardRanges, lastRead: saved(cardReadKey).map(Taipei.day), today: Taipei.day(Date()))
    }

    /// Every period asked for was read, the current one had lines from the chosen day on, and they
    /// are kept. Until then every sync asks for both.
    private func noteCardsRead() {
        // A day changed since the lines were picked out: they are picked anew next time.
        guard cardComplete, cardFloor == Self.floorDay ?? "", card.currentReached(cardFloor) else { return }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.cardReadKey)
    }

    /// Starts over when the saved login or the switches changed while another screen was up.
    func restartIfChanged() {
        guard seen != Self.settings else { return }
        seen = Self.settings
        reload()
    }
    @Published private(set) var finished = false {
        didSet {
            guard finished, !oldValue else { return }
            if problem == nil {
                AutoSync.succeeded(.bank)
                // Not when a day was picked, or the book replaced, while this run was reading.
                if askedRevision == Self.rangeRevision { advance() }
            }
            BankStore.shared.synced()
        }
    }
    @Published private(set) var bankAccounts: [BankAccount] = []

    private var filled = false
    /// The saved login is in the page's boxes; without it the page is left as it is.
    private var entered = false
    /// Submit once after the user completes Turnstile; the challenge itself stays user-operated.
    private(set) var verificationSubmitted = false
    @Published private(set) var blanks = 0
    /// Steps in a row that found the page still loading.
    private var loadingSteps = 0
    /// At the login page with the box not passed, or the page still loading.
    var loginWaiting: Bool {
        !signedIn && !verificationSubmitted && (verifying ? !verified : view.isLoading)
    }
    private var reloadedBlank = false
    /// The site let the login in during this run.
    private(set) var signedIn = false
    private var asked = false
    private var queried: String?
    /// The bank said in a message that the account query found nothing.
    private var saidEmpty = false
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

    // The debit card statement page, read before the accounts.
    /// A direct answer had no lines in it, so the statement is read from the page for this run.
    private var cardByPage = false
    private var card = CardSync(ranges: BankPortal.rangesToRead)
    private var cardDone = false
    /// The query is being sent: a message of the bank that comes now answers it.
    private var cardAsking = false
    /// Done with every period read, and not skipped for the day.
    private var cardComplete = false
    private var rangesLogged = false
    /// The first day the card's lines were kept from.
    private var cardFloor = ""
    /// Said when the card's lines are all from before the chosen day, as nothing of them shows.
    @Published private(set) var cardNote: String?

    var mapping: [String: String] { Self.savedMapping }

    static var savedMapping: [String: String] {
        UserDefaults.standard.dictionary(forKey: mapKey) as? [String: String] ?? [:]
    }

    /// After a restore the older book needs its days asked for again.
    static func forgetProgress() {
        rangeRevision += 1
        for key in UserDefaults.standard.dictionaryRepresentation().keys
        where key.hasPrefix(lastKey) || key == runKey || key == cardReadKey || key == syncedKey { UserDefaults.standard.removeObject(forKey: key) }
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
        Self.rangeRevision += 1
        askedRevision = nil
        // Older versions kept the chosen day under the first key only.
        let chosen = Self.saved(Self.floorKey) ?? Self.saved(Self.firstKey)
        UserDefaults.standard.removeObject(forKey: Self.mapKey)
        for account in bankAccounts { UserDefaults.standard.removeObject(forKey: "\(Self.lastKey).\(account.id)") }
        UserDefaults.standard.removeObject(forKey: Self.runKey)
        UserDefaults.standard.removeObject(forKey: Self.cardReadKey)
        UserDefaults.standard.removeObject(forKey: Self.firstKey)
        UserDefaults.standard.removeObject(forKey: Self.syncedKey)
        if let chosen {
            UserDefaults.standard.set(chosen.timeIntervalSince1970, forKey: Self.floorKey)
            show(chosen)
        }
        needsStart = true
        (done, part, collected, spans) = ([], 0, [], [])
        (queried, saidEmpty, finished, idle, problem, added) = (nil, false, false, 0, nil, 0)
        resetCards()
        clicks = 0
        asked = false
    }

    func fillAgain() { filled = false }

    func reload() {
        (queried, done, clicks, added, filled, finished, verifying, idle) = (nil, [], 0, 0, false, false, false, 0)
        verificationSubmitted = false
        (blanks, reloadedBlank, signedIn, loadingSteps) = (0, false, false, 0)
        (entered, needsConfirm) = (false, false)
        problem = nil
        (part, collected, spans) = (0, [], [])
        resetCards()
        status = T("正在連線…")
        loadedAt = Date()
        view.load(URLRequest(url: Self.login))
    }

    /// One step of the script per call: fill the login, open the inquiry, query, read.
    func tick() async {
        let syncing = Automation.sync(Self.site)
        // Not even signed in before the button is pressed.
        if syncing, needsStart { return }
        // Checked before waiting on the page, so that one that never finishes loading is retried too.
        // A slow page is waited for, within limits, rather than cut off.
        if syncing, cardStarted, !cardDone, card.started != nil, view.isLoading { _ = card.stillLoading() }
        if syncing, !cardDone, preview == nil, !needsMapping, !card.saidEmpty, card.overdue() {
            return await retryCards()
        }
        loadingSteps = view.isLoading ? loadingSteps + 1 : 0
        // One part that never arrives (the box's own frame, say) does not hold the login back.
        let loaded = !view.isLoading || loadingSteps > 6 && !signedIn && !verificationSubmitted
        guard let host = view.url?.host, Self.isBank(host), loaded,
              preview == nil, !needsMapping else { return }
        if let account = queried { return await readResult(account) }
        let mapped = mapping
        let next = !syncing || needsStart ? nil
            : bankAccounts.first { !(mapped[$0.id] ?? "").isEmpty && !done.contains($0.id) }
        // Fixed for the run: a date picked half way counts from the next one.
        if next != nil, spans.isEmpty { spans = windows() }
        if part == 0 { askedFrom = spans.first?.start }
        let range = next.map { _ in Self.roc(spans[min(part, spans.count - 1)]) }
        if syncing, cardStarted, !cardDone, !finished { return await readCards() }
        if syncing, next == nil, !done.isEmpty, !finished {
            bookWaitingCard()
            finished = true
        }
        let step = await send(Self.stepScript + "(cfg)", ["cfg": [
            "submit": next != nil && cardDone, "account": next?.id ?? "", "direct": !directOff,
            "start": range?.start ?? [], "end": range?.end ?? [], "click": syncing && !finished && clicks < 8,
        ] as [String: Any]])
        switch step["state"] as? String {
        case "login":
            (done, added, clicks, finished, part, collected) = ([], 0, 0, false, 0, [])
            spans = []
            problem = nil
            resetCards()
            idle = 0
            await fill()
            let check = entered ? await run(Self.verifyScript(background: Self.themeBackground)) as? String ?? "none" : "none"
            // Still loading and no box yet: not a page without one.
            verifying = entered && !(check == "none" && view.isLoading)
            verified = check != "wait" && check != "blank"
            // A box that never drew has nothing to tick: the page is loaded once more.
            if check == "blank" { blanks += 1 } else if blanks > 0 { blanks = 0 }
            if blanks == 10, !reloadedBlank {
                (reloadedBlank, filled, entered, verifying, loadingSteps) = (true, false, false, false, 0)
                AppLog.shared.write("華南驗證框沒有載入，重新載入登入頁")
                view.load(URLRequest(url: Self.login))
                return
            }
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
            signedIn = true
            needsConfirm = false
            LoginGate.clear(Self.site)
            verifying = false
            clicks += 1
            status = T("正在開啟帳務查詢…")
        case "form":
            signedIn = true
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
            if !cardDone, !needsStart, !needsMapping, !finished, !mappedAccounts.isEmpty {
                cardStarted = true
                await readCards()
            }
        case "submitted":
            (queried, saidEmpty) = (next?.id, false)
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
            await readAvailable(tables, account: account)
            AppLog.shared.write("華南直接查詢 \(found.count) 筆")
            (verifying, clicks) = (false, 0)
            await take(found, failed: false, account: account)
        default:
            verifying = false
            idle += 1
            // The account pages cannot be reached: what the card said is not left waiting.
            if idle == 20 { bookWaitingCard() }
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
    /// The chosen theme's background as a CSS colour.
    private static var themeBackground: String {
        let theme = Theme.resolve(UserDefaults.standard.string(forKey: "theme") ?? Theme.defaultID,
                                  custom: UserDefaults.standard.string(forKey: ThemeCustom.key) ?? "")
        var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        UIColor(theme.bg).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return "rgb(\(Int(red * 255)),\(Int(green * 255)),\(Int(blue * 255)))"
    }

    private static func verifyScript(background: String) -> String { """
    (function(){
      var box = document.querySelector('.turnstile-region');
      if (!box) return 'none';
      var style = document.getElementById('smb-only');
      if (!style) {
        style = document.createElement('style');
        style.id = 'smb-only';
        document.head.appendChild(style);
        window.scrollTo(0, 0);
      }
      // Set again each time: the page moves between the screen and the narrower sheet.
      var css = 'html,body{overflow:hidden!important;background:\(background)!important}body *{visibility:hidden!important}'
        + '.turnstile-region,.turnstile-region *{visibility:visible!important}'
        + '.turnstile-region{position:fixed!important;left:0;top:0;z-index:2147483647;transform-origin:0 0;'
        + 'transform:scale(' + Math.min(window.innerWidth / 320, window.innerHeight / 70) + ')}';
      if (style.textContent !== css) style.textContent = css;
      var token = document.querySelector('[name="verifyResponse"]');
      // The page's own login handler may still be on its way.
      if (token && token.value) return typeof doSubmit === 'function' ? 'ok' : 'wait';
      return box.childElementCount ? 'wait' : 'blank';
    })();
    """ }

    private func fill() async {
        guard !filled, Automation.login(Self.site), LoginVault.has(Self.site) else {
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
        let shown = await run(Self.nothingFound) as? Bool ?? false
        let empty = shown || saidEmpty
        waited += 1
        guard !rows.isEmpty || empty || waited > 12 else { return }
        (queried, saidEmpty) = (nil, false)
        clicks = 0
        // No result after the handler ran here: try the page as it is next time.
        if rows.isEmpty && !empty { directOff = true }
        await readAvailable(await run(Self.tables) as? [[[String]]] ?? [], account: account)
        await take(rows, failed: rows.isEmpty && !empty, account: account)
    }

    /// One period of one account has been read; books the account after its last period.
    private func take(_ rows: [BankRow], failed: Bool, account: String) async {
        collected += rows
        // A long range is asked for three months at a time.
        if !failed, part + 1 < spans.count {
            part += 1
            return
        }
        let found = collected
        if !failed, let accountId = mapping[account], !accountId.isEmpty {
            if let askedFrom {
                BankStore.shared.change {
                    $0.cover(bankAccount: account, accountId: accountId, from: askedFrom, to: Taipei.day(Date()))
                }
            }
            if let balance {
                BankStore.shared.change {
                    $0.note(bankAccount: account, accountId: accountId, minor: balance, today: Taipei.day(Date()))
                }
            } else {
                // Without it nothing is compared; the shape of the page is what a fix is made from.
                let tables = await run(Self.tables) as? [[[String]]] ?? []
                AppLog.shared.write("華南找不到可用餘額，表格結構：\(BankRow.layout(tables: tables))")
            }
        }
        balance = nil
        (part, collected) = (0, [])
        done.insert(account)
        if found.contains(where: { $0.summary.contains("簽帳扣") }) { advanceAccounts.insert(account) }
        if found.contains(where: { $0.isCardRecord == true }) { recordAccounts.insert(account) }
        if failed {
            unread.insert(account)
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

    /// Whether the lines are now in the book or the list.
    @discardableResult
    private func book(_ read: [BankRow], bankAccount: String, complete: Bool) -> Bool {
        guard let store, let accountId = mapping[bankAccount] else { return false }
        defer { logOutcome(read, accountId: accountId, book: store.book) }
        let floor = Self.floorDay ?? ""
        // Older lines are still matched against, so that a purchase's later lines are not taken for new
        // ones; they are only never booked or listed.
        let found = read
        let early = Set(read.filter { $0.dayKey < floor || $0.isAccountAdvance }.map(\.id))
        BankStore.shared.change { $0.keep(found, accountId: accountId, today: Taipei.day(Date())) }
        let unkept = T("待匯入清單無法儲存，下次同步會再試")
        if Automation.write(Self.site) && PendingInbox.shared.ready {
            let ledgerId = store.book.accounts.first { $0.id == accountId }?.ledgerId ?? store.activeLedgerId
            var result = AutoImportResult()
            // Lines that may already be half of a top-up, or a repeat, wait for the user.
            let gone = Set(found.map(\.id)).subtracting(PendingInbox.shared.items.wanted(found, accountId: accountId).map(\.id))
            let doubtful = store.book.doubtfulTopUps(found, accountId: accountId)
                .union(found.filter { $0.maybeRepeat == true }.map(\.id))
            let waiting = PendingInbox.shared.items.wanted(PendingInbox.shared.items.invoices)
            let invoiceLedgerId = store.activeLedgerId
            if store.run({ result = try $0.autoImportBankRows(found, ledgerId: ledgerId, accountId: accountId,
                                                              waiting: waiting, invoiceLedgerId: invoiceLedgerId,
                                                              learn: Automation.learn, skip: doubtful.union(gone).union(early),
                                                              forced: PendingInbox.shared.items.forcedRows(accountId: accountId)) }) {
                // What was not booked stays in the list; what the book already had is set aside there.
                let kept = PendingInbox.shared.change {
                    $0.invoiceLedgerId = invoiceLedgerId
                    $0.add(found, accountId: accountId, book: store.book)
                    $0.dropBank(before: floor)
                    $0.queueReview(result.review, resolved: result.resolved)
                    $0.prune(book: store.book)
                }
                // An unfinished range is asked for again next time.
                if complete && kept { Self.synced(bankAccount) }
                added += result.added + result.merged
                status = T("已自動匯入 \(added) 筆")
                if !kept { (problem, status) = (unkept, unkept) }
                return kept
            } else {
                problem = store.takeError() ?? T("儲存失敗")
                status = problem ?? ""
                return false
            }
        } else {
            // Entries already in the book still take the statement's date.
            var moved = store.book
            moved.redateCardEntries(found, accountId: accountId)
            if moved != store.book, PendingInbox.shared.ready { _ = store.run { $0.redateCardEntries(found, accountId: accountId) } }
            let kept = PendingInbox.shared.change {
                $0.add(found, accountId: accountId, book: store.book)
                $0.dropBank(before: floor)
            }
            // Kept on the phone from here on, so the next run can continue after it.
            if complete && kept { Self.synced(bankAccount) }
            status = T("已放入暫存清單，共 \(PendingInbox.shared.items.count) 筆待確認")
            if !kept { (problem, status) = (unkept, unkept) }
            return kept
        }
    }

    /// Where the lines went, as counts only.
    private func logOutcome(_ rows: [BankRow], accountId: String, book: LedgerBook) {
        let lines = rows.map { PendingImports.BankLine(row: $0, accountId: accountId) }
        var counts: [String: Int] = [:]
        for state in book.bankLineStates(lines, pending: PendingInbox.shared.items) { counts[state.logName, default: 0] += 1 }
        AppLog.shared.write("華南讀到 \(rows.count) 筆："
            + counts.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: "、"))
    }

    private func resetCards() {
        card = CardSync(ranges: Self.rangesToRead)
        (cardComplete, rangesLogged, cardNote) = (false, false, nil)
        (cardDone, cardStarted, cardRows, cardByPage) = (false, false, nil, false)
        (advanceAccounts, recordAccounts, unread) = ([], [], [])
    }

    private func holdCards() {
        AppLog.shared.write("華南主機忙碌中（期別 \(card.range)），稍後重新載入")
        card.hold()
    }

    static var cardClosed: Bool { CardSync.isClosed(on: Taipei.day(Date())) }

    /// One step per call: open the statement page, then ask for each picked period.
    private func readCards() async {
        if Self.cardClosed {
            // Periods read before midnight are still booked.
            finishCards(complete: true)
            status = T("每月 1 號華南暫停簽帳卡查詢，刷卡紀錄明天再同步")
            return
        }
        status = T("讀取簽帳卡刷卡紀錄…") + " " + Self.rangeName(card.range)
        card.begin()
        if card.saidEmpty { return takeCards([]) }
        if !rangesLogged {
            rangesLogged = true
            AppLog.shared.write("華南刷卡紀錄要查：\(card.ranges.map(Self.rangeName).joined(separator: "、"))")
        }
        if card.busy || card.reloadShown() { return }
        card.step()
        if card.submitted {
            _ = await run("window.__smbFresh = true")
            let tables = await run(Self.tables) as? [[[String]]] ?? []
            let saysEmpty = await run(Self.nothingFound) as? Bool ?? false
            let loading = await run(Self.pageLoading) as? Bool ?? false
            if card.ready(tables, saysEmpty: saysEmpty, loading: loading) {
                takeCards(tables)
                return
            }
            if await run(Self.hostBusy) as? Bool == true { return holdCards() }
        } else {
            cardAsking = true
            defer { cardAsking = false }
            let step = await send(Self.cardScript + "(range, open, direct, reload)",
                                  ["range": card.range, "open": card.opens == 0, "direct": !directOff && !cardByPage,
                                   "reload": card.reload])
            if card.reloadShown() { return }
            switch step["state"] as? String {
            case "submitted": card.sent()
            case "busy": holdCards()
            case "answer":
                let tables = step["tables"] as? [[[String]]] ?? []
                // Only lines are proof: an answer without any is asked for again on the page itself,
                // where they can be waited for.
                if CardSync.purchaseCount(tables) > 0 {
                    takeCards(tables)
                } else {
                    cardByPage = true
                    AppLog.shared.write("華南直接查詢讀不到刷卡紀錄，表格結構：\(BankRow.layout(tables: tables))")
                }
                return
            case "opened": card.opened()
            case "present":
                if await run(Self.pageLoading) as? Bool == true { _ = card.stillLoading() } else { card.withoutForm() }
            case "login": finishCards(complete: false)
            default: break
            }
        }
    }

    /// Loads the statement page afresh, or gives up after the second reload.
    private func retryCards() async {
        if card.retry() {
            view.stopLoading()
            AppLog.shared.write("華南刷卡紀錄沒有結果，重新載入（第 \(card.retries) 次）")
            return
        }
        let tables = await run(Self.tables) as? [[[String]]] ?? []
        let page = await run(Self.cardShape) as? String ?? ""
        AppLog.shared.write("華南刷卡紀錄讀取失敗（期別 \(card.range)，已送出 \(card.submitted)），頁面：\(page)，表格結構：\(BankRow.layout(tables: tables))")
        // A page that never finishes loading would keep every later step waiting.
        view.stopLoading()
        if !card.skip() { finishCards(complete: false) }
    }

    /// One period of the statement has been read.
    private func takeCards(_ tables: [[[String]]]) {
        let count = CardSync.purchaseCount(tables)
        AppLog.shared.write("華南刷卡紀錄 \(Self.rangeName(card.range))：\(count == 0 ? "查無資料" : "\(count) 筆")")
        if !card.take(tables) { finishCards(complete: !card.failed) }
    }

    /// The page's own options, 0 to 3.
    static func rangeName(_ range: Int) -> String {
        let names = [T("未入帳"), T("本期"), T("上一期"), T("前二期")]
        return names.indices.contains(range) ? names[range] : ""
    }

    private func finishCards(complete: Bool) {
        cardDone = true
        cardComplete = complete && !Self.cardClosed
        // The way back to the account pages takes its own clicks.
        clicks = 0
        let floor = Self.floorDay ?? ""
        cardFloor = floor
        let found = card.rows(since: floor), all = card.rows(since: "")
        if let last = all.map(\.dayKey).max() {
            AppLog.shared.write("華南刷卡紀錄共 \(all.count) 筆，最後一筆 \(last)，起始日 \(floor) 起有 \(found.count) 筆")
            if found.isEmpty {
                cardNote = T("讀到 \(all.count) 筆刷卡紀錄，都在起始日 \(floor) 之前，沒有列入。要列入請把起始日改早。")
            }
        }
        if !found.isEmpty {
            cardRows = found
            if sureCardAccount != nil { bookWaitingCard() }
        } else if complete {
            noteCardsRead()
            status = T("刷卡紀錄沒有新明細")
        }
        if !complete { problem = T("簽帳卡刷卡紀錄沒有讀完，下次同步會再試") }
        if !complete { status = T("簽帳卡刷卡紀錄沒有讀完，下次同步會再試") }
    }

    /// For a run that is stopped before the last period: what has been read is kept now.
    func keepWhatWasRead() {
        if cardStarted, !cardDone { finishCards(complete: false) }
        bookWaitingCard()
    }

    func scrapeByHand() {
        Task { @MainActor in
            let floor = Self.floorDay ?? ""
            let found = await rows().filter { $0.dayKey >= floor && !$0.isAccountAdvance }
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

    /// The chosen day, or a little before the last finished sync, up to today.
    private func windows() -> [DayRange] {
        let chosen = max(Self.saved(Self.floorKey) ?? Self.saved(Self.firstKey) ?? start, Self.earliest)
        askedRevision = Self.rangeRevision
        let from = SyncRange.begin(chosen: Taipei.day(chosen), synced: Self.saved(Self.syncedKey).map(Taipei.day))
        return SyncRange.split(from: from, to: Taipei.day(Date()), days: 89)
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
        if (body && !body.hasAttribute('data-smb-old') && (body.innerText.match(/.+/g) || []).some(function(l){ var t = l.split(/[^一-龥]+/).join(''); return t.length <= 20 && /查無.{0,8}(資料|紀錄|記錄|明細|交易)|沒有(符合.{0,6}|任何|相關)?(資料|紀錄|記錄|交易|明細)/.test(t) && !/(若|如|倘)(果|有|您)?(查無|沒有)/.test(t); })) return true;
        for (var i = 0; i < win.frames.length; i++) if (visit(win.frames[i])) return true;
      } catch (e) {}
      return false;
    })(window);
    """

    /// The page on screen is still bringing its contents.
    private static let pageLoading = """
    (function visit(win) {
      try {
        var doc = win.document, body = doc.body;
        if (!body || (doc.readyState && doc.readyState !== 'complete')) return true;
        if (!body.hasAttribute('data-smb-stale') && (body.innerText.match(/.+/g) || []).some(function(l){
          var t = l.split(/[^一-龥]+/).join(''); return t.length <= 20 && /(載入|讀取|查詢)中($|請)|(處理中|^)請稍[候等]$/.test(t); })) return true;
        for (var i = 0; i < win.frames.length; i++) if (visit(win.frames[i])) return true;
      } catch (e) {}
      return false;
    })(window);
    """

    private static let hostBusy = """
    (function visit(win) {
      try {
        var body = win.document.body;
        if (body && !body.hasAttribute('data-smb-old') && /主機忙/.test(body.innerText.split(/[^一-龥]+/).join(''))) return true;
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
        if card.started != nil, !cardDone, message.contains("查詢結果和查詢條件相符") {
            card.pageAlreadyShown()
            return completionHandler()
        }
        // The answer to a query, not something to ask the user about.
        if Automation.sync(Self.site), CardSync.saysNothing(message), !message.contains("登入") {
            if !cardDone, card.submitted || cardAsking {
                card.bankSaidEmpty()
                return completionHandler()
            }
            if queried != nil {
                saidEmpty = true
                return completionHandler()
            }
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
        guard !quiet, let top else {
            // Answered unseen: kept for a bug report, without any numbers in it.
            let text = message.replacingOccurrences(of: "[0-9]", with: "#", options: .regularExpression)
            AppLog.shared.write("華南網頁訊息（未顯示）：\(text.prefix(80))")
            return fallback()
        }
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        for (title, run) in actions { alert.addAction(UIAlertAction(title: title, style: .default) { _ in run() }) }
        top.present(alert, animated: true)
    }
}

extension BankLineState {
    /// For the log, which holds counts only.
    var logName: String {
        switch self {
        case .booked: return "已記帳"
        case .waiting: return "待匯入"
        case .recorded: return "帳本已有"
        case .discarded: return "封存"
        case .removed: return "撤回過"
        case .paired: return "由其他帳目代表"
        case .cardLine: return "刷卡另一列"
        case .awaitingCard: return "等刷卡紀錄"
        case .missing: return "未列入"
        }
    }
}

private struct BankWebView: UIViewRepresentable {
    let portal: BankPortal
    func makeUIView(context: Context) -> WKWebView { portal.webView() }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
