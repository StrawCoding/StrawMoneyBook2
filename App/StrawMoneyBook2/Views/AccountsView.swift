import SwiftUI
import StrawCore

struct AccountsView: View {
    @EnvironmentObject private var store: BookStore
    @State private var newName = ""

    var body: some View {
        NavigationView {
            List {
                Section("帳戶餘額") {
                    ForEach(store.activeAccounts) { account in
                        HStack {
                            Text(account.name)
                            Spacer()
                            Text(MoneyFormat.text(store.balance(of: account)))
                                .monospacedDigit()
                        }
                    }
                }
                Section("新增帳戶") {
                    TextField("帳戶名稱", text: $newName)
                    Button("新增") {
                        if store.addAccount(name: newName) { newName = "" }
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .navigationTitle("帳戶")
        }
        .navigationViewStyle(.stack)
    }
}
