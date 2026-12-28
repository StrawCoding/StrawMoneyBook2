import SwiftUI

/// Google Drive 備份與還原。
struct GoogleDriveView: View {
    var restoreOnly = false
    @State private var drive = GoogleDrive()
    @State private var signedIn = false
    @State private var message: String?

    var body: some View {
        ThemedForm {
            Section {
                if signedIn {
                    Button(T("登出 Google"), role: .destructive) {
                        drive.signOut()
                        signedIn = false
                    }
                } else {
                    Button(T("登入 Google")) {
                        Task {
                            do { try await drive.signIn(); signedIn = true; message = nil }
                            catch { message = T("失敗：\(L(error.localizedDescription))") }
                        }
                    }
                }
                if let message { Text(message) }
            } footer: {
                Text(T("備份存放在 Google Drive 的 App 專屬資料夾；StrawMB 看不到你的其他檔案。"))
            }
            if signedIn { BackupSections(destination: .google, restoreOnly: restoreOnly) }
        }
        .navigationTitle("Google Drive")
        .onAppear { signedIn = drive.signedIn }
    }
}
