import SwiftUI
import StrawCore

/// 進階管理：補刪已刪除帳戶、分類留下的紀錄。
struct DeletedDataView: View {
    @EnvironmentObject private var store: BookStore
    @State private var removing: DeletedLeftover?
    @State private var failure: String?

    var body: some View {
        let all = store.book.deletedLeftovers(ledgerId: store.activeLedgerId, today: store.today)

        return ThemedList {
            if all.isEmpty {
                Text(T("沒有已刪除帳戶或分類留下的資料")).themeColor(\.text)
            }
            section(T("已刪除的帳戶"), all.filter { $0.isAccount })
            section(T("已刪除的分類"), all.filter { !$0.isAccount })
        }
        .logged("進階管理")
        .navigationTitle(T("進階管理"))
        .confirmationDialog(removing.map { T("刪除「\($0.name)」的 \($0.removable) 筆紀錄？無法復原。") } ?? "",
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible) {
            Button(T("刪除資料"), role: .destructive) {
                guard let item = removing else { return }
                let today = store.today
                failure = store.formResult(store.run {
                    if item.isAccount { try $0.removeData(accountId: item.id) }
                    else { try $0.removeData(categoryId: item.id, today: today) }
                })
            }
        }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button(T("好"), role: .cancel) {}
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [DeletedLeftover]) -> some View {
        if !items.isEmpty {
            Section {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.name).themeColor(\.text)
                        if item.kept > 0 {
                            Text(T("另有 \(item.kept) 筆會保留")).font(.caption).themeColor(\.text)
                        }
                        if item.removable > 0 {
                            Button(T("刪除 \(item.removable) 筆紀錄"), role: .destructive) { removing = item }
                                .buttonStyle(.borderless)
                        }
                    }
                }
            } header: {
                Text(title)
            } footer: {
                Text(keptNote(items))
            }
        }
    }

    private func keptNote(_ items: [DeletedLeftover]) -> String {
        items.first?.isAccount == true
            ? T("和其他帳戶之間的轉帳、跨帳戶退款，以及借貸、請款、證券產生的紀錄會保留。")
            : T("已結帳的信用卡交易，以及借貸、請款、證券產生的紀錄會保留。")
    }
}
