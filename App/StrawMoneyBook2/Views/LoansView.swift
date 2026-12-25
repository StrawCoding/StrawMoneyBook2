import SwiftUI
import StrawCore

/// 借貸清單，依 SMB `LoanListPage.vue`：借出／借入、應收應付、進行中／已結束、按對象。
struct LoansView: View {
    var initialLend = true

    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var isLend = true
    @State private var finished = false
    @State private var adding = false
    @State private var loaded = false

    var body: some View {
        let totals = store.book.loanTotals(ledgerId: store.activeLedgerId)
        let shown = store.loans.filter { $0.isLend == isLend && ($0.status == .settled) == finished }
        var names: [String] = []
        for loan in shown where !names.contains(loan.counterparty) { names.append(loan.counterparty) }

        return NavigationView {
            List {
                Section(T("概覽")) {
                    line(T("應收"), totals.receivable)
                    line(T("應付"), totals.payable)
                }
                Section {
                    Picker(T("方向"), selection: $isLend) {
                        Text(T("借出")).tag(true)
                        Text(T("借入")).tag(false)
                    }
                    .pickerStyle(.segmented)
                    Picker(T("狀態"), selection: $finished) {
                        Text(T("進行中")).tag(false)
                        Text(T("已結束")).tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    if names.isEmpty {
                        Text(finished ? T("目前沒有已結束借貸") : T("目前沒有進行中借貸")).foregroundColor(.secondary)
                    }
                    ForEach(names, id: \.self) { name in
                        let mine = shown.filter { $0.counterparty == name }
                        NavigationLink(destination: CounterpartyView(name: name, isLend: isLend)) {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(name)
                                    Text(T("\(mine.count) 筆")).font(.caption).foregroundColor(.secondary)
                                }
                                Spacer()
                                Text(MoneyFormat.text(mine.reduce(0) { $0 + $1.remainingMinor })).monospacedDigit()
                            }
                        }
                    }
                }
            }
            .navigationTitle(T("借貸清單"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("關閉")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel(T("新增借貸"))
                }
            }
            .sheet(isPresented: $adding) { LoanForm(isLend: isLend, name: "") }
            .onAppear {
                if !loaded { isLend = initialLend; loaded = true }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func line(_ title: String, _ minor: MinorAmount) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(MoneyFormat.text(minor)).monospacedDigit()
        }
    }
}

/// 借貸對象（SMB `LoanCounterpartyDetailPage.vue`）。
struct CounterpartyView: View {
    let name: String
    let isLend: Bool

    @EnvironmentObject private var store: BookStore
    @State private var adding = false
    @State private var batching = false

    var body: some View {
        let mine = store.loans.filter { $0.counterparty == name && $0.isLend == isLend }
        let open = mine.filter { $0.status != .settled }
        let remaining = open.reduce(0) { $0 + $1.remainingMinor }
        List {
            Section {
                HStack {
                    Text(isLend ? T("該人欠你") : T("你欠該人"))
                    Spacer()
                    Text(MoneyFormat.text(remaining)).monospacedDigit()
                }
                if remaining > 0 {
                    Button(isLend ? T("批量收回") : T("批量歸還")) { batching = true }
                }
            }
            if !open.isEmpty { Section(T("進行中")) { ForEach(open) { row($0) } } }
            let done = mine.filter { $0.status == .settled }
            if !done.isEmpty { Section(T("已結束")) { ForEach(done) { row($0) } } }
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel(T("新增借貸"))
        }
        .sheet(isPresented: $adding) { LoanForm(isLend: isLend, name: name) }
        .sheet(isPresented: $batching) { BatchRepayForm(name: name, isLend: isLend, remaining: remaining) }
    }

    private func row(_ loan: Loan) -> some View {
        NavigationLink(destination: LoanDetailView(loanId: loan.id)) {
            HStack {
                VStack(alignment: .leading) {
                    Text(loan.dayKey)
                    Text(store.name(ofAccount: loan.accountId) + (loan.dueDay.map { T(" · 到期 \($0)") } ?? ""))
                        .font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Text(MoneyFormat.text(loan.principalMinor))
                    Text(loan.status == .settled ? T("已結清") : T("剩餘 \(MoneyFormat.text(loan.remainingMinor))"))
                        .font(.caption).foregroundColor(.secondary)
                }
            }
        }
    }
}

