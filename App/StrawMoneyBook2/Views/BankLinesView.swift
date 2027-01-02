import SwiftUI
import StrawCore

extension BankLineState {
    /// For the log, which holds counts only.
    var logName: String {
        switch self {
        case .booked: return "已記帳"
        case .waiting: return "待匯入"
        case .recorded: return "帳本已有"
        case .discarded: return "封存"
        case .removed: return "撤回過"
        case .paired: return "由其他帳目代表"
        case .cardLine: return "刷卡另一列"
        case .awaitingCard: return "等刷卡紀錄"
        case .missing: return "未列入"
        }
    }

    fileprivate var text: String {
        switch self {
        case .booked: return T("已記帳")
        case .waiting: return T("待匯入")
        case .recorded: return T("帳本已有相同的紀錄，沒有匯入")
        case .discarded: return T("已封存，不再匯入")
        case .removed: return T("撤回或刪除過，不再匯入")
        case .paired: return T("已由另一筆帳目代表（加值、退款或報銷）")
        case .awaitingCard: return T("等刷卡紀錄讀到後記帳")
        case .cardLine: return T("刷卡的另一列，由刷卡紀錄記帳")
        case .missing: return T("沒有列入（早於起始日，或還沒處理）")
        }
    }
}

/// 銀行讀到的每一筆，以及它去了哪裡；被擋下的可以拿回來。
struct BankLinesView: View {
    @EnvironmentObject private var store: BookStore
    @ObservedObject private var inbox = PendingInbox.shared
    @ObservedObject private var bank = BankStore.shared
    @State private var onlyOpen = false
    @State private var message: String?

    private struct Item: Identifiable {
        let line: PendingImports.BankLine
        let state: BankLineState
        var id: String { line.id }
    }

    private var items: [Item] {
        // States are told from all kept lines, so that the lines of one purchase pair up.
        let lines = bank.records.lines
        let since = Taipei.day(Date()).adding(days: -60).description
        return zip(lines, store.book.bankLineStates(lines, pending: inbox.items))
            .map { Item(line: $0, state: $1) }
            .filter { $0.line.row.dayKey >= since }
            .filter { item in
                guard onlyOpen else { return true }
                switch item.state {
                case .booked, .cardLine, .paired: return false
                default: return true
                }
            }
            .reversed()
    }

    var body: some View {
        let items = self.items
        ThemedList {
            Section {
                Toggle(T("只看沒有記帳的"), isOn: $onlyOpen)
                if let message { Text(message).themeColor(\.danger) }
            } footer: {
                Text(T("銀行最近 60 天讀到的每一筆，以及它現在在哪裡。"))
            }
            if items.isEmpty { Text(T("還沒有從銀行讀到明細")).themeColor(\.muted) }
            ForEach(items) { row($0) }
        }
        .navigationTitle(T("銀行讀到的明細"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ item: Item) -> some View {
        let line = item.line
        return Section {
            EntryRow(title: line.row.summary,
                     detail: [line.row.dayKey, line.row.time ?? "", store.name(ofAccount: line.accountId)]
                        .filter { !$0.isEmpty }.joined(separator: " "),
                     notes: [item.state.text] + match(item.state),
                     amount: MoneyFormat.text(line.row.amountMinor, signed: true),
                     tone: line.row.amountMinor < 0 ? \.danger : \.ok)
            switch item.state {
            case .recorded, .discarded, .missing:
                Button(T("放回待匯入")) {
                    message = inbox.putBack { $0.takeBack(line, book: store.book) }
                }
            case .removed(let id):
                Button(T("放回帳本")) {
                    message = store.run { try $0.restoreImports(ids: [id]) } ? nil : store.takeError()
                }
            default:
                EmptyView()
            }
        }
    }

    /// The entry a line was taken for.
    private func match(_ state: BankLineState) -> [String] {
        let id: String
        switch state {
        case .recorded(let entry), .paired(let entry): id = entry
        default: return []
        }
        guard let entry = store.book.transactions.first(where: { $0.id == id }) else { return [] }
        let name = entry.note.isEmpty
            ? store.book.categories.first { $0.id == entry.categoryId }?.name ?? T("未分類") : entry.note
        return [T("已記為：\(entry.dayKey) \(name)")]
    }
}
