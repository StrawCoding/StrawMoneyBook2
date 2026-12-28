import SwiftUI

/// 執行紀錄：查當機與卡頓用，只存在這支手機。
struct LogView: View {
    @State private var text = ""
    @State private var sharing = false

    var body: some View {
        ScrollView {
            Text(text.isEmpty ? T("目前沒有紀錄") : text)
                .font(.system(.caption2, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding()
        }
        .themedPage()
        .navigationTitle(T("執行紀錄"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { sharing = true } label: { Image(systemName: "square.and.arrow.up") }
                .accessibilityLabel(T("分享"))
                .disabled(text.isEmpty)
            Button(role: .destructive) {
                AppLog.shared.clear()
                text = ""
            } label: { Image(systemName: "trash") }
                .accessibilityLabel(T("清除"))
        }
        .sheet(isPresented: $sharing) { ShareSheet(url: AppLog.shared.url) }
        // Lines are newest last; show the newest first.
        .onAppear { text = AppLog.shared.text().split(separator: "\n").suffix(300).reversed().joined(separator: "\n") }
    }
}
