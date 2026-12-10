import RideActivity
import SwiftUI
import WatchLink

// Sends fixed states and every cue to the Watch on demand, so each page and haptic can be checked without riding.
struct WatchLinkTestView: View {
    static let distances: [Double] = [2_400, 300, 50, 0]

    let sync: WatchSyncService

    @State private var sampleID = WatchStateSamples.all().first?.id ?? ""
    @State private var arrow = RideActivityArrow.left
    @State private var distance = 300.0

    var body: some View {
        List {
            Text("Watch link")
                .font(.kestrelDetailTitle)
                .textCase(.uppercase)
                .foregroundStyle(Color.bone)
                .accessibilityAddTraits(.isHeader)
                .kestrelListRow()
            Text("A sent state stays on the Watch until you resume the live state. Cues play on the Watch even with no ride running. Open Kestrel on the Watch first.")
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
                .kestrelListRow(top: 8)
            statusGroup
                .kestrelListRow()
            stateGroup
                .kestrelListRow()
            arrowGroup
                .kestrelListRow()
            bikeGroup
                .kestrelListRow()
            cueGroup
                .kestrelListRow()
            lastGroup
                .kestrelListRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.background)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var statusGroup: some View {
        SettingsGroup("Status") {
            SettingsRow("Watch") {
                Text(sync.linkStatus.pairedText)
            }
            SettingsRow("Kestrel on Watch") {
                Text(sync.linkStatus.installedText)
            }
            SettingsRow("Link") {
                Text(sync.linkStatus.reachableText)
            }
            SettingsRow("Sending") {
                Text(sync.overrideState == nil ? "Live state" : "Test state")
            }
            if sync.overrideState != nil {
                ActionRow("Resume live state") {
                    sync.resumeLiveState()
                }
            }
        }
    }

    private var stateGroup: some View {
        SettingsGroup("State") {
            HStack {
                Text("State")
                    .accessibilityHidden(true)
                Spacer(minLength: 8)
                Picker("State", selection: $sampleID) {
                    ForEach(WatchStateSamples.all()) { sample in
                        Text(sample.title).tag(sample.id)
                    }
                }
                .labelsHidden()
            }
            .settingsRowHeight()
            ActionRow("Send state") {
                if let sample = WatchStateSamples.all().first(where: { $0.id == sampleID }) {
                    sync.sendTest(sample.state)
                }
            }
        }
    }

    private var arrowGroup: some View {
        SettingsGroup("Arrow") {
            HStack {
                Text("Arrow")
                    .accessibilityHidden(true)
                Spacer(minLength: 8)
                Picker("Arrow", selection: $arrow) {
                    ForEach(RideActivityArrow.allCases, id: \.self) { arrow in
                        Label(arrow.rawValue, systemImage: arrow.symbolName).tag(arrow)
                    }
                }
                .labelsHidden()
            }
            .settingsRowHeight()
            HStack {
                Text("Distance")
                    .accessibilityHidden(true)
                Spacer(minLength: 8)
                Picker("Distance", selection: $distance) {
                    ForEach(Self.distances, id: \.self) { distance in
                        Text(RideActivityFormatting.guidanceDistance(distance)).tag(distance)
                    }
                }
                .labelsHidden()
            }
            .settingsRowHeight()
            ActionRow("Send arrow") {
                sync.sendTest(WatchStateSamples.arrow(arrow, distance: distance))
            }
        }
    }

    private var bikeGroup: some View {
        SettingsGroup("Bike") {
            ActionRow("Send bike connected") {
                sync.sendTest(bikeState(.connected))
            }
            ActionRow("Send bike disconnected") {
                sync.sendTest(bikeState(.disconnected))
            }
        }
    }

    private var cueGroup: some View {
        SettingsGroup("Cues") {
            ForEach(WatchCue.allCases, id: \.self) { cue in
                ActionRow(cue.title) {
                    sync.send(cue, cause: cue == .disconnected ? "Developer test" : nil, isTest: true)
                }
            }
        }
    }

    private var lastGroup: some View {
        SettingsGroup("Last sent") {
            record("State", sync.lastSent)
            record("Cue", sync.lastCue)
            record("From Watch", sync.lastCommand)
        }
    }

    private func record(_ title: String, _ record: WatchSyncService.Record?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            if let record {
                Text("\(record.title) at \(record.date.formatted(date: .omitted, time: .standard))")
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
                Text(record.result?.title ?? "Sending")
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
            } else {
                Text("Nothing yet")
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private func bikeState(_ link: WatchState.BikeLink) -> WatchState {
        let isConnected = link == .connected
        return WatchState(
            mode: .riding,
            bike: link,
            speedKmh: isConnected ? 42 : nil,
            gear: isConnected ? 3 : nil,
            rpm: isConnected ? 5_600 : nil,
            rideStart: .now.addingTimeInterval(-15 * 60)
        )
    }
}