/// 借貸明細（SMB `LoanDetailPage.vue`）。
struct LoanDetailView: View {
    let loanId: String

    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var repaying = false
    @State private var editing = false
    @State private var confirming = false
    @State private var correcting: LoanPayment?

    var body: some View {
        if let loan = store.loans.first(where: { $0.id == loanId }) {
            List {
                Section {
                    info(loan.isLend ? T("借出（應收）") : T("借入（應付）"), loan.counterparty)
                    info(T("本金"), MoneyFormat.text(loan.principalMinor))
                    if loan.presetInterest > 0 { info(T("預設利息"), MoneyFormat.text(loan.presetInterest)) }
                    info(T("入帳帳戶"), store.name(ofAccount: loan.accountId))
                    info(T("開始日期"), loan.dayKey)
                    if let due = loan.dueDay { info(T("到期日"), due) }
                    info(T("已還本金 / 利息"),
                         "\(MoneyFormat.text(loan.paidPrincipalMinor)) / \(MoneyFormat.text(loan.paidInterestMinor))")
                    info(T("剩餘"), MoneyFormat.text(loan.remainingMinor))
                    if loan.voided == true { info(T("狀態"), T("已作廢")) }
                    if !loan.note.isEmpty { info(T("備註"), loan.note) }
                }
                Section(loan.isLend ? T("收回紀錄（點選修改、左滑刪除）") : T("歸還紀錄（點選修改、左滑刪除）")) {
                    if loan.payments.isEmpty { Text(T("無")).foregroundColor(.secondary) }
                    ForEach(loan.payments) { p in
                        Button { correcting = p } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(p.dayKey).foregroundColor(.primary)
                                Text(store.name(ofAccount: p.accountId)
                                     + (p.interestMinor > 0 ? T(" · 利息 \(MoneyFormat.text(p.interestMinor))") : ""))
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            Text(MoneyFormat.text(p.amountMinor)).foregroundColor(.primary)
                        }
                        }
                    }
                    .onDelete { offsets in
                        for id in offsets.map({ loan.payments[$0].id }) {
                            store.run { try $0.deleteLoanPayment(loanId: loanId, paymentId: id) }
                        }
                    }
                }
                Section {
                    if loan.voided == true {
                        Button(T("復原作廢")) { store.run { try $0.setLoanVoided(id: loanId, voided: false) } }
                    } else {
                    if loan.status != .settled {
                        Button(loan.isLend ? T("收回") : T("歸還")) { repaying = true }
                        Button(T("完成借貸")) { store.run { try $0.setLoanClosed(id: loanId, closed: true) } }
                    } else if loan.closed == true {
                        Button(T("恢復借貸")) { store.run { try $0.setLoanClosed(id: loanId, closed: false) } }
                    }
                    Button(T("變更本金／入帳帳戶／到期日")) { editing = true }
                        Button(T("作廢借貸")) { store.run { try $0.setLoanVoided(id: loanId, voided: true) } }
                    }
                    Button(T("刪除借貸"), role: .destructive) { confirming = true }
                }
            }
            .navigationTitle(T("借貸明細"))
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $repaying) { RepayForm(loan: loan) }
            .sheet(item: $correcting) { LoanPaymentForm(loanId: loanId, payment: $0) }
            .sheet(isPresented: $editing) { LoanEditForm(loan: loan) }
            .confirmationDialog(T("刪除這筆借貸？相關的金流紀錄會一併刪除。"), isPresented: $confirming,
                                titleVisibility: .visible) {
                Button(T("刪除"), role: .destructive) {
                    if store.run({ $0.deleteLoan(id: loanId) }) { dismiss() }
                }
            }
        } else {
            Text(T("找不到借貸資料")).foregroundColor(.secondary)
        }
    }

    private func info(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundColor(.secondary)
            Spacer()
            Text(value)
        }
    }
}

