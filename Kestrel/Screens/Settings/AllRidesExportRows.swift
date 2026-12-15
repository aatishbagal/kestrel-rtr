import FuelKit
import SwiftData
import SwiftUI

// Settings rows that build one zip of every ride's CSV, JSON and GPX, with progress and a cancel button,
// then offer it to the share sheet.
struct AllRidesExportRows: View {
    private enum Phase: Equatable {
        case idle
        case preparing(completed: Int, total: Int)
        case ready(URL)
        case noRides
        case failed
    }

    @Environment(\.modelContext) private var modelContext

    @AppStorage(SettingsKeys.fuelCurrencyCode) private var currencyCode = FuelPreferences.defaultCurrencyCode

    @State private var phase = Phase.idle
    @State private var task: Task<Void, Never>?
    @State private var run = 0

    var body: some View {
        switch phase {
        case .preparing(let completed, let total):
            SettingsRow("Preparing rides") {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(total > 0 ? "\(completed) of \(total)" : "")
                        .monospacedDigit()
                }
            }
            ActionRow("Cancel", action: cancel)
        case .ready(let url):
            ShareLink(item: url, preview: SharePreview(url.lastPathComponent)) {
                SettingsRow("Share all rides") {
                    Image(systemName: "square.and.arrow.up")
                        .accessibilityHidden(true)
                }
                .foregroundStyle(Color.bone)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            ActionRow("Export all rides again", action: start)
        case .idle, .noRides, .failed:
            ActionRow("Export all rides", action: start)
        }
        Text(note)
            .font(.kestrelSecondaryLabel)
            .foregroundStyle(Color.boneSecondary)
            .padding(.vertical, 6)
    }

    private var note: String {
        switch phase {
        case .noRides: "There are no rides to export yet."
        case .failed: "The rides could not be exported. Try again."
        default: "A zip with each ride as CSV, JSON and GPX, and your documents list as CSV. The export contains your routes and ride data. Document numbers and scans are never exported."
        }
    }

    private func start() {
        task?.cancel()
        run += 1
        let current = run
        let container = modelContext.container
        phase = .preparing(completed: 0, total: 0)
        task = Task {
            do {
                let url = try await AllRidesExport.build(container: container, currencyCode: currencyCode) { progress in
                    Task { @MainActor in
                        guard run == current, case .preparing = phase else { return }
                        phase = .preparing(completed: progress.completed, total: progress.total)
                    }
                }
                guard run == current else { return }
                phase = .ready(url)
            } catch RideLogArchive.ArchiveError.noRides {
                guard run == current else { return }
                phase = .noRides
            } catch is CancellationError {
                return
            } catch {
                guard run == current else { return }
                phase = .failed
            }
        }
    }

    private func cancel() {
        run += 1
        task?.cancel()
        task = nil
        phase = .idle
    }
}
