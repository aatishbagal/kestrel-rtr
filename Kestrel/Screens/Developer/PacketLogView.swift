import BikeKit
import BikeProtocol
import SwiftUI

// Rows for the Developer screen's list, newest first.
struct PacketLogView: View {
    static let visibleLimit = 500

    let capture: PacketCapture

    var body: some View {
        if capture.entries.isEmpty {
            ContentUnavailableView(
                "No packets yet",
                systemImage: "list.bullet.rectangle",
                description: Text("Entries appear here as the selected bike source connects and reports.")
            )
            .foregroundStyle(Color.bone, Color.boneSecondary)
            .kestrelListRow(top: 24)
        } else {
            ForEach(capture.entries.suffix(Self.visibleLimit).reversed()) { entry in
                PacketLogRow(entry: entry)
                    .kestrelListRow()
            }
            if capture.entries.count > Self.visibleLimit {
                Text("Showing the latest \(Self.visibleLimit) of \(capture.entries.count) entries. Export the capture for all of them.")
                    .font(.kestrelMeta)
                    .foregroundStyle(Color.boneSecondary)
                    .kestrelListRow(top: 8)
            }
        }
    }
}

struct PacketLogRow: View {
    static let timeFormat = Date.VerbatimFormatStyle(
        format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits).\(secondFraction: .fractional(3))",
        timeZone: .current,
        calendar: Calendar(identifier: .gregorian)
    )

    let entry: PacketCapture.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Label(entry.isSynthetic ? directionTitle : "\(directionTitle) · Real bike", systemImage: directionSymbol)
                    .font(.kestrelLabelEmphasized)
                Spacer(minLength: 8)
                Text(entry.date, format: Self.timeFormat)
                    .font(.kestrelMeta)
                    .monospacedDigit()
                    .foregroundStyle(Color.boneSecondary)
            }
            Text(entry.note)
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
            if let bytes = entry.bytes {
                if entry.isIdentifying {
                    Text("\(bytes.count) bytes hidden: they may identify the bike")
                        .font(.kestrelMeta)
                        .foregroundStyle(Color.boneSecondary)
                } else {
                    HexDump(bytes: bytes, maskedOffsets: entry.maskedOffsets)
                }
            }
        }
        .kestrelBox(cornerRadius: KestrelRadius.listRow)
        .accessibilityElement(children: .combine)
    }

    private var directionTitle: String {
        switch entry.direction {
        case .sent: "Sent"
        case .received: "Received"
        case .event: "Event"
        }
    }

    private var directionSymbol: String {
        switch entry.direction {
        case .sent: "arrow.up"
        case .received: "arrow.down"
        case .event: "info.circle"
        }
    }
}

// Ten bytes per line so a 20-byte packet or notification fits the row on every phone width. Masked
// unique ID bytes show as XX.
struct HexDump: View {
    static let bytesPerLine = 10

    let bytes: [UInt8]
    var maskedOffsets: Set<Int> = []

    var body: some View {
        Text(lines)
            .font(.kestrelMeta.monospaced())
            .textSelection(.enabled)
    }

    private var lines: String {
        stride(from: 0, to: bytes.count, by: Self.bytesPerLine)
            .map { BikeIdentifierMask.hex(bytes[$0..<min($0 + Self.bytesPerLine, bytes.count)], masking: maskedOffsets, startingAt: $0) }
            .joined(separator: "\n")
    }
}

#Preview {
    let bikeService = MockBikeService()
    let capture = PacketCapture(bikeService: bikeService)
    List {
        PacketLogView(capture: capture)
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .background(Color.background)
    .preferredColorScheme(.dark)
    .task {
        bikeService.start()
        capture.start()
    }
}
