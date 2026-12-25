import SwiftUI
import StrawCore

/// One selectable row under a group title.
struct PickOption: Identifiable {
    let id: String
    let name: String
    var icon: String?
}

struct PickGroup: Identifiable {
    let title: String
    let options: [PickOption]
    var id: String { title }
}

/// Keeps first-seen group order.
private func grouped<T>(_ items: [T], title: (T) -> String, option: (T) -> PickOption) -> [PickGroup] {
    var order: [String] = []
    var members: [String: [PickOption]] = [:]
    for item in items {
        let name = title(item)
        if members[name] == nil { order.append(name) }
        members[name, default: []].append(option(item))
    }
    return order.map { PickGroup(title: $0, options: members[$0] ?? []) }
}

let accountIcons = ["banknote.fill", "building.columns.fill", "creditcard.fill", "wallet.pass.fill",
                    "iphone", "tram.fill", "cart.fill", "gift.fill", "bitcoinsign.circle.fill",
                    "dollarsign.circle.fill", "briefcase.fill", "house.fill"]

func accountIcon(_ account: Account) -> String {
    account.icon ?? (account.accountKind == .credit ? "creditcard.fill" : "banknote.fill")
}

/// Same group names as the 資產 page.
func accountGroups(_ accounts: [Account]) -> [PickGroup] {
    grouped(accounts, title: { $0.accountKind == .credit ? "信用卡" : ($0.group ?? "未分組") },
            option: { PickOption(id: $0.id, name: $0.name, icon: accountIcon($0)) })
}

/// Same group names as the 分類 page. Income groups are marked when both kinds are listed.
func categoryGroups(_ categories: [LedgerCategory]) -> [PickGroup] {
    let mixed = Set(categories.map(\.kind)).count > 1
    return grouped(categories, title: {
        let name = $0.group ?? "未分組"
        return mixed ? "\($0.kind == .income ? "收入" : "支出") · \(name)" : name
    }, option: { PickOption(id: $0.id, name: $0.name, icon: $0.icon ?? "tag.fill") })
}

/// A form row that opens a list with group titles (SMB `CustomSelect`).
struct GroupedPicker: View {
    let title: String
    @Binding var selection: String
    let groups: [PickGroup]
    var emptyLabel = "請選擇"

    @State private var showing = false

    private var selected: PickOption? { groups.flatMap(\.options).first { $0.id == selection } }
    private var selectedName: String { selected?.name ?? emptyLabel }

    var body: some View {
        Button { showing = true } label: {
            HStack {
                Text(title).foregroundColor(.secondary)
                Spacer()
                if let icon = selected?.icon { CategoryIcon(icon: icon).foregroundColor(.primary) }
                Text(selectedName).foregroundColor(.primary)
                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundColor(.secondary)
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel("\(title) \(selectedName)")
        .sheet(isPresented: $showing) {
            NavigationView {
                List {
                    if emptyLabel != "請選擇" { row(PickOption(id: "", name: emptyLabel)) }
                    ForEach(groups) { group in
                        Section(group.title) { ForEach(group.options) { row($0) } }
                    }
                }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { showing = false } } }
            }
            .navigationViewStyle(.stack)
        }
    }

    private func row(_ option: PickOption) -> some View {
        Button {
            selection = option.id
            showing = false
        } label: {
            HStack {
                if let icon = option.icon { CategoryIcon(icon: icon).frame(width: 24) }
                Text(option.name).foregroundColor(.primary)
                Spacer()
                if option.id == selection { Image(systemName: "checkmark") }
            }
        }
    }
}
