import SwiftUI
import StrawCore

struct CategoriesView: View {
    @EnvironmentObject private var store: BookStore
    @State private var newName = ""
    @State private var newKind: CategoryKind = .expense

    var body: some View {
            List {
                Section("支出分類") {
                    ForEach(store.categories(kind: .expense)) { Label($0.name, systemImage: store.icon(ofCategory: $0.id)) }
                }
                Section("收入分類") {
                    ForEach(store.categories(kind: .income)) { Label($0.name, systemImage: store.icon(ofCategory: $0.id)) }
                }
                Section("新增分類") {
                    Picker("類型", selection: $newKind) {
                        Text("支出").tag(CategoryKind.expense)
                        Text("收入").tag(CategoryKind.income)
                    }
                    .pickerStyle(.segmented)
                    TextField("分類名稱", text: $newName)
                    Button("新增") {
                        if store.addCategory(name: newName, kind: newKind) { newName = "" }
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .navigationTitle("分類")
    }
}
