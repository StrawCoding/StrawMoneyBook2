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

let accountIcons = ["fa-wallet", "fa-money-bill-wave", "fa-building-columns", "fa-credit-card", "fa-piggy-bank",
                    "fa-mobile-screen-button", "fa-coins", "fa-sack-dollar", "fa-landmark", "fa-chart-line",
                    "fa-vault", "fa-house"]

func accountIcon(_ account: Account) -> String {
    account.icon ?? (account.accountKind == .credit ? "fa-credit-card" : "fa-wallet")
}

/// Same group names as the 資產 page.
func accountGroups(_ accounts: [Account]) -> [PickGroup] {
    grouped(accounts, title: { $0.accountKind == .credit ? T("信用卡") : ($0.group ?? T("未分組")) },
            option: { PickOption(id: $0.id, name: $0.name, icon: accountIcon($0)) })
}

/// Same group names as the 分類 page. Income groups are marked when both kinds are listed.
func categoryGroups(_ categories: [LedgerCategory]) -> [PickGroup] {
    let mixed = Set(categories.map(\.kind)).count > 1
    return grouped(categories, title: {
        let name = $0.group ?? T("未分組")
        return mixed ? "\($0.kind == .income ? T("收入") : T("支出")) · \(name)" : name
    }, option: { PickOption(id: $0.id, name: $0.name, icon: $0.icon ?? "fa-tag") })
}

/// A form row that opens a list with group titles (SMB `CustomSelect`).
struct GroupedPicker: View {
    let title: String
    @Binding var selection: String
    let groups: [PickGroup]
    var emptyLabel = T("請選擇")
    /// Shown on the form row instead of `emptyLabel` when set, without becoming a choice in the list.
    var placeholder: String? = nil

    @State private var showing = false

    private var selected: PickOption? { groups.flatMap(\.options).first { $0.id == selection } }
    private var selectedName: String { selected?.name ?? placeholder ?? emptyLabel }

    var body: some View {
        Button { showing = true } label: {
            HStack {
                Text(title).themeColor(\.muted)
                Spacer()
                if let icon = selected?.icon { IconBadge(icon: icon, size: 26) }
                Text(selectedName).themeColor(\.text)
                Image(systemName: "chevron.up.chevron.down").font(.caption).themeColor(\.muted)
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel("\(title) \(selectedName)")
        .sheet(isPresented: $showing) {
            NavigationView {
                ThemedList {
                    if emptyLabel != T("請選擇") { row(PickOption(id: "", name: emptyLabel)) }
                    ForEach(groups) { group in
                        Section(group.title) { ForEach(group.options) { row($0) } }
                    }
                }
                .logged("選單 \(title)")
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(T("取消")) { showing = false } } }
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
                if let icon = option.icon { IconBadge(icon: icon, size: 30) }
                Text(option.name).themeColor(\.text)
                Spacer()
                if option.id == selection { Image(systemName: "checkmark") }
            }
        }
    }
}
