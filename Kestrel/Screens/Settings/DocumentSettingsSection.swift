import SwiftUI

struct DocumentSettingsSection: View {
    @AppStorage(SettingsKeys.locksDocumentScans) private var locksScans = true

    @State private var lock = DocumentScanLock()

    var body: some View {
        SettingsGroup("Documents") {
            SettingsToggle("Lock document scans", isOn: Binding {
                locksScans
            } set: { isOn in
                Task { await lock.setSwitchedOn(isOn) }
            })
            Text("Scans need Face ID, Touch ID or your passcode before they are shown. Dates and other details stay visible.")
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
                .padding(.vertical, 6)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
