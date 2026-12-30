import SwiftUI
import StrawCore
import UniformTypeIdentifiers

/// 分類管理，依 SMB `SettingsCategoryPage.vue`：支出／收入、按群組、封存。
struct CategoriesView: View {
    @EnvironmentObject private var store: BookStore
    @State private var kind: CategoryKind = .expense
    @State private var adding = false
    @State private var editing: LedgerCategory?
    @State private var sorting = false

    var body: some View {
        let all = store.categories(kind: kind)
        var order: [String] = []
        for category in all where !order.contains(category.group ?? T("未分組")) { order.append(category.group ?? T("未分組")) }
        let archived = store.archivedCategories(kind: kind)

        return ThemedList {
            Picker(T("類型"), selection: $kind) {
                Text(T("支出")).tag(CategoryKind.expense)
                Text(T("收入")).tag(CategoryKind.income)
            }
            .pickerStyle(.segmented)
            ForEach(order, id: \.self) { group in
                Section(group) {
                    ForEach(all.filter { ($0.group ?? T("未分組")) == group }) { row($0) }
                }
            }
            if !archived.isEmpty {
                Section(T("已封存")) { ForEach(archived) { row($0) } }
            }
        }
        .logged("分類管理")
        .navigationTitle(T("分類"))
        .toolbar {
            Button(T("排序")) { sorting = true }
            Button { adding = true } label: { Image(systemName: "plus") }
                .accessibilityLabel(T("新增分類"))
        }
        .sheet(isPresented: $sorting) { CategoryOrderView(kind: kind) }
        .sheet(isPresented: $adding) { CategoryForm(category: nil, kind: kind) }
        .sheet(item: $editing) { CategoryForm(category: $0, kind: $0.kind) }
    }

    private func row(_ category: LedgerCategory) -> some View {
        Button { editing = category } label: {
            Label { Text(category.name) } icon: { IconBadge(icon: category.icon, size: 30) }.themeColor(\.text)
        }
    }
}

struct CategoryForm: View {
    let category: LedgerCategory?
    let kind: CategoryKind

    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var profile = CategoryProfile(name: "", kind: .expense)
    @State private var formError: String?
    @State private var loaded = false
    @State private var pickingPhoto = false
    @State private var pickingFile = false
    @State private var newGroup = false
    @State private var deleting = false

    private static let addGroup = "\u{1}new"

