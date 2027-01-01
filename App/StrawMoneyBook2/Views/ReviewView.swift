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
    @State private var message: String?

    private var entries: [StrawCore.Transaction] {
        let wanted = Set(ids)
        return store.book.transactions.filter { wanted.contains($0.id) }.sorted { $0.dayKey > $1.dayKey }
    }

    var body: some View {
        NavigationView {
            ThemedList {
                Section {
                    Text(T("這些明細已自動記帳，但判斷不出分類。")).themeColor(\.muted)
                }
                ForEach(entries) { entry in
                    let kind: CategoryKind = entry.amountMinor < 0 ? .expense : .income
                    let categoryId = chosen[entry.id] ?? preselected(entry)
                    Section {
                        EntryRow(icon: store.icon(ofCategory: categoryId),
                                 title: entry.note.isEmpty ? store.name(ofAccount: entry.accountId) : entry.note,
                                 detail: "\(entry.dayKey) \(store.name(ofAccount: entry.accountId))",
                                 amount: MoneyFormat.text(entry.amountMinor, signed: true),
                                 tone: entry.amountMinor < 0 ? \.danger : \.ok)
                        GroupedPicker(title: T("分類"), selection: Binding(
                            get: { categoryId }, set: { chosen[entry.id] = $0 }),
                                      groups: categoryGroups(store.book.categories.filter {
                                          $0.ledgerId == entry.ledgerId && $0.kind == kind && $0.archived != true
                                      }),
                                      emptyLabel: T("未分類"))
                    }
                }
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
        let picks = entries.map { ($0.id, chosen[$0.id] ?? preselected($0)) }
        guard store.run({ book in
            for (id, categoryId) in picks { try book.confirmImport(id: id, categoryId: categoryId) }
        }) else {
            message = store.takeError()
            return
        }
        PendingInbox.shared.change { $0.finishReview(Set(ids)) }
        dismiss()
    }
}