struct AccountPicker: View {
    let title: String
    @Binding var selection: String
    @EnvironmentObject private var store: BookStore

    var body: some View {
        GroupedPicker(title: title, selection: $selection, groups: accountGroups(store.activeAccounts))
    }
}

/// Shared frame for the small input forms.
struct SheetForm<Content: View>: View {
    let title: String
    /// Returns an error message, or nil when saved.
    let save: () -> String?
    let content: Content

    @Environment(\.dismiss) private var dismiss
    @State private var formError: String?

    init(title: String, save: @escaping () -> String?, @ViewBuilder content: () -> Content) {
        self.title = title
        self.save = save
        self.content = content()
    }

    var body: some View {
        NavigationView {
            Form {
                content
                if let formError { Text(formError).foregroundColor(.red) }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(T("儲存")) {
                        if let message = save() { formError = message } else { dismiss() }
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}

extension BookStore {
    /// Turns a command result into the form's error message.
    func formResult(_ ok: Bool) -> String? {
        guard !ok else { return nil }
        defer { clearError() }
        return lastError ?? T("儲存失敗")
    }
}

struct LoanForm: View {
    let isLend: Bool
    let name: String

    @EnvironmentObject private var store: BookStore
    @State private var lend = true
    @State private var person = ""
    @State private var amount = ""
    @State private var interest = ""
    @State private var accountId = ""
    @State private var date = Date()
    @State private var hasDue = false
    @State private var due = Date()
    @State private var note = ""
    @State private var loaded = false

    var body: some View {
        SheetForm(title: T("新增借貸"), save: save) {
            Picker(T("借貸方向"), selection: $lend) {
                Text(T("借出")).tag(true)
                Text(T("借入")).tag(false)
            }
            .pickerStyle(.segmented)
            TextField(T("對象名稱"), text: $person)
            TextField(T("本金（元）"), text: $amount).keyboardType(.decimalPad)
            TextField(T("預設利息（元，可選）"), text: $interest).keyboardType(.decimalPad)
            AccountPicker(title: T("入帳帳戶"), selection: $accountId)
            DatePicker(T("開始日期"), selection: $date, displayedComponents: .date)
            Toggle(T("到期日"), isOn: $hasDue)
            if hasDue { DatePicker(T("到期日（可選）"), selection: $due, displayedComponents: .date) }
            TextField(T("備註"), text: $note)
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            lend = isLend
            person = name
        }
    }

    private func save() -> String? {
        guard let value = positiveMinor(amount) else { return T("請輸入大於 0 的本金") }
        guard let extra = interest.isEmpty ? 0 : positiveMinor(interest) else { return T("利息格式錯誤") }
        guard !accountId.isEmpty else { return T("請選擇帳戶") }
        let ledgerId = store.activeLedgerId
        return store.formResult(store.run {
            try $0.addLoan(ledgerId: ledgerId, counterparty: person, isLend: lend, principalMinor: value,
                           presetInterestMinor: extra, dayKey: DayKeys.key(for: date),
                           dueDay: hasDue ? DayKeys.key(for: due) : nil, accountId: accountId, note: note)
        })
    }
}

struct RepayForm: View {
    let loan: Loan

    @EnvironmentObject private var store: BookStore
    @State private var amount = ""
    @State private var accountId = ""
    @State private var date = Date()

    var body: some View {
        SheetForm(title: loan.isLend ? T("收回") : T("歸還"), save: save) {
            TextField(T("金額（剩餘 \(MoneyFormat.text(loan.remainingMinor))）"), text: $amount).keyboardType(.decimalPad)
            if let value = positiveMinor(amount), value > loan.principalRemainingMinor {
                Text(T("超過剩餘本金的 \(MoneyFormat.text(value - loan.principalRemainingMinor)) 將計為利息"))
                    .font(.footnote).foregroundColor(.secondary)
            }
            AccountPicker(title: T("帳戶"), selection: $accountId)
            DatePicker(T("日期"), selection: $date, displayedComponents: .date)
        }
        .onAppear { if accountId.isEmpty { accountId = loan.accountId } }
    }

    private func save() -> String? {
        guard let value = positiveMinor(amount) else { return T("請輸入大於 0 的金額") }
        guard !accountId.isEmpty else { return T("請選擇帳戶") }
        return store.formResult(store.run {
            try $0.repayLoan(loanId: loan.id, amountMinor: value, dayKey: DayKeys.key(for: date), accountId: accountId)
        })
    }
}

struct BatchRepayForm: View {
    let name: String
    let isLend: Bool
    let remaining: MinorAmount

    @EnvironmentObject private var store: BookStore
    @State private var amount = ""
    @State private var accountId = ""
    @State private var date = Date()

    var body: some View {
        SheetForm(title: isLend ? T("批量收回") : T("批量歸還"), save: {
            guard let value = positiveMinor(amount) else { return T("請輸入大於 0 的金額") }
            guard !accountId.isEmpty else { return T("請選擇帳戶") }
            let ledgerId = store.activeLedgerId
            return store.formResult(store.run {
                try $0.repayLoans(ledgerId: ledgerId, counterparty: name, isLend: isLend, amountMinor: value,
                                  dayKey: DayKeys.key(for: date), accountId: accountId)
            })
        }) {
            TextField(T("金額（最多 \(MoneyFormat.text(remaining))）"), text: $amount).keyboardType(.decimalPad)
            Text(T("由較早的借貸先抵扣")).font(.footnote).foregroundColor(.secondary)
            AccountPicker(title: T("帳戶"), selection: $accountId)
            DatePicker(T("日期"), selection: $date, displayedComponents: .date)
        }
    }
}

struct LoanEditForm: View {
    let loan: Loan

    @EnvironmentObject private var store: BookStore
    @State private var amount = ""
    @State private var accountId = ""
    @State private var hasDue = false
    @State private var due = Date()
    @State private var loaded = false

    var body: some View {
        SheetForm(title: T("變更借貸"), save: {
            guard let value = positiveMinor(amount) else { return T("請輸入大於 0 的本金") }
            return store.formResult(store.run {
                try $0.updateLoan(id: loan.id, principalMinor: value, accountId: accountId,
                                  dueDay: hasDue ? DayKeys.key(for: due) : nil)
            })
        }) {
            TextField(T("本金（元）"), text: $amount).keyboardType(.decimalPad)
            AccountPicker(title: T("入帳帳戶"), selection: $accountId)
            Toggle(T("到期日"), isOn: $hasDue)
            if hasDue { DatePicker(T("到期日"), selection: $due, displayedComponents: .date) }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            amount = editableAmount(loan.principalMinor)
            accountId = loan.accountId
            if let day = loan.dueDay, let date = DayKeys.date(dayKey: day, time: nil) { hasDue = true; due = date }
        }
    }
}

/// 修改一筆收回／歸還紀錄。
struct LoanPaymentForm: View {
    let loanId: String
    let payment: LoanPayment

    @EnvironmentObject private var store: BookStore
    @State private var amount = ""
    @State private var accountId = ""
    @State private var date = Date()

    var body: some View {
        SheetForm(title: T("修改紀錄"), save: {
            guard let value = positiveMinor(amount) else { return T("金額格式錯誤") }
            return store.formResult(store.run {
                try $0.updateLoanPayment(loanId: loanId, paymentId: payment.id, amountMinor: value,
                                         dayKey: DayKeys.key(for: date), accountId: accountId)
            })
        }) {
            TextField(T("金額"), text: $amount).keyboardType(.decimalPad)
            AccountPicker(title: T("帳戶"), selection: $accountId)
            DatePicker(T("日期"), selection: $date, displayedComponents: .date)
        }
        .onAppear {
            amount = editableAmount(payment.amountMinor)
            accountId = payment.accountId
            date = DayKeys.date(dayKey: payment.dayKey, time: nil) ?? Date()
        }
    }
}
