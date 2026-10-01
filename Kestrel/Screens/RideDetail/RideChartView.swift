import Charts
import SwiftUI

enum RideChartSeries: String, CaseIterable, Identifiable {
    case speed = "Speed"
    case rpm = "RPM"
    case lean = "Lean"
    case heart = "Heart"
    case gears = "Gears"

    static let maxPlottedPoints = 300

    var id: Self { self }

    static func available(in samples: [RideSample], phoneMounted: Bool) -> [RideChartSeries] {
        allCases.filter { series in
            (series != .lean || phoneMounted) && samples.contains { series.value(of: $0) != nil }
        }
    }

    func value(of sample: RideSample) -> Double? {
        switch self {
        case .speed: sample.speed
        case .rpm: sample.rpm.map(Double.init)
        case .lean: sample.leanAngle
        case .heart: sample.heartRate.map(Double.init)
        case .gears: sample.gear.map(Double.init)
        }
    }

    func magnitude(of value: Double) -> Double {
        self == .lean ? abs(value) : value
    }

    func formatted(_ value: Double) -> String {
        let rounded = Int(magnitude(of: value).rounded())
        return switch self {
        case .speed: "\(rounded) km/h"
        case .rpm: "\(rounded) rpm"
        case .lean: "\(rounded)°"
        case .heart: "\(rounded) bpm"
        case .gears: rounded == 0 ? "Neutral" : "Gear \(rounded)"
        }
    }

    func peakTitle(_ value: Double) -> String {
        switch self {
        case .speed: "Top \(formatted(value))"
        case .gears: "Top gear \(Int(value))"
        default: "Max \(formatted(value))"
        }
    }

    // Gaps in the data, or more than a few seconds between samples, break the line instead of bridging it.
    func points(in samples: [RideSample]) -> [RideChartPoint] {
        var points: [RideChartPoint] = []
        var segment = 0
        var isBroken = false
        for (index, sample) in samples.enumerated() {
            guard let value = value(of: sample) else {
                isBroken = true
                continue
            }
            if let last = points.last,
               isBroken || sample.timestamp.timeIntervalSince(last.date) > RideStatistics.maxSampleGap {
                segment += 1
            }
            isBroken = false
            points.append(RideChartPoint(id: index, date: sample.timestamp, value: value, segment: segment))
        }
        return Self.downsampled(points, to: Self.maxPlottedPoints)
    }

    // Keeps the lowest and highest point of each bucket so peaks survive on long rides.
    static func downsampled(_ points: [RideChartPoint], to limit: Int) -> [RideChartPoint] {
        guard points.count > limit, limit >= 2 else { return points }
        let bucketCount = limit / 2
        let bucketSize = Double(points.count) / Double(bucketCount)
        return (0..<bucketCount).flatMap { bucket -> [RideChartPoint] in
            let bounds = Int(Double(bucket) * bucketSize)..<min(Int(Double(bucket + 1) * bucketSize), points.count)
            let slice = points[bounds]
            guard let low = slice.min(by: { $0.value < $1.value }),
                  let high = slice.max(by: { $0.value < $1.value })
            else { return [] }
            return low.id == high.id ? [low] : [low, high].sorted { $0.id < $1.id }
        }
    }
}

struct RideChartPoint: Identifiable, Equatable {
    let id: Int
    let date: Date
    let value: Double
    let segment: Int
}

struct RideChartView: View {
    let samples: [RideSample]
    let series: [RideChartSeries]
    @Binding var scrubbedSampleIndex: Int?

    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

    @State private var selection: RideChartSeries
    @State private var points: [RideChartPoint] = []
    @State private var peak: RideChartPoint?
    @State private var rawSelection: Date?
    @State private var selectedPoint: RideChartPoint?

    init(samples: [RideSample], series: [RideChartSeries], scrubbedSampleIndex: Binding<Int?>) {
        self.samples = samples
        self.series = series
        _scrubbedSampleIndex = scrubbedSampleIndex
        _selection = State(initialValue: series.first ?? .speed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Chart", selection: $selection) {
                ForEach(series) { series in
                    Text(series.rawValue).tag(series)
                }
            }
            .pickerStyle(.segmented)

            readout

            chart
                .frame(height: 200)
        }
        .kestrelBox()
        .onChange(of: selection, initial: true) {
            rawSelection = nil
            points = selection.points(in: samples)
            peak = points.max { selection.magnitude(of: $0.value) < selection.magnitude(of: $1.value) }
        }
        .onChange(of: rawSelection) { _, date in
            selectedPoint = date.flatMap(point(nearest:))
            scrubbedSampleIndex = selectedPoint?.id
        }
        .sensoryFeedback(trigger: selection) { _, _ in
            isHapticsEnabled ? .selection : nil
        }
        .sensoryFeedback(trigger: selectedPoint?.id) { _, new in
            guard isHapticsEnabled, let new else { return nil }
            return new == peak?.id ? .alignment : .selection
        }
    }

    private var readout: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let selectedPoint {
                Text(selection.formatted(selectedPoint.value))
                    .font(.kestrelLabelEmphasized)
                Text(selectedPoint.date.formatted(date: .omitted, time: .shortened))
                    .font(.kestrelMeta)
                    .foregroundStyle(Color.boneSecondary)
            } else if let peak {
                Text(selection.peakTitle(peak.value))
                    .font(.kestrelLabelEmphasized)
                Text("Drag across the chart to scrub")
                    .font(.kestrelMeta)
                    .foregroundStyle(Color.boneSecondary)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    private var chart: some View {
        Chart {
            ForEach(points) { point in
                LineMark(
                    x: .value("Time", point.date),
                    y: .value(selection.rawValue, point.value),
                    series: .value("Segment", point.segment)
                )
                .interpolationMethod(selection == .gears ? .stepEnd : .linear)
                .foregroundStyle(Color.bone)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            if let selectedPoint {
                RuleMark(x: .value("Time", selectedPoint.date))
                    .foregroundStyle(Color.boneSecondary)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(
                    x: .value("Time", selectedPoint.date),
                    y: .value(selection.rawValue, selectedPoint.value)
                )
                .foregroundStyle(Color.bone)
                .symbolSize(80)
            }
        }
        .chartXSelection(value: $rawSelection)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine()
                    .foregroundStyle(Color.boneSecondary.opacity(0.2))
                AxisValueLabel(format: .dateTime.hour().minute())
                    .foregroundStyle(Color.boneSecondary)
            }
        }
        .chartYAxis {
            if selection == .gears {
                AxisMarks(position: .leading, values: Array(0...5)) { value in
                    AxisGridLine()
                        .foregroundStyle(Color.boneSecondary.opacity(0.2))
                    AxisValueLabel {
                        if let gear = value.as(Int.self) {
                            Text(gear == 0 ? "N" : "\(gear)")
                        }
                    }
                    .foregroundStyle(Color.boneSecondary)
                }
            } else {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine()
                        .foregroundStyle(Color.boneSecondary.opacity(0.2))
                    AxisValueLabel()
                        .foregroundStyle(Color.boneSecondary)
                }
            }
        }
        .chartYScale(domain: .automatic(includesZero: selection != .heart))
        .accessibilityLabel("\(selection.rawValue) over the ride")
    }

    // Snaps to the peak when the finger is close to it, so the maximum is easy to land on.
    private func point(nearest date: Date) -> RideChartPoint? {
        guard let first = points.first, let last = points.last else { return nil }
        let snapWindow = last.date.timeIntervalSince(first.date) * 0.02
        if let peak, abs(peak.date.timeIntervalSince(date)) <= snapWindow {
            return peak
        }
        return points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }
}
