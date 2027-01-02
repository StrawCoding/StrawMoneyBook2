import SwiftUI
import StrawCore

/// AI 記帳（本機規則版）：輸入文字、檢查辨識結果、確認後建立。
struct TextEntryView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var drafts: [TextDraft] = []
    @State private var message: String?

    var body: some View {
        NavigationView {
            ThemedForm {
                Section {
                    TextEditor(text: $text).frame(minHeight: 110)
                    Button(T("辨識")) {
                        guard store.membership.canUseAI(today: store.today.description) else {
                            message = L(MembershipFeature.aiBookkeeping.limitMessage) + T("。可到「設定 → 會員權益」升級。")
                            return
                        }
                        drafts = store.book.parseEntries(text, ledgerId: store.activeLedgerId, today: store.today)
                        if !drafts.isEmpty { store.membership.countAI(today: store.today.description) }
                        message = drafts.isEmpty ? T("沒有辨識到金額") : nil
                    }
                } header: {
                    Text(T("輸入內容"))
                } footer: {
                    Text(T("例：昨天午餐120 現金。一行一筆。在本機依規則辨識，內容不會傳出手機。"))
                }
                if !drafts.isEmpty {
                    Section(T("辨識結果（左滑移除）")) {
                        ForEach(drafts) { draft in
                            VStack(alignment: .leading, spacing: 2) {
                                EntryRow(icon: draft.kind == .transfer ? "arrow.left.arrow.right"
                                            : store.icon(ofCategory: draft.categoryId),
                                         title: title(draft),
                                         detail: "\(draft.dayKey) · \(store.name(ofAccount: draft.accountId))",
                                         amount: MoneyFormat.text(draft.amountMinor),
                                         tone: draft.kind == .transfer ? \.muted : draft.kind == .expense ? \.danger : \.ok)
                                if draft.kind == .expense { Toggle(T("可報銷"), isOn: reimbursable(draft.id)) }
                            }
                        }
                        .onDelete { drafts.remove(atOffsets: $0) }
                        Button(T("建立 \(drafts.count) 筆"), action: create)
                    }
                }
                if let message { Text(message).themeColor(\.muted) }
            }
            .onAppear {
                text = "昨天晚餐 250 薪轉戶\n早上買咖啡 65\n搭公車 30 錢包\n電影票 330 信用卡"
                drafts = store.book.parseEntries(text, ledgerId: store.activeLedgerId, today: store.today)
            }
            .navigationTitle(T("AI 記帳"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(T("關閉")) { dismiss() } } }
        }
        .navigationViewStyle(.stack)
    }

    /// As on the entry page: 可報銷 starts outside budget and statistics, off returns to the category's defaults.
    private func reimbursable(_ id: String) -> Binding<Bool> {
        Binding(get: { drafts.first { $0.id == id }?.isReimbursable ?? false }, set: { on in
            guard let i = drafts.firstIndex(where: { $0.id == id }) else { return }
            let profile = store.book.categories.first { $0.id == drafts[i].categoryId }?.profile
            drafts[i].isReimbursable = on
            drafts[i].includeInBudget = !on && (profile?.defaultInBudget ?? true)
            drafts[i].includeInAnalysis = !on && (profile?.defaultInAnalysis ?? true)
        })
    }

    private func title(_ draft: TextDraft) -> String {
        switch draft.kind {
        case .transfer: return T("轉帳 → \(store.name(ofAccount: draft.peerAccountId ?? ""))")
        case .income: return T("收入 · \(store.name(ofCategory: draft.categoryId))")
        default: return T("支出 · \(store.name(ofCategory: draft.categoryId))")
        }
    }

    private func create() {
        var left: [TextDraft] = []
        for draft in drafts {
            let ok = store.saveTransaction(
                id: nil, kind: draft.kind, accountId: draft.accountId, peerAccountId: draft.peerAccountId,
                categoryId: draft.categoryId, amountMajor: Double(draft.amountMinor) / 100, dayKey: draft.dayKey,
                extras: TransactionExtras(note: draft.note, includeInBudget: draft.includeInBudget,
                                          includeInAnalysis: draft.includeInAnalysis,
                                          isReimbursable: draft.isReimbursable))
            if !ok { left.append(draft) }
        }
        drafts = left
        if left.isEmpty {
            // Everything saved: close and return to the home tab.
            dismiss()
            NotificationCenter.default.post(name: .goHome, object: nil)
        } else {
            message = store.takeError()
        }
    }
}

extension Notification.Name {
    static let goHome = Notification.Name("strawmb.goHome")
}
