import SwiftUI
import StrawCore

/// What sync has booked. Entries can be taken back one by one, several at once, by run or by day.
struct ImportLogView: View {
    @EnvironmentObject private var store: BookStore
    @State private var byDay = false
    @State private var picking = false
    @State private var picked: Set<String> = []

    private var records: [ImportRecord] { (store.book.importLog ?? []).filter { $0.ledgerId == store.activeLedgerId } }

    private var groups: [(title: String, records: [ImportRecord])] {
        Dictionary(grouping: records) { byDay ? $0.entry.dayKey : $0.batch }
            .sorted { $0.key > $1.key }
            .map { ($0.key, $0.value.sorted { ($0.entry.dayKey, $0.id) > ($1.entry.dayKey, $1.id) }) }
    }

    var body: some View {
        ThemedList {
            Picker("", selection: $byDay) {
                Text(T("按同步批次")).tag(false)
                Text(T("按交易日期")).tag(true)
            }
            .pickerStyle(.segmented)
            if records.isEmpty { Text(T("還沒有同步匯入的紀錄")).themeColor(\.muted) }
            ForEach(groups, id: \.title) { group in
                Section {
                    ForEach(group.records) { row($0) }
                } header: {
                    HStack {
                        Text(group.title)
                        Spacer()
                        let open = Set(group.records.filter { !$0.revoked }.map(\.id))
                        if !open.isEmpty && !picking { ConfirmButton(T("整批撤回")) { revoke(open) } }
                    }
                }
            }
        }
        .navigationTitle(T("匯入紀錄"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button(picking ? T("取消") : T("選取")) { picking.toggle(); picked = [] }
        }
        .safeAreaInset(edge: .bottom) {
            if picking {
                Button(T("撤回所選（\(picked.count)）")) { revoke(picked); picking = false }
                    .disabled(picked.isEmpty)
                    .padding()
            }
        }
    }

    private func revoke(_ ids: Set<String>) {
        _ = store.run { try $0.revokeImports(ids: ids) }
        picked = []
    }

    private func row(_ record: ImportRecord) -> some View {
        let entry = record.entry
        let category = store.book.categories.first { $0.id == entry.categoryId }?.name ?? T("未分類")
        return HStack {
            if picking && !record.revoked {
                SelectMark(on: picked.contains(record.id))
            }
            EntryRow(icon: store.icon(ofCategory: entry.categoryId), title: entry.note.isEmpty ? category : entry.note,
                     detail: "\(entry.dayKey) \(category)" + (record.revoked ? " · " + (record.pairedWith != nil && record.id.hasPrefix("einvoice-")
                                                              ? T("已併入銀行紀錄") : T("已撤回")) : ""),
                     amount: MoneyFormat.text(entry.amountMinor, signed: true),
                     tone: entry.amountMinor < 0 ? \.danger : \.ok)
        }
        .opacity(record.revoked ? 0.4 : 1)
        .contentShape(Rectangle())
        .onTapGesture {
            guard picking, !record.revoked else { return }
            if picked.contains(record.id) { picked.remove(record.id) } else { picked.insert(record.id) }
        }
        .swipeActions {
            if record.pairedWith != nil {
                EmptyView()
            } else if record.revoked {
                Button(T("重新匯入")) { _ = store.run { try $0.restoreImports(ids: [record.id]) } }
            } else {
                Button(T("撤回"), role: .destructive) { revoke([record.id]) }
            }
        }
    }
}
