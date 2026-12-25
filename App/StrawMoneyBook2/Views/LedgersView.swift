import SwiftUI
import StrawCore

/// 帳本管理（SMB `SettingsLedgerPage.vue`）。
struct LedgersView: View {
    @EnvironmentObject private var store: BookStore
    @State private var adding = false
    @State private var editing: Ledger?

    var body: some View {
        List {
            ForEach(store.book.ledgers) { ledger in
                Button { editing = ledger } label: {
                    HStack {
                        Text(ledger.name).foregroundColor(.primary)
                        Spacer()
                        if ledger.id == store.activeLedgerId { Image(systemName: "checkmark") }
                    }
                }
            }
        }
        .navigationTitle(T("帳本"))
        .toolbar {
            Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel(T("新增帳本"))
        }
        .sheet(isPresented: $adding) { LedgerForm(ledger: nil) }
        .sheet(item: $editing) { LedgerForm(ledger: $0) }
    }
}

struct LedgerForm: View {
    let ledger: Ledger?

    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var confirming = false

    var body: some View {
        SheetForm(title: ledger == nil ? T("新增帳本") : T("編輯帳本"), save: {
            store.formResult(ledger.map { store.renameLedger(id: $0.id, name: name) } ?? store.addLedger(name: name))
        }) {
            TextField(T("名稱"), text: $name)
            if let ledger, store.book.ledgers.count > 1 {
                Button(T("刪除帳本"), role: .destructive) { confirming = true }
                    .confirmationDialog(T("刪除「\(ledger.name)」和裡面的全部資料？無法復原。"),
                                        isPresented: $confirming, titleVisibility: .visible) {
                        Button(T("刪除"), role: .destructive) { if store.deleteLedger(id: ledger.id) { dismiss() } }
                    }
            }
        }
        .onAppear { if name.isEmpty { name = ledger?.name ?? "" } }
    }
}
