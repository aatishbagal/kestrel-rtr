import SwiftUI

// A settings-style row with a number typed at its trailing edge.
struct FuelNumberRow: View {
    let title: String
    @Binding var text: String
    var unit: String?
    var prompt = ""
    var isFocused: FocusState<Bool>.Binding?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // At accessibility text sizes the title gets a line of its own instead of breaking inside a word.
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Text(title)
                .accessibilityHidden(true)
            if !isStacked {
                Spacer(minLength: 8)
            }
            HStack(spacing: 8) {
                field
                if let unit {
                    Text(unit)
                        .foregroundStyle(Color.boneSecondary)
                        .accessibilityHidden(true)
                }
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
