import SwiftUI

struct RideStatTile: Identifiable, Equatable {
    let title: String
    let value: String
    var unit: String?
    var glow: UnitPoint?

    var id: String { title }
}

struct RideStatsGrid: View {
    let ride: Ride
    let grid: BentoGrid

    var body: some View {
        let tiles = ride.statTiles
        let rows = stride(from: 0, to: tiles.count, by: BentoGrid.columns).map {
            Array(tiles[$0..<min($0 + BentoGrid.columns, tiles.count)])
        }
        VStack(alignment: .leading, spacing: BentoGrid.spacing) {
            ForEach(rows, id: \.first?.id) { row in
                HStack(spacing: BentoGrid.spacing) {
                    ForEach(row) { tile in
                        StatBox(title: tile.title, value: tile.value, unit: tile.unit, glow: tile.glow, numberSize: 22)
                            .frame(width: grid.unit, height: grid.unit)
                    }
                }
            }
        }
    }
}

extension Ride {
    // Lean and g-force come from the phone's motion sensors, so they are left out entirely
    // for rides recorded without the phone mounted rather than shown as unknown.
    var statTiles: [RideStatTile] {
        var tiles = [
            RideStatTile(
                title: "Distance",
                value: (distance / 1000).formatted(.number.precision(.fractionLength(1))),
                unit: "km"
            ),
            RideStatTile(title: "Duration", value: formattedDuration),
            RideStatTile(
                title: "Top speed",
                value: topSpeed > 0 ? String(Int(topSpeed.rounded())) : "—",
                unit: topSpeed > 0 ? "km/h" : nil,
                glow: .topLeading
            ),
            RideStatTile(
                title: "0–60",
                value: best0to60.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "—",
                unit: best0to60 == nil ? nil : "s"
            ),
            RideStatTile(title: "Max RPM", value: maxRPM > 0 ? String(maxRPM) : "—"),
        ]
        if phoneMounted {
            tiles += [
                RideStatTile(title: "Max lean", value: maxLean.map { "\(Int(abs($0).rounded()))°" } ?? "—"),
                RideStatTile(
                    title: "G-force",
                    value: maxGForce.map { $0.formatted(.number.precision(.fractionLength(2))) } ?? "—",
                    unit: maxGForce == nil ? nil : "g"
                ),
            ]
        }
        tiles += [
            RideStatTile(
                title: "Altitude",
                value: maxAltitude.map { String(Int($0.rounded())) } ?? "—",
                unit: maxAltitude == nil ? nil : "m"
            ),
            RideStatTile(
                title: "Avg heart",
                value: averageHeartRate.map(String.init) ?? "—",
                unit: averageHeartRate == nil ? nil : "bpm"
            ),
        ]
        return tiles
    }

    private var formattedDuration: String {
        let pattern: Duration.TimeFormatStyle.Pattern = duration >= 3600 ? .hourMinuteSecond : .minuteSecond
        return Duration.seconds(duration.rounded()).formatted(.time(pattern: pattern))
    }
}

#if DEBUG
#Preview {
    let rides = PreviewSeedData.rides(relativeTo: .now)
    ScrollView {
        VStack(spacing: 24) {
            RideStatsGrid(ride: rides[0], grid: BentoGrid(width: 370))
            RideStatsGrid(ride: rides[3], grid: BentoGrid(width: 370))
        }
        .padding(16)
    }
    .background(Color.background)
    .preferredColorScheme(.dark)
}
#endif
