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
            Form {
                Section {
                    TextEditor(text: $text).frame(minHeight: 110)
                    Button("辨識") {
                        guard store.membership.useAI(today: store.today.description) else {
                            message = MembershipFeature.aiBookkeeping.limitMessage + "。可到「設定 → 會員權益」升級。"
                            return
                        }
                        drafts = store.book.parseEntries(text, ledgerId: store.activeLedgerId, today: store.today)
                        message = drafts.isEmpty ? "沒有辨識到金額" : nil
                    }
                } header: {
                    Text("輸入內容")
                } footer: {
                    Text("例：昨天午餐120 現金。一行一筆。在本機依規則辨識，內容不會傳出手機。")
                }
                if !drafts.isEmpty {
                    Section("辨識結果（左滑移除）") {
                        ForEach(drafts) { draft in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    if draft.kind == .transfer {
                                        Text(title(draft))
                                    } else {
                                        Label { Text(title(draft)) } icon: { CategoryIcon(icon: store.icon(ofCategory: draft.categoryId)) }
                                    }
                                    Spacer()
                                    Text(MoneyFormat.text(draft.amountMinor))
                                }
                                Text("\(draft.dayKey) · \(store.name(ofAccount: draft.accountId))")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                        }
                        .onDelete { drafts.remove(atOffsets: $0) }
                        Button("建立 \(drafts.count) 筆", action: create)
                    }
                }
                if let message { Text(message).foregroundColor(.secondary) }
            }
            .navigationTitle("AI 記帳")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("關閉") { dismiss() } } }
        }
        .navigationViewStyle(.stack)
    }

    private func title(_ draft: TextDraft) -> String {
        switch draft.kind {
        case .transfer: return "轉帳 → \(store.name(ofAccount: draft.peerAccountId ?? ""))"
        case .income: return "收入 · \(store.name(ofCategory: draft.categoryId))"
        default: return "支出 · \(store.name(ofCategory: draft.categoryId))"
        }
    }

    private func create() {
        var left: [TextDraft] = []
        for draft in drafts {
            let ok = store.saveTransaction(
                id: nil, kind: draft.kind, accountId: draft.accountId, peerAccountId: draft.peerAccountId,
                categoryId: draft.categoryId, amountMajor: Double(draft.amountMinor) / 100, dayKey: draft.dayKey,
                extras: TransactionExtras(note: draft.note))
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
