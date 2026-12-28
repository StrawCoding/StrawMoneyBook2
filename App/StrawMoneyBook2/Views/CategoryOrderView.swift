import SwiftUI
import StrawCore

/// Drag to reorder categories and groups. A category dropped under another title joins that group.
struct CategoryOrderView: View {
    let kind: CategoryKind

    @EnvironmentObject private var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var sortingGroups = false
    @State private var renaming: GroupName?
    @State private var newName = ""

    /// A group title or a category, in display order. Titles stay put on the category page.
    private enum Line: Identifiable {
        case title(String)
        case item(LedgerCategory)
        var id: String {
            switch self {
            case .title(let name): return "title:" + name
            case .item(let category): return category.id
            }
        }
    }

    private struct GroupName: Identifiable {
        let id: String
    }

    /// "" is the ungrouped one.
    private var groups: [String] {
        var seen = Set<String>()
        return store.categories(kind: kind).map { $0.group ?? "" }.filter { seen.insert($0).inserted }
    }

    private var lines: [Line] {
        let all = store.categories(kind: kind)
        return groups.flatMap { group in
            [Line.title(group)] + all.filter { ($0.group ?? "") == group }.map(Line.item)
        }
    }

    var body: some View {
        NavigationView {
            ThemedList {
                Section {
                    Picker(T("排序"), selection: $sortingGroups) {
                        Text(T("分類")).tag(false)
                        Text(T("群組")).tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    if sortingGroups {
                        ForEach(groups, id: \.self) { group in
                            HStack {
                                Text(title(group))
                                Spacer()
                                if !group.isEmpty {
                                    Button(T("改名")) { newName = group; renaming = GroupName(id: group) }
                                        .buttonStyle(.borderless)
                                }
                            }
                        }
                        .onMove(perform: moveGroups)
                    } else {
                        ForEach(lines) { line in
                            switch line {
                            case .title(let group):
                                Text(title(group)).font(.subheadline.bold()).themeColor(\.muted)
                                    .moveDisabled(true)
                            case .item(let category):
                                Label { Text(category.name) } icon: { IconBadge(icon: category.icon, size: 30) }
                            }
                        }
                        .onMove(perform: moveLines)
                    }
                } footer: {
                    Text(sortingGroups ? T("拖曳右側把手調整群組順序。") : T("拖曳右側把手調整順序；拖到另一個群組標題下方即換群組。"))
                }
            }
            .environment(\.editMode, .constant(.active))
            .logged("分類排序")
            .navigationTitle(T("排序與群組"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(T("完成")) { dismiss() } } }
            .sheet(item: $renaming) { group in
                NavigationView {
                    ThemedForm { TextField(T("新群組名稱"), text: $newName) }
                        .navigationTitle(T("改名"))
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button(T("取消")) { renaming = nil } }
                            ToolbarItem(placement: .confirmationAction) {
                                Button(T("儲存")) {
                                    store.renameCategoryGroup(kind: kind, from: group.id, to: newName)
                                    renaming = nil
                                }
                            }
                        }
                }
                .navigationViewStyle(.stack)
            }
        }
        .navigationViewStyle(.stack)
    }

    private func title(_ group: String) -> String { group.isEmpty ? T("未分組") : group }

    private func moveLines(from source: IndexSet, to destination: Int) {
        var next = lines
        next.move(fromOffsets: source, toOffset: destination)
        // Dropped above the first title counts as the first group.
        var group = groups.first ?? ""
        var order: [(id: String, group: String)] = []
        for line in next {
            switch line {
            case .title(let name): group = name
            case .item(let category): order.append((category.id, group))
            }
        }
        store.arrangeCategories(order)
    }

    private func moveGroups(from source: IndexSet, to destination: Int) {
        var next = groups
        next.move(fromOffsets: source, toOffset: destination)
        let all = store.categories(kind: kind)
        store.arrangeCategories(next.flatMap { group in
            all.filter { ($0.group ?? "") == group }.map { (id: $0.id, group: group) }
        })
    }
}
