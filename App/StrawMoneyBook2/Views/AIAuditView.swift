import SwiftUI
import StrawCore

/// A `strawmb2://audit` link waiting to be shown, kept here because it may arrive before the tabs do.
@MainActor
final class AuditInbox: ObservableObject {
    static let shared = AuditInbox()
    @Published var link: Link?

    struct Link: Identifiable {
        let id = UUID()
        let text: String
    }
}

/// The last few exports, so that an answer can be matched back to its file.
enum AuditSessions {
    private static var url: URL {
        defaultLedgerFileURL().deletingLastPathComponent().appendingPathComponent("audit-sessions.json")
    }

    static func all() -> [AuditSession] {
        (try? JSONDecoder().decode([AuditSession].self, from: Data(contentsOf: url))) ?? []
    }

    static func add(_ session: AuditSession) throws {
        let list = Array((all().filter { $0.id != session.id } + [session]).suffix(10))
        try JSONEncoder().encode(list).write(to: url, options: [.atomic, .completeFileProtection])
    }
}

/// AI 查帳：匯出一個月的帳目與銀行紀錄給任何 AI，再把它給的連結帶回來確認。
struct AIAuditView: View {
    /// Opened from the balance reminder: starts on everything since the bank's start date.
    var sinceBank = false

    @EnvironmentObject private var store: BookStore
    @ObservedObject private var inbox = PendingInbox.shared
    @State private var month = ""
    @State private var shared: DataView.SharedFile?
    @State private var reply: AuditInbox.Link?
    @State private var message: String?
    @State private var confirmingUndo = false

    private struct Month: Identifiable {
        let id: String
        let range: DayRange
    }

    /// Budget periods that hold entries or bank lines, newest first.
    private var months: [Month] {
        var days = store.book.transactions.filter { $0.ledgerId == store.activeLedgerId }.map(\.dayKey)
        let own = Set(store.book.accounts(ledgerId: store.activeLedgerId).map(\.id))
        days += inbox.items.bank.filter { own.contains($0.accountId) }.map(\.row.dayKey)
        days += BankStore.shared.records.lines.filter { own.contains($0.accountId) }.map(\.row.dayKey)
        var found: [String: DayRange] = [:]
        for day in Set(days).compactMap(CivilDate.init(dayKey:)) {
            let period = store.budgetPeriod(containing: day)
            found[period.key] = period.range
        }
        var out = found.map { Month(id: $0.key, range: $0.value) }.sorted { $0.range.start > $1.range.start }
        // Everything from the day the bank sync starts at, up to today.
        if let floor = BankPortal.floorDay.flatMap(CivilDate.init(dayKey:)), floor <= store.today {
            out.append(Month(id: Self.sinceId, range: DayRange(start: floor, end: store.today)))
        }
        return out
    }

    private static let sinceId = "since-bank"

    private var selected: Month? {
        months.first { $0.id == month }
            ?? (sinceBank ? months.first { $0.id == Self.sinceId } : nil)
            ?? months.first { $0.range.contains(store.today.description) } ?? months.first
    }

    var body: some View {
        ThemedForm {
            Section {
                if let selected {
                    Picker(T("月帳"), selection: Binding(get: { selected.id }, set: { month = $0 })) {
                        ForEach(months) {
                            Text(($0.id == Self.sinceId ? T("銀行起始日起") + " " : "")
                                 + "\($0.range.start.description) ～ \($0.range.end.description)").tag($0.id)
                        }
                    }
                    Button(T("產生查帳檔並分享")) { export(selected.range) }
                    if !covered(selected.range) {
                        Text(T("銀行明細沒有完整涵蓋這段期間。請先把起始日期選到期間開頭並同步一次。"))
                            .themeColor(\.danger)
                    }
                } else {
                    Text(T("還沒有可以查的帳目")).themeColor(\.muted)
                }
            } header: {
                Text(T("1. 分享給 AI"))
            } footer: {
                Text(T("檔案包含該期間帳目、帳戶與分類名稱、銀行明細與餘額。長串號碼會遮掉，但備註與金額會原樣交給你選的 AI 服務。"))
            }
            Section {
                Button(T("貼上 AI 回覆的連結")) {
                    if let text = UIPasteboard.general.string, !text.isEmpty {
                        reply = AuditInbox.Link(text: text)
                    } else {
                        message = T("剪貼簿沒有文字")
                    }
                }
            } header: {
                Text(T("2. 匯入修正"))
            } footer: {
                Text(T("複製 AI 給的連結或整段回覆，回到這裡貼上；連結可以點的話直接點也行。套用前會先讓你確認。"))
            }
            if store.canUndoAudit {
                Section {
                    Button(T("復原上次 AI 查帳"), role: .destructive) { confirmingUndo = true }
                        .confirmationDialog(T("整本帳回到套用查帳前？之後所有帳本新增或修改的資料會消失，iCloud 帳本同步會關閉。"),
                                            isPresented: $confirmingUndo, titleVisibility: .visible) {
                            Button(T("復原"), role: .destructive) {
                                if !store.undoAudit() { message = store.takeError() }
                            }
                        }
                }
            }
        }
        .logged("AI 查帳")
        .navigationTitle(T("AI 查帳"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $shared) { ShareSheet(url: $0.url) }
        .background(EmptyView().sheet(item: $reply) { AuditReviewView(link: $0.text) })
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button(T("好"), role: .cancel) {}
        }
    }

