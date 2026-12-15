import BikeKit
import OSLog
import SwiftData
import SwiftUI

// The bike's name, typed at the row's trailing edge and saved when typing ends.
struct BikeNameRow: View {
    @Query private var bikes: [Bike]
    @Environment(\.modelContext) private var modelContext

    @State private var typedName = ""
    @FocusState private var isFocused: Bool

    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Kestrel", category: "BikeName")

    var body: some View {
        HStack(spacing: 8) {
            Text("Bike name")
                .accessibilityHidden(true)
            Spacer(minLength: 8)
            TextField("Bike name", text: $typedName, prompt: Text(Bike.defaultDisplayName).foregroundStyle(Color.boneTertiary))
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($isFocused)
                .onChange(of: typedName) {
                    typedName = BikeName.limited(typedName)
                }
            if isFocused {
                Text("\(typedName.count)/\(BikeName.maximumLength)")
                    .font(.kestrelMeta)
                    .monospacedDigit()
                    .foregroundStyle(Color.boneSecondary)
                    .accessibilityLabel("\(typedName.count) of \(BikeName.maximumLength) characters")
            }
        }
        .settingsRowHeight()
        .onChange(of: bikes.displayName, initial: true) { _, name in
            if !isFocused {
                typedName = name
            }
        }
        .onChange(of: isFocused) {
            if !isFocused {
                save()
            }
        }
        .onDisappear(perform: save)
    }

    private func save() {
        let name = BikeName.cleaned(typedName) ?? Bike.defaultDisplayName
        typedName = name
        guard name != bikes.displayName else { return }
        do {
            try Bike.rename(to: name, in: modelContext)
        } catch {
            logger.error("Could not save the bike name: \(error.localizedDescription)")
        }
    }
}
