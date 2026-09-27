import SwiftUI

struct ContentView: View {
    var body: some View {
        Text("Kestrel")
            .font(.largeTitle.weight(.semibold))
            .foregroundStyle(.bone)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemBackground))
    }
}

#Preview {
    ContentView()
        .preferredColorScheme(.dark)
}
