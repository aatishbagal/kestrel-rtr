import SwiftUI

// A settings-style row with a number typed at its trailing edge.
struct FuelNumberRow: View {
    let title: String
    @Binding var text: String
    var unit: String?
    var prompt = ""
    var isFocused: FocusState<Bool>.Binding?

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .accessibilityHidden(true)
            Spacer(minLength: 8)
            field
            if let unit {
                Text(unit)
                    .foregroundStyle(Color.boneSecondary)
                    .accessibilityHidden(true)
            }
        }
        .settingsRowHeight()
    }

    @ViewBuilder
    private var field: some View {
        let field = TextField(title, text: $text, prompt: Text(prompt).foregroundStyle(Color.boneTertiary))
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .accessibilityLabel(unit.map { "\(title), \($0)" } ?? title)
        if let isFocused {
            field.focused(isFocused)
        } else {
            field
        }
    }
}
