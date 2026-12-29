import RideActivity
import SwiftUI
import WatchLink

struct ContentView: View {
    enum Page: Hashable {
        case navigation
        case bike
    }

    let model: WatchModel

    @State private var page = Page.navigation

    var body: some View {
        Group {
            if model.state.mode.isRideActive {
                TabView(selection: $page) {
                    NavigationPage(
                        content: WatchPresentation.navigation(model.state),
                        note: model.cueNote,
                        repeatInstruction: model.repeatInstruction
                    )
                    .tag(Page.navigation)
                    BikePage(content: WatchPresentation.bike(model.state), rideStart: model.state.rideStart)
                        .tag(Page.bike)
                }
                .tabViewStyle(.verticalPage)
            } else {
                IdlePage(content: WatchPresentation.idle(model.state))
            }
        }
        .containerBackground(Color.background, for: .tabView)
        .background(Color.background)
        .environment(\.themeGlow, ThemeGlow(theme: model.state.theme))
        .onChange(of: model.state.typeface, initial: true) { _, typeface in
            CurrentTypeface.shared.typeface = typeface
        }
        .onChange(of: model.state.mode.isRideActive) { _, isActive in
            if isActive {
                page = .navigation
            }
        }
    }
}

// Previews only: a model holding a sample state, with no phone link, haptics or workout started.
struct WatchPreview: View {
    let sample: String
    var page = ContentView.Page.navigation

    var body: some View {
        let state = WatchStateSamples.all().first { $0.id == sample }?.state ?? .idle
        let model = WatchModel(link: nil, haptics: nil, state: state)
        switch page {
        case .navigation where state.mode.isRideActive:
            NavigationPage(content: WatchPresentation.navigation(state), note: model.cueNote, repeatInstruction: {})
                .background(Color.background)
        case .bike:
            BikePage(content: WatchPresentation.bike(state), rideStart: state.rideStart)
                .background(Color.background)
        case .navigation:
            ContentView(model: model)
        }
    }
}

#Preview("Pages") {
    ContentView(model: WatchModel(link: nil, haptics: nil, state: WatchStateSamples.all().first { $0.id == "approaching" }!.state))
}
