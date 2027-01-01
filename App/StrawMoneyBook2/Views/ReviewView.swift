import SwiftUI
import StrawCore

struct ReviewBatch: Identifiable {
    let ids: [String]
    var id: String { ids.joined(separator: ",") }
}

/// 開啟 App 時：自動寫入但判斷不出分類的紀錄，請使用者看一眼。
struct ReviewView: View {
    let ids: [String]
    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: [String: String] = [:]
    @State private var reimbursable: [String: Bool] = [:]
    /// Ticked for removal; nothing happens before 確認.
    @State private var excluded: Set<String> = []
    /// Money coming in → the claim sheet it pays.
    @State private var claim: [String: String] = [:]
    @State private var editing: StrawCore.Transaction?
    @State private var editedId: String?
    @State private var message: String?

    private var entries: [StrawCore.Transaction] {
        let wanted = Set(ids)
        return store.book.transactions.filter { wanted.contains($0.id) }.sorted { $0.dayKey > $1.dayKey }
    }

    var body: some View {
        NavigationView {
            ThemedList {
                Section {
                    Text(T("這些明細已自動記帳，但判斷不出分類。可以修改或排除。")).themeColor(\.muted)
                }
                ForEach(entries) { entry in row(entry) }
                if let message { Text(message).themeColor(\.danger) }
            }
            .navigationTitle(T("確認自動記帳"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("稍後")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(T("確認"), action: confirm) }
            }
        }
        .navigationViewStyle(.stack)
        // What was changed there is what the row shows afterwards.
        .sheet(item: $editing, onDismiss: {
            if let editedId { (chosen[editedId], reimbursable[editedId]) = (nil, nil) }
        }) {
            EntryView(editing: $0).environmentObject(store)
        }
    }

    private func openClaims(for entry: StrawCore.Transaction) -> [ClaimSheet] {
        guard entry.kind == .income else { return [] }
        return (store.book.claims ?? []).filter {
            $0.ledgerId == entry.ledgerId && $0.paidDay == nil && $0.status != "rejected"
                && store.book.claimRemaining($0) >= entry.amountMinor
        }
    }

    @ViewBuilder private func row(_ entry: StrawCore.Transaction) -> some View {
        let kind: CategoryKind = entry.amountMinor < 0 ? .expense : .income
        let categoryId = chosen[entry.id] ?? preselected(entry)
        let out = excluded.contains(entry.id)
        let sheets = openClaims(for: entry)
        Section {
            EntryRow(icon: store.icon(ofCategory: categoryId),
                     title: entry.note.isEmpty ? store.name(ofAccount: entry.accountId) : entry.note,
                     detail: "\(entry.dayKey) \(store.name(ofAccount: entry.accountId))",
                     amount: MoneyFormat.text(entry.amountMinor, signed: true),
                     tone: out ? \.muted : entry.amountMinor < 0 ? \.danger : \.ok)
                .opacity(out ? 0.5 : 1)
            if !out {
                if !sheets.isEmpty {
                    Picker(T("請款單入帳"), selection: Binding(
                        get: { claim[entry.id] ?? "" }, set: { claim[entry.id] = $0 })) {
                        Text(T("不是請款")).tag("")
                        ForEach(sheets) { Text($0.title).tag($0.id) }
                    }
                }
                if (claim[entry.id] ?? "").isEmpty {
                    GroupedPicker(title: T("分類"), selection: Binding(
                        get: { categoryId }, set: { chosen[entry.id] = $0 }),
                                  groups: categoryGroups(store.book.categories.filter {
                                      $0.ledgerId == entry.ledgerId && $0.kind == kind && $0.archived != true
                                  }),
                                  emptyLabel: T("未分類"))
                    if entry.kind == .expense {
                        Toggle(T("可報銷"), isOn: Binding(
                            get: { reimbursable[entry.id] ?? (entry.isReimbursable == true) },
                            set: { reimbursable[entry.id] = $0 }))
                    }
                }
                Button(T("編輯")) { (editedId, editing) = (entry.id, entry) }
            }
            Button(out ? T("取消排除") : T("排除這筆")) {
                if out { excluded.remove(entry.id) } else { excluded.insert(entry.id) }
            }
            .themeColor(out ? \.text : \.danger)
        }
    }

    /// An invoice starts with the category of the last import by hand; nothing is stored until 確認.
    private func preselected(_ entry: StrawCore.Transaction) -> String {
        guard entry.categoryId.isEmpty, entry.id.hasPrefix("einvoice-"),
              let id = UserDefaults.standard.string(forKey: "einvoice.category"),
              store.book.categories.contains(where: {
                  $0.id == id && $0.ledgerId == entry.ledgerId && $0.kind == .expense && $0.archived != true
              }) else { return entry.categoryId }
        return id
    }

    private func confirm() {
        // Every row as it is shown, changed or not.
        let rows = entries.map { entry in
            (id: entry.id, categoryId: chosen[entry.id] ?? preselected(entry), reimbursable: reimbursable[entry.id],
             claimId: openClaims(for: entry).contains { $0.id == claim[entry.id] } ? claim[entry.id] : nil,
             out: excluded.contains(entry.id))
        }
        guard store.run({ book in
            for row in rows {
                if row.out { try book.excludeImport(id: row.id) }
                else if let claimId = row.claimId { try book.receiveClaim(claimId: claimId, byImport: row.id) }
                else { try book.confirmImport(id: row.id, categoryId: row.categoryId, reimbursable: row.reimbursable) }
            }
        }) else {
            message = store.takeError()
            return
        }
        PendingInbox.shared.change { $0.finishReview(Set(ids)) }
        dismiss()
    }
}
