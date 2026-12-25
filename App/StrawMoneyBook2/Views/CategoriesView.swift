import SwiftUI
import StrawCore
import UniformTypeIdentifiers

/// 分類管理，依 SMB `SettingsCategoryPage.vue`：支出／收入、按群組、封存。
struct CategoriesView: View {
    @EnvironmentObject private var store: BookStore
    @State private var kind: CategoryKind = .expense
    @State private var adding = false
    @State private var editing: LedgerCategory?

    var body: some View {
        let all = store.categories(kind: kind)
        var order: [String] = []
        for category in all where !order.contains(category.group ?? "未分組") { order.append(category.group ?? "未分組") }
        let archived = store.archivedCategories(kind: kind)

        return List {
            Picker("類型", selection: $kind) {
                Text("支出").tag(CategoryKind.expense)
                Text("收入").tag(CategoryKind.income)
            }
            .pickerStyle(.segmented)
            ForEach(order, id: \.self) { group in
                Section(group) {
                    ForEach(all.filter { ($0.group ?? "未分組") == group }) { row($0) }
                }
            }
            if !archived.isEmpty {
                Section("已封存") { ForEach(archived) { row($0) } }
            }
        }
        .navigationTitle("分類")
        .toolbar {
            Button { adding = true } label: { Image(systemName: "plus") }
                .accessibilityLabel("新增分類")
        }
        .sheet(isPresented: $adding) { CategoryForm(category: nil, kind: kind) }
        .sheet(item: $editing) { CategoryForm(category: $0, kind: $0.kind) }
    }

    private func row(_ category: LedgerCategory) -> some View {
        Button { editing = category } label: {
            Label { Text(category.name) } icon: { CategoryIcon(icon: category.icon) }.foregroundColor(.primary)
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

    private static let icons = [
        "tag.fill", "fork.knife", "cup.and.saucer.fill", "takeoutbag.and.cup.and.straw.fill", "cart.fill",
        "bag.fill", "gift.fill", "gamecontroller.fill", "tv.fill", "music.note", "book.fill", "pencil",
        "graduationcap.fill", "tram.fill", "car.fill", "bicycle", "airplane", "house.fill", "bolt.fill",
        "drop.fill", "lightbulb.fill", "laptopcomputer", "iphone", "cross.case.fill", "heart.fill",
        "pawprint.fill", "person.2.fill", "dollarsign.circle.fill", "banknote.fill", "briefcase.fill",
    ]

    var body: some View {
        NavigationView {
            Form {
                Section {
                    TextField("分類名稱", text: $profile.name)
                    TextField("所屬群組（選填）", text: $profile.group)
                }
                Section("圖示") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 10) {
                        ForEach(Self.icons, id: \.self) { icon in
                            Image(systemName: icon)
                                .frame(width: 40, height: 36)
                                .background(RoundedRectangle(cornerRadius: 8)
                                    .fill(profile.icon == icon ? Color.accentColor.opacity(0.3) : Color.clear))
                                .onTapGesture { profile.icon = icon }
                        }
                    }
                    if CategoryIcon.image(profile.icon) != nil {
                        HStack {
                            Text("目前使用匯入的圖片")
                            Spacer()
                            CategoryIcon(icon: profile.icon)
                        }
                    }
                    Button("從照片匯入圖示") { pickingPhoto = true }
                        .sheet(isPresented: $pickingPhoto) { PhotoPicker(picked: use) }
                    Button("從檔案匯入圖示") { pickingFile = true }
                        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.image]) { result in
                            guard let url = try? result.get() else { return }
                            let access = url.startAccessingSecurityScopedResource()
                            defer { if access { url.stopAccessingSecurityScopedResource() } }
                            guard let data = try? Data(contentsOf: url), let image = UIImage(data: data) else {
                                formError = "無法讀取這個圖片"
                                return
                            }
                            use(image)
                        }
                }
                Section("新增交易時的預設值") {
                    if profile.kind == .expense { Toggle("報銷", isOn: $profile.defaultReimbursable) }
                    Toggle("紀錄預算", isOn: $profile.defaultInBudget)
                    Toggle("紀錄收支", isOn: $profile.defaultInAnalysis)
                }
                if let category {
                    Section {
                        Button(category.isArchived ? "恢復分類" : "封存分類", role: category.isArchived ? nil : .destructive) {
                            if store.setArchived(!category.isArchived, categoryId: category.id) { dismiss() }
                        }
                    }
                }
                if let formError { Text(formError).foregroundColor(.red) }
            }
            .navigationTitle(category == nil ? "新增分類" : "分類詳情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("儲存", action: save) }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                profile = category?.profile ?? CategoryProfile(name: "", kind: kind)
            }
        }
        .navigationViewStyle(.stack)
    }

    private func use(_ image: UIImage) {
        if let icon = CategoryIcon.encode(image) { profile.icon = icon }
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
