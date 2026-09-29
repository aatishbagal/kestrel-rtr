import SwiftUI

struct EndRideConfirmation: View {
    let isShort: Bool
    let distanceText: String
    let onSave: () -> Void
    let onDiscard: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(isShort ? "Short ride" : "End this ride?")
                    .font(.kestrelDetailTitle)
                    .textCase(.uppercase)
                Text(message)
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            HStack(spacing: 10) {
                if isShort {
                    Button("Discard", action: onDiscard)
                        .buttonStyle(.kestrelInkSubtle)
                    Button("Save", action: onSave)
                        .buttonStyle(.kestrelInk)
                } else {
                    Button("Keep riding", action: onCancel)
                        .buttonStyle(.kestrelInkSubtle)
                    Button("End ride", action: onSave)
                        .buttonStyle(.kestrelInk)
                }
            }

            if isShort {
                Button("Keep riding", action: onCancel)
                    .font(.kestrelLabelEmphasized)
                    .foregroundStyle(Color.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .kestrelLightBox()
    }

    private var message: String {
        if isShort {
            "This ride covered \(distanceText), under \(Int(RideRecordingService.shortRideMetres)) m. Save it anyway or discard it?"
        } else {
            "Recording stops and the ride is saved to Rides."
        }
    }
}

#Preview {
    VStack(spacing: 12) {
        EndRideConfirmation(isShort: false, distanceText: "5.2 km", onSave: {}, onDiscard: {}, onCancel: {})
        EndRideConfirmation(isShort: true, distanceText: "40 m", onSave: {}, onDiscard: {}, onCancel: {})
    }
    .padding(16)
    .frame(maxHeight: .infinity)
    .background(Color.background)
    .preferredColorScheme(.dark)
}
