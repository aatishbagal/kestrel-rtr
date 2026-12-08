import SwiftUI

struct NavigateSearchField: View {
    static let minimumHeight: CGFloat = 44

    @Binding var text: String
    @Binding var isPresented: Bool
    let submit: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        GlassEffectContainer {
            HStack(spacing: BentoGrid.spacing) {
                field
                if isPresented {
                    Button("Close search", systemImage: "xmark") {
                        isPresented = false
                    }
                    .labelStyle(.iconOnly)
                    .font(.kestrelLabelEmphasized)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
                }
            }
        }
        .padding(.horizontal, 16)
        .onChange(of: isFocused) { _, focused in
            if focused {
                isPresented = true
            }
        }
        .onChange(of: isPresented) { _, presented in
            if !presented {
                isFocused = false
                text = ""
            }
        }
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.boneSecondary)
                .accessibilityHidden(true)
            TextField("Search places", text: $text)
                .focused($isFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit(submit)
            if !text.isEmpty {
                Button("Clear search", systemImage: "xmark.circle.fill") {
                    text = ""
                }
                .labelStyle(.iconOnly)
                .foregroundStyle(Color.boneSecondary)
                .buttonStyle(.plain)
            }
        }
        .font(.kestrelLabel)
        .foregroundStyle(Color.bone)
        .padding(.horizontal, 16)
        .frame(minHeight: Self.minimumHeight)
        .contentShape(.capsule)
        .onTapGesture {
            isFocused = true
        }
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

#Preview {
    @Previewable @State var text = ""
    @Previewable @State var isPresented = false
    NavigateSearchField(text: $text, isPresented: $isPresented) {}
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.background)
        .preferredColorScheme(.dark)
}
