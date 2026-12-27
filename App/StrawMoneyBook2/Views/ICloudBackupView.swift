import SwiftUI

struct ICloudBackupView: View {
    var restoreOnly = false

    var body: some View {
        Form { BackupSections(destination: .icloud, restoreOnly: restoreOnly) }
            .navigationTitle("iCloud")
    }
}