    private func covered(_ range: DayRange) -> Bool {
        let own = Set(store.book.accounts(ledgerId: store.activeLedgerId).map(\.id))
        return BankStore.shared.records.covers(range, accountIds: own, mapping: BankPortal.savedMapping,
                                               today: store.today)
    }

    private func export(_ range: DayRange) {
        do {
            let export = try store.book.auditExport(ledgerId: store.activeLedgerId, range: range,
                                                    pending: inbox.items, today: store.today,
                                                    bankRecords: BankStore.shared.records,
                                                    since: BankPortal.floorDay ?? "")
            try AuditSessions.add(export.session)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("StrawMB-audit-\(range.start.description).txt")
            try Data(export.text.utf8).write(to: url, options: .atomic)
            shared = DataView.SharedFile(url: url)
        } catch {
            message = T("匯出失敗：\(L(error.localizedDescription))")
        }
    }
}

/// Every change the AI asked for, to be ticked before anything is written.
struct AuditReviewView: View {
    let link: String
    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var plan: AuditPlan?
    @State private var picked: Set<Int> = []
    @State private var failure: String?

    var body: some View {
        NavigationView {
            ThemedList {
                if let failure { Text(failure).themeColor(\.danger) }
                if let plan {
                    Section {
                        ForEach(plan.changes) { row($0) }
                    } header: {
                        Text("\(ledgerName(plan))　\(plan.session.start) ～ \(plan.session.end)")
                    } footer: {
                        Text(T("刪除和疑似重複的項目預設不勾，確認後再自己勾選。"))
                    }
                    let balances = balanceChanges(plan)
                    if !balances.isEmpty {
                        Section(T("帳戶餘額變化")) { ForEach(balances, id: \.self) { Text($0) } }
                    }
                }
            }
            .navigationTitle(T("確認查帳修正"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(T("套用（\(picked.count)）")) { apply() }.disabled(picked.isEmpty)
                }
            }
        }
        .navigationViewStyle(.stack)
        .onAppear(perform: load)
    }

    private func load() {
        guard plan == nil, failure == nil else { return }
        guard let reply = LedgerBook.auditReply(link) else {
            failure = T("找不到查帳結果，請複製 AI 給的整個連結或整段回覆。")
            return
        }
        guard let session = AuditSessions.all().first(where: { $0.id == reply["audit"] as? String }),
              store.book.ledgers.contains(where: { $0.id == session.ledgerId }) else {
            failure = T("找不到這次查帳的紀錄。請在產生查帳檔的這支手機上匯入，或重新產生查帳檔。")
            return
        }
        do {
            let checked = try store.book.auditPlan(reply, session: session, today: store.today)
            picked = Set(checked.changes.filter(\.preselected).map(\.id))
            plan = checked
        } catch {
            failure = L(error.localizedDescription)
        }
    }

    private func ledgerName(_ plan: AuditPlan) -> String {
        store.book.ledgers.first { $0.id == plan.session.ledgerId }?.name ?? ""
    }

    private func balanceChanges(_ plan: AuditPlan) -> [String] {
        var after = store.book
        guard (try? after.applyAudit(plan, picked: picked, today: store.today)) != nil else { return [] }
        return store.book.accounts(ledgerId: plan.session.ledgerId).compactMap { account in
            guard let old = store.book.balance(accountId: account.id), let new = after.balance(accountId: account.id),
                  old != new else { return nil }
            return "\(account.name)：\(MoneyFormat.text(old)) → \(MoneyFormat.text(new))"
        }
    }

    private func describe(_ tx: StrawCore.Transaction) -> String {
        let what = tx.kind == .transfer ? T("轉帳")
            : tx.categoryId.isEmpty ? T("未分類") : store.name(ofCategory: tx.categoryId)
        return "\(tx.dayKey)　\(what)　\(MoneyFormat.text(tx.amountMinor))\n"
            + "\(store.accountLabel(of: tx))" + (tx.note.isEmpty ? "" : "　\(tx.note)")
    }

    private func row(_ change: AuditChange) -> some View {
        let title: String
        switch change.kind {
        case .add: title = T("新增")
        case .edit: title = T("修改")
        case .delete: title = T("刪除")
        }
        return HStack(alignment: .top, spacing: 10) {
            SelectMark(on: picked.contains(change.id))
                .opacity(change.problem == nil ? 1 : 0.3)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                    .themeColor(change.kind == .delete ? \.danger : \.ok)
                if let before = change.before {
                    Text(describe(before)).strikethrough(change.kind == .delete || change.after != nil)
                        .themeColor(\.muted)
                }
                if let after = change.after { Text(describe(after)) }
                if !change.reason.isEmpty { Text(change.reason).themeColor(\.muted) }
                if change.group != nil { Text(T("與其他項目相關，會一起勾選")).themeColor(\.muted) }
                if change.possibleDuplicate { Text(T("帳本裡有同日同金額的帳目")).themeColor(\.danger) }
                if let problem = change.problem { Text(T("無法套用：\(L(problem))")).themeColor(\.danger) }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard change.problem == nil else { return }
            // Related changes are ticked and unticked together.
            let ids = change.group.map { group in plan?.changes.filter { $0.group == group }.map(\.id) ?? [] } ?? [change.id]
            if picked.contains(change.id) { picked.subtract(ids) } else { picked.formUnion(ids) }
        }
    }

    private func apply() {
        guard let plan else { return }
        if store.applyAudit(plan, picked: picked) {
            dismiss()
            store.notice = T("已套用 AI 查帳修正")
        } else {
            failure = store.takeError()
        }
    }
}
