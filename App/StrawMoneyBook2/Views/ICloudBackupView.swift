import SwiftUI

struct ICloudBackupView: View {
    var body: some View {
        Form { BackupSections(destination: .icloud) }
            .navigationTitle("iCloud")
    }
}
