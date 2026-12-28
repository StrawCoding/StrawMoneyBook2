import SwiftUI

struct ICloudBackupView: View {
    var restoreOnly = false

    var body: some View {
        ThemedForm { BackupSections(destination: .icloud, restoreOnly: restoreOnly) }
            .navigationTitle("iCloud")
    }
}
