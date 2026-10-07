import Charts
import SwiftUI

struct GearShift: Equatable {
    let timestamp: Date
    let fromGear: Int
    let toGear: Int
    let speed: Double?
    let rpm: Int?

    var isUpshift: Bool {
        toGear > fromGear
    }

    // A shift is a change between engaged gears within a few seconds, read from the last
    // sample in the old gear. Neutral in between is skipped; a longer stop or a bike dropout
    // starts over, so stopping in 2nd and pulling away in 1st is not counted as a shift.
    static func shifts(in samples: [RideSample]) -> [GearShift] {
        var shifts: [GearShift] = []
        var lastEngaged: RideSample?
        for sample in samples {
            guard let gear = sample.gear else {
                lastEngaged = nil
                continue
            }
            guard gear > 0 else { continue }
            if let previous = lastEngaged, let previousGear = previous.gear, previousGear != gear,
               sample.timestamp.timeIntervalSince(previous.timestamp) <= RideStatistics.maxSampleGap {
                shifts.append(GearShift(
                    timestamp: sample.timestamp,
                    fromGear: previousGear,
                    toGear: gear,
                    speed: previous.speed,
                    rpm: previous.rpm
                ))
            }
            lastEngaged = sample
        }
        return shifts
    }
}

struct GearShiftChartView: View {
    enum Measure: String, CaseIterable, Identifiable {
        case speed = "Speed"
        case rpm = "RPM"

        var id: Self { self }

        func value(of shift: GearShift) -> Double? {
            switch self {
            case .speed: shift.speed
            case .rpm: shift.rpm.map(Double.init)
            }
        }
    }

    private struct Point: Identifiable {
        let id: Int
        let gear: Int
        let value: Double
    }

    static let gears = 1...5

    let shifts: [GearShift]

    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

    @State private var measure = Measure.speed

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Shift pattern")
                        .font(.kestrelLabelEmphasized)
                    Text("Where you shift up, per gear")
                        .font(.kestrelMeta)
                        .foregroundStyle(Color.boneSecondary)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 8)
                Picker("Measure", selection: $measure) {
                    ForEach(Measure.allCases) { measure in
                        Text(measure.rawValue).tag(measure)
                    }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }

            chart
                .frame(height: 180)
        }
        .kestrelBox()
        .sensoryFeedback(trigger: measure) { _, _ in
            isHapticsEnabled ? .selection : nil
        }
    }

    private var points: [Point] {
        shifts.enumerated().compactMap { index, shift in
            guard shift.isUpshift, Self.gears.contains(shift.fromGear), let value = measure.value(of: shift) else { return nil }
            return Point(id: index, gear: shift.fromGear, value: value)
        }
    }

    private var averages: [Point] {
        Dictionary(grouping: points, by: \.gear)
            .map { gear, points in Point(id: gear, gear: gear, value: points.map(\.value).reduce(0, +) / Double(points.count)) }
            .sorted { $0.gear < $1.gear }
    }

    private var chart: some View {
        Chart {
            ForEach(points) { point in
                PointMark(x: .value("Gear", point.gear), y: .value(measure.rawValue, point.value))
                    .foregroundStyle(Color.boneSecondary)
                    .symbolSize(30)
            }
            ForEach(averages) { point in
                LineMark(x: .value("Gear", point.gear), y: .value("Average", point.value))
                    .foregroundStyle(Color.bone)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                PointMark(x: .value("Gear", point.gear), y: .value("Average", point.value))
                    .foregroundStyle(Color.bone)
                    .symbolSize(60)
            }
        }
        .chartXScale(domain: 0.5...5.5)
        .chartXAxis {
            AxisMarks(values: Array(Self.gears)) { value in
                AxisGridLine()
                    .foregroundStyle(Color.boneSecondary.opacity(0.2))
                AxisValueLabel {
                    if let gear = value.as(Int.self) {
                        Text("\(gear)")
                    }
                }
                .foregroundStyle(Color.boneSecondary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine()
                    .foregroundStyle(Color.boneSecondary.opacity(0.2))
                AxisValueLabel()
                    .foregroundStyle(Color.boneSecondary)
            }
        }
        .chartXAxisLabel(position: .bottom, alignment: .center) {
            Text("Gear")
                .font(.kestrelCaption)
                .foregroundStyle(Color.boneSecondary)
        }
        .accessibilityLabel("Upshift \(measure.rawValue.lowercased()) by gear")
    }
}
