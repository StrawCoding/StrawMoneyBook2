import SwiftUI
import StrawCore

/// The bank's lines and balances, kept on this device.
@MainActor
final class BankStore: ObservableObject {
    static let shared = BankStore()

    private(set) var records: BankRecords
    /// Goes up each time a bank sync has finished.
    @Published private(set) var round = 0

    private static var url: URL {
        defaultLedgerFileURL().deletingLastPathComponent().appendingPathComponent("bank-records.json")
    }

    private init() {
        records = (try? JSONDecoder().decode(BankRecords.self, from: Data(contentsOf: Self.url))) ?? BankRecords()
    }

    func change(_ body: (inout BankRecords) -> Void) {
        var next = records
        body(&next)
        guard next != records else { return }
        records = next
        do {
            try JSONEncoder().encode(next).write(to: Self.url, options: [.atomic, .completeFileProtection])
        } catch {
            AppLog.shared.write("銀行紀錄無法儲存：\(error.localizedDescription)")
        }
    }

    func synced() { round += 1 }

    func clear() {
        records = BankRecords()
        try? FileManager.default.removeItem(at: Self.url)
    }
}

struct UnbalancedBatch: Identifiable {
    let id = UUID()
    let mismatches: [BankRecords.Mismatch]
}

/// 餘額不符提醒：主要動作是 AI 查帳。
struct BalanceAlertView: View {
    let mismatches: [BankRecords.Mismatch]

    @EnvironmentObject private var store: BookStore
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var auditing = false

    var body: some View {
        NavigationView {
            ThemedList {
                ForEach(mismatches) { item in
                    Section(store.name(ofAccount: item.accountId)) {
                        row(T("銀行餘額"), item.bankMinor)
                        row(T("帳本餘額"), item.bookMinor)
                        row(T("相差"), item.bankMinor - item.bookMinor)
                        let waiting = PendingInbox.shared.items.bank.filter { $0.accountId == item.accountId }.count
                        if waiting > 0 {
                            Text(T("還有 \(waiting) 筆待匯入，寫入後可能就會相符。")).font(.footnote).themeColor(\.muted)
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { actions }
            .background(NavigationLink(isActive: $auditing) { AIAuditView(sinceBank: true) } label: { EmptyView() })
            .navigationTitle(T("帳戶餘額不符"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(.stack)
    }

    private func row(_ title: String, _ minor: MinorAmount) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(MoneyFormat.text(minor)).themeColor(\.muted)
        }
    }

    private var actions: some View {
        VStack(spacing: 14) {
            Button(T("用 AI 查帳")) {
                // The audit works on the ledger the account belongs to.
                if let ledgerId = store.book.accounts.first(where: { $0.id == mismatches.first?.accountId })?.ledgerId {
                    store.activeLedgerId = ledgerId
                }
                auditing = true
            }
            .buttonStyle(PrimaryButtonStyle())
            HStack(spacing: 36) {
                Button(T("略過")) {
                    BankStore.shared.change { records in mismatches.forEach { records.skip($0) } }
                    dismiss()
                }
                Button(T("不再提示")) {
                    BankStore.shared.change { records in mismatches.forEach { records.mute($0.accountId) } }
                    dismiss()
                }
            }
            .font(.subheadline)
            .foregroundColor(theme.muted)
        }
        .padding(16)
        .background(.regularMaterial)
    }
}
