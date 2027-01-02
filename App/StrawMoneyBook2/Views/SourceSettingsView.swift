import SwiftUI
import StrawCore

/// One website with a saved login: a bank, the invoice platform or a stored-value card.
struct SourceSite: Identifiable {
    /// The name its login and its switches are kept under.
    let id: String
    let name: String
    /// Label and whether it is secret, in the order saved.
    let fields: [(String, Bool)]
    /// Positions that may be left empty.
    var optional: Set<Int> = []
    /// Can be read without the user.
    var syncs = true
    /// Address of a bank the user added, where its icon is taken from.
    var address: String?

    static var bankFields: [(String, Bool)] {
        [(T("身分證字號"), true), (T("使用者代號"), false), (T("網路密碼"), true)]
    }

    static var bank: SourceSite { SourceSite(id: BankPortal.site, name: T("華南銀行"), fields: bankFields) }
    static var invoice: SourceSite {
        SourceSite(id: InvoicePortal.site, name: T("電子發票"), fields: [(T("手機號碼"), false), (T("驗證碼（載具密碼）"), true)])
    }
    static func card(_ card: TransitCard) -> SourceSite {
        // iPASS: the site's query button is for the user to press.
        SourceSite(id: card.rawValue, name: card.name, fields: card.fields, optional: card.optionalFields, syncs: card != .ipass)
    }
    static func custom(_ bank: CustomBank) -> SourceSite {
        SourceSite(id: "bank-" + bank.id, name: bank.name, fields: bankFields, syncs: false, address: bank.url)
    }
}

/// The site's own logo.
struct SourceLogo: View {
    let site: SourceSite

    private var icon: URL? {
        guard let address = site.address, let host = URLComponents(string: address)?.host else { return nil }
        return URL(string: "https://\(host)/favicon.ico")
    }

    var body: some View {
        Group {
            if let data = SourceLogos.data[site.id], let image = CategoryIcon.image("img:" + data) {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                AsyncImage(url: icon) { image in
                    image.resizable().scaledToFit().padding(3)
                } placeholder: {
                    Image(uiImage: FA.image("fa-building-columns")).foregroundColor(.accentColor)
                }
            }
        }
        .frame(width: 28, height: 28)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityHidden(true)
    }
}

struct SourceLabel: View {
    let site: SourceSite

    var body: some View {
        Label { Text(site.name) } icon: { SourceLogo(site: site) }
    }
}

/// Everything about one saved account on one page: its login, what it does by itself and its details.
struct SourceSettingsView: View {
    let site: SourceSite
    /// Shown by itself, with a button to close it.
    var sheet = false

    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var values: [String]
    @State private var saved: Bool
    @State private var message: String?
    @AppStorage private var login: Bool
    @AppStorage private var sync: Bool
    @AppStorage private var write: Bool
    @AppStorage private var hours: Int

    init(site: SourceSite, sheet: Bool = false) {
        (self.site, self.sheet) = (site, sheet)
        _values = State(initialValue: site.fields.map { _ in "" })
        _saved = State(initialValue: LoginVault.has(site.id))
        // Until set here, each follows what was chosen when one switch was for all.
        _login = AppStorage(wrappedValue: Automation.login(site.id), Automation.key(Automation.loginKey, site.id))
        _sync = AppStorage(wrappedValue: Automation.sync(site.id), Automation.key(Automation.syncKey, site.id))
        _write = AppStorage(wrappedValue: Automation.write(site.id), Automation.key(Automation.writeKey, site.id))
        _hours = AppStorage(wrappedValue: Automation.hours(site.id), Automation.key(Automation.hoursKey, site.id))
    }

    private var typed: Bool { values.contains { !$0.isEmpty } }
    private var complete: Bool { typed && !values.indices.contains { values[$0].isEmpty && !site.optional.contains($0) } }

