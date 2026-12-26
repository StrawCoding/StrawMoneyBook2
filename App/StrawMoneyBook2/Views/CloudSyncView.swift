import CloudKit
import SwiftUI
import UIKit

/// 帳本同步與共享（會員功能，同 SMB）。
struct CloudSyncView: View {
    @EnvironmentObject private var store: BookStore
    @EnvironmentObject private var membership: Membership
    @EnvironmentObject private var cloud: CloudSync
    @State private var sharing: SharePayload?

    struct SharePayload: Identifiable {
        let share: CKShare
        var id: String { share.recordID.zoneID.zoneName }
    }

    var body: some View {
        Form {
            if !membership.isMember {
                Section {
                    Text(T("帳本同步與共同帳本是會員功能。"))
                    NavigationLink(T("會員權益")) { MembershipView() }
                }
                // Membership lapsed: what was turned on can still be turned off.
                let used = store.book.ledgers.filter { cloud.entries[$0.id] != nil }
                if !used.isEmpty {
                    Section(T("停止同步與分享")) {
                        ForEach(used) { ledger in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(ledger.name)
                                if cloud.isEnabled(ledger.id) {
                                    Button(T("關閉同步")) { Task { await cloud.setEnabled(false, ledgerId: ledger.id) } }
                                }
                                if cloud.entries[ledger.id]?.shared != true {
                                    Button(T("停止分享"), role: .destructive) {
                                        Task { await cloud.stopSharing(ledgerId: ledger.id) }
                                    }
                                }
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            } else {
                Section {
                    ForEach(store.book.ledgers) { ledger in
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle(isOn: Binding(
                                get: { cloud.isEnabled(ledger.id) },
                                set: { on in Task { await cloud.setEnabled(on, ledgerId: ledger.id) } }
                            )) {
                                Text(ledger.name)
                                if cloud.entries[ledger.id]?.shared == true {
                                    Text(T("別人分享給你的帳本")).font(.caption).foregroundColor(.secondary)
                                }
                            }
                            if cloud.isEnabled(ledger.id) && cloud.entries[ledger.id]?.shared != true {
                                Button(T("分享／管理成員")) { share(ledger.id, ledger.name) }
                                    .font(.footnote)
                                    .buttonStyle(.borderless)
                            }
                        }
                    }
                } footer: {
                    Text(T("開啟後用你的 iCloud 在裝置間同步。分享出去的帳本，成員也需要是會員。刪除自己的同步帳本會一併刪除雲端資料；還原備份後同步會自動關閉。"))
                }
                Section {
                    Button(T("立即同步（含找回其他裝置的帳本）")) { Task { await cloud.sync(discover: true) } }
                }
            }
            if cloud.busy { ProgressView() }
            if let message = cloud.message { Text(message) }
        }
        .disabled(cloud.busy)
        .navigationTitle(T("帳本同步與共享"))
        .sheet(item: $sharing) { CloudSharingSheet(share: $0.share, container: cloud.container) }
    }

    private func share(_ ledgerId: String, _ name: String) {
        Task {
            do { sharing = SharePayload(share: try await cloud.share(ledgerId: ledgerId, title: name)) }
            catch { cloud.message = T("分享失敗：\(L(error.localizedDescription))") }
        }
    }
}

struct CloudSharingSheet: UIViewControllerRepresentable {
    let share: CKShare
    let container: CKContainer

    func makeCoordinator() -> Coordinator { Coordinator(title: share[CKShare.SystemFieldKey.title] as? String ?? T("帳本")) }

    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: share, container: container)
        controller.availablePermissions = [.allowPrivate, .allowReadWrite]
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UICloudSharingController, context: Context) {}

    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        private let title: String
        init(title: String) { self.title = title }
        func itemTitle(for controller: UICloudSharingController) -> String? { title }
        func cloudSharingController(_ controller: UICloudSharingController, failedToSaveShareWithError error: Error) {}
    }
}