    var body: some View {
        NavigationView {
            ThemedForm {
                Section {
                    TextField(T("分類名稱"), text: $profile.name)
                    Picker(T("所屬群組"), selection: groupChoice) {
                        Text(T("未分組")).tag("")
                        ForEach(groupNames, id: \.self) { Text($0).tag($0) }
                        Text(T("新增群組…")).tag(Self.addGroup)
                    }
                    if newGroup { TextField(T("新群組名稱"), text: $profile.group) }
                }
                Section(T("圖示")) {
                    NavigationLink {
                        IconPicker(icon: $profile.icon)
                    } label: {
                        HStack {
                            Text(T("選擇圖示"))
                            Spacer()
                            CategoryIcon(icon: profile.icon)
                        }
                    }
                    if CategoryIcon.image(profile.icon) != nil {
                        HStack {
                            Text(T("目前使用匯入的圖片"))
                        }
                    }
                    Button(T("從照片匯入圖示")) { pickingPhoto = true }
                        .sheet(isPresented: $pickingPhoto) { PhotoPicker(picked: use) }
                    Button(T("從檔案匯入圖示")) { pickingFile = true }
                        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.image]) { result in
                            guard let url = try? result.get() else { return }
                            let access = url.startAccessingSecurityScopedResource()
                            defer { if access { url.stopAccessingSecurityScopedResource() } }
                            guard let data = try? Data(contentsOf: url), let image = UIImage(data: data) else {
                                formError = T("無法讀取這個圖片")
                                return
                            }
                            use(image)
                        }
                }
                Section(T("新增交易時的預設值")) {
                    if profile.kind == .expense { Toggle(T("報銷"), isOn: $profile.defaultReimbursable) }
                    Toggle(T("紀錄預算"), isOn: $profile.defaultInBudget)
                    Toggle(T("紀錄收支"), isOn: $profile.defaultInAnalysis)
                }
                if let category {
                    Section {
                        Button(category.isArchived ? T("恢復分類") : T("封存分類"), role: category.isArchived ? nil : .destructive) {
                            if store.setArchived(!category.isArchived, categoryId: category.id) { dismiss() }
                        }
                        Button(T("刪除分類"), role: .destructive) { deleting = true }
                            .confirmationDialog(deleteMessage(category), isPresented: $deleting, titleVisibility: .visible) {
                                if store.book.categoryHasRecords(category.id) {
                                    Button(T("刪除分類，保留資料"), role: .destructive) { delete(category, removingData: false) }
                                    if !store.book.removableEntries(categoryId: category.id, today: store.today).isEmpty {
                                        Button(T("刪除分類和資料"), role: .destructive) { delete(category, removingData: true) }
                                    }
                                } else {
                                    Button(T("刪除分類"), role: .destructive) { delete(category, removingData: false) }
                                }
                            }
                    }
                }
                if let formError { Text(formError).themeColor(\.danger) }
            }
            .logged(category == nil ? "新增分類" : "分類詳情")
            .navigationTitle(category == nil ? T("新增分類") : T("分類詳情"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(T("儲存"), action: save) }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                profile = category?.profile ?? CategoryProfile(name: "", kind: kind)
            }
        }
        .navigationViewStyle(.stack)
    }

    /// Groups already used by categories of this kind.
    private var groupNames: [String] {
        var seen = Set<String>()
        return (store.categories(kind: profile.kind) + store.archivedCategories(kind: profile.kind))
            .compactMap(\.group).filter { seen.insert($0).inserted }
    }

    private var groupChoice: Binding<String> {
        Binding(get: { newGroup ? Self.addGroup : profile.group }, set: { choice in
            newGroup = choice == Self.addGroup
            profile.group = newGroup ? "" : choice
        })
    }

    private func use(_ image: UIImage) {
        if let icon = CategoryIcon.encode(image) { profile.icon = icon }
    }

    private func deleteMessage(_ category: LedgerCategory) -> String {
        if !store.book.categoryHasRecords(category.id) { return T("刪除「\(category.name)」？") }
        let count = store.book.removableEntries(categoryId: category.id, today: store.today).count
        return T("刪除「\(category.name)」？可刪除的紀錄 \(count) 筆，刪除資料會改變帳戶餘額。保留的資料之後可在「資料管理與備份 → 進階管理」刪除。刪除後無法復原。")
    }

    private func delete(_ category: LedgerCategory, removingData: Bool) {
        let today = store.today
        let ok = store.run { try $0.deleteCategory(id: category.id, removingData: removingData, today: today) }
        if let error = store.formResult(ok) {
            formError = error
        } else {
            dismiss()
        }
    }

    private func save() {
        if store.saveCategory(id: category?.id, profile: profile) {
            dismiss()
        } else {
            formError = store.lastError
            store.clearError()
        }
    }
}

/// The icon grid on its own scrolling page: inside a Form row it can keep re-laying itself out.
struct IconPicker: View {
    @Binding var icon: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 10) {
                ForEach(FAIcons.picker, id: \.self) { name in
                    Button {
                        icon = name
                        dismiss()
                    } label: {
                        CategoryIcon(icon: name)
                            .frame(width: 44, height: 40)
                            .background(RoundedRectangle(cornerRadius: 8)
                                .fill(CategoryIcon.faName(icon) == name && CategoryIcon.image(icon) == nil
                                    ? Color.accentColor.opacity(0.3) : Color.clear))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding()
        }
        .themedPage()
        .logged("選擇圖示")
        .navigationTitle(T("選擇圖示"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