    var body: some View {
        ThemedForm {
            Section {
                HStack {
                    SourceLabel(site: site)
                    Spacer()
                    Text(saved ? T("已儲存") : T("未設定")).themeColor(\.muted)
                }
                Group {
                    ForEach(site.fields.indices, id: \.self) { index in
                        if site.fields[index].1 {
                            SecureField(site.fields[index].0, text: $values[index])
                        } else {
                            TextField(site.fields[index].0, text: $values[index])
                        }
                    }
                }
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                Button(saved ? T("更新帳密") : T("儲存帳密")) { _ = save() }.disabled(!complete)
                if saved {
                    Button(T("刪除已儲存的帳密"), role: .destructive) {
                        LoginVault.delete(site.id)
                        (saved, message) = (false, nil)
                    }
                }
                if let message { Text(message).themeColor(\.danger) }
            } header: {
                Text(T("帳號密碼"))
            } footer: {
                Text((saved ? T("更新時請重新填寫所有欄位。") + "\n" : "") + T("只存在這支手機的鑰匙圈，不進備份與同步。"))
            }
            Section {
                Toggle(T("自動登入"), isOn: $login)
                if site.syncs {
                    Toggle(T("自動同步"), isOn: $sync)
                    if sync {
                        Picker(T("同步頻率"), selection: $hours) {
                            Text(T("每 8 小時一次")).tag(8)
                            Text(T("每次開啟 App")).tag(0)
                        }
                    }
                    Toggle(T("自動寫入"), isOn: $write)
                }
            } header: {
                Text(T("自動化"))
            } footer: {
                Text(site.syncs ? T("開啟 App 時自動同步，需要同時開啟自動登入。") : T("這個來源要由您開啟頁面查詢，不會自動同步。"))
            }
            details
        }
        .navigationTitle(site.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                if typed { Button(T("取消")) { dismiss() } }
            }
            ToolbarItem(placement: .confirmationAction) {
                if typed {
                    Button(T("儲存")) {
                        if !complete { message = T("請填寫所有欄位") } else if save(), sheet { dismiss() }
                    }
                } else if sheet {
                    Button(T("完成")) { dismiss() }
                }
            }
        }
        // A login typed but not saved is only left behind on purpose.
        .navigationBarBackButtonHidden(typed)
        .interactiveDismissDisabled(typed)
    }

    private func save() -> Bool {
        guard LoginVault.save(values, site: site.id) else {
            message = T("儲存失敗")
            return false
        }
        values = site.fields.map { _ in "" }
        (saved, message) = (true, nil)
        return true
    }

    @ViewBuilder
    private var details: some View {
        if site.id == BankPortal.site {
            CardRangeRows()
            Section { Button(T("重新開啟餘額不符提醒")) { BankStore.shared.change { $0.unmuteAll() } } }
        } else if site.id == InvoicePortal.site {
            if write { InvoiceAccountRow() }
        } else if let card = TransitCard(rawValue: site.id) {
            CardAccountRows(card: card)
        }
    }
}

struct SourceSettingsSheet: View {
    let site: SourceSite

    var body: some View {
        NavigationView { SourceSettingsView(site: site, sheet: true) }.navigationViewStyle(.stack)
    }
}

/// Which periods of the debit card statement a sync asks for (the page's 期別 box).
private struct CardRangeRows: View {
    @State private var picked = BankPortal.cardRanges

    var body: some View {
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
        } header: {
            Text(T("刷卡查詢期別"))
        } footer: {
            Text(T("查詢簽帳金融卡帳單，不含信用卡。至少選一個。") + "\n"
                + T("每月 2 號起是新的一期：換期後第一次同步會自動加查「未入帳」與「本期」。"))
        }
    }
}

private struct InvoiceAccountRow: View {
    @EnvironmentObject private var store: BookStore
    @AppStorage("einvoice.account") private var account = ""

    var body: some View {
        Section {
            GroupedPicker(title: T("自動寫入帳戶"), selection: $account,
                          groups: accountGroups(store.activeAccounts.filter { $0.currencyCode == LedgerBook.baseCurrency }))
        } footer: {
            Text(T("選定帳戶後，新發票才會自動寫入。"))
        }
    }
}

private struct CardAccountRows: View {
    @EnvironmentObject private var store: BookStore
    @AppStorage private var account: String
    @AppStorage private var topUp: String
    private let syncs: Bool

    init(card: TransitCard) {
        _account = AppStorage(wrappedValue: "", card.accountKey)
        _topUp = AppStorage(wrappedValue: "", card.topUpKey)
        syncs = card != .ipass
    }

    var body: some View {
        Section {
            AccountPicker(title: T("匯入到"), selection: $account)
            GroupedPicker(title: T("加值扣款帳戶"), selection: $topUp, groups: accountGroups(store.activeAccounts),
                          emptyLabel: T("不匯入加值"))
        } footer: {
            if syncs { Text(T("選定匯入帳戶後才會自動同步。")) }
        }
    }
}
