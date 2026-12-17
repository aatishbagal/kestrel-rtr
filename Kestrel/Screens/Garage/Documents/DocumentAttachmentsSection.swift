import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// A document's scans, hidden behind the scan lock, and the ways to add one.
struct DocumentAttachmentsSection: View {
    let document: BikeDocument

    @AppStorage(SettingsKeys.locksDocumentScans) private var locksScans = true

    @State private var lock = DocumentScanLock()
    @State private var opened: DocumentAttachment?
    @State private var photos: [PhotosPickerItem] = []
    @State private var isScanning = false
    @State private var isPickingPhotos = false
    @State private var isChoosingFile = false
    @State private var isAdding = false
    @State private var failure: String?

    @ScaledMetric(relativeTo: .body) private var thumbnailWidth: CGFloat = 88

    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isDemoMode) private var isDemoMode

    var body: some View {
        if isDemoMode {
            SettingsGroup("Scans") {
                DemoUnavailableRow(title: "Scans", detail: "With your own bike you can add scans, photos and PDFs here, locked with Face ID.")
            }
        } else {
            scans
        }
    }

    private var scans: some View {
        SettingsGroup("Scans") {
            if attachments.isEmpty {
                GarageLine("Add a scan, a photo or a PDF. It is stored in Kestrel and your private iCloud, and left out of every export.")
                    .padding(.vertical, 6)
            } else if lock.showsScans {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: thumbnailWidth), spacing: BentoGrid.spacing)], spacing: BentoGrid.spacing) {
                    ForEach(Array(attachments.enumerated()), id: \.element.id) { index, attachment in
                        Button {
                            opened = attachment
                        } label: {
                            AttachmentThumbnail(attachment: attachment, isCovered: isCovered)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(attachment.kind == .pdf ? "PDF" : "Scan") \(index + 1) of \(attachments.count)")
                    }
                }
                .padding(.vertical, 6)
            } else {
                Button {
                    Task { await lock.unlock() }
                } label: {
                    Label(attachments.count == 1 ? "Show 1 scan" : "Show \(attachments.count) scans", systemImage: "lock")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .settingsRowHeight()
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Asks for Face ID, Touch ID or your passcode")
                if let message = lock.message {
                    GarageLine(message, isEmphasised: true)
                        .padding(.vertical, 6)
                }
            }
            addMenu
            if let failure {
                GarageLine(failure, isEmphasised: true)
                    .padding(.vertical, 6)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, locksScans {
                lock.lock()
                opened = nil
            }
        }
        .onChange(of: photos) { _, items in
            guard !items.isEmpty else { return }
            photos = []
            add { try await Self.content(of: items) }
        }
        .photosPicker(isPresented: $isPickingPhotos, selection: $photos, matching: .images)
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.pdf, .image]) { result in
            switch result {
            case .success(let url): add { [try await AttachmentContent.file(at: url)] }
            case .failure: failure = AttachmentContent.Failure.unreadable.message
            }
        }
        .fullScreenCover(isPresented: $isScanning) {
            DocumentScanner { pages in
                isScanning = false
                guard !pages.isEmpty else { return }
                add {
                    var contents: [AttachmentContent] = []
                    for page in pages {
                        guard let data = page.jpegData(compressionQuality: 1) else { throw AttachmentContent.Failure.unreadable }
                        contents.append(try await AttachmentContent.image(data))
                    }
                    return contents
                }
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(item: $opened) { attachment in
            AttachmentViewer(
                file: SharedAttachment(kind: attachment.kind, data: attachment.data ?? Data(), title: document.title),
                isCovered: isCovered
            ) {
                delete(attachment)
            }
        }
    }

    private var addMenu: some View {
        Menu {
            if DocumentScanner.isSupported {
                Button("Scan a document", systemImage: "document.viewfinder") { isScanning = true }
            }
            Button("Choose a photo", systemImage: "photo") { isPickingPhotos = true }
            Button("Choose a file", systemImage: "folder") { isChoosingFile = true }
        } label: {
            SettingsRow("Add a scan") {
                if isAdding {
                    ProgressView()
                } else {
                    Image(systemName: "plus")
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(Color.bone)
            .contentShape(Rectangle())
        }
        .disabled(isAdding)
    }

    private var attachments: [DocumentAttachment] {
        (document.attachments ?? []).sorted { $0.createdAt < $1.createdAt }
    }

    // Away from the front, such as in the app switcher, a locked kind of scan is not drawn.
    private var isCovered: Bool {
        locksScans && scenePhase != .active
    }

    private static func content(of items: [PhotosPickerItem]) async throws -> [AttachmentContent] {
        var contents: [AttachmentContent] = []
        for item in items {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw AttachmentContent.Failure.unreadable }
            contents.append(try await AttachmentContent.image(data))
        }
        return contents
    }

    private func add(_ load: @escaping () async throws -> [AttachmentContent]) {
        isAdding = true
        failure = nil
        Task {
            defer { isAdding = false }
            do {
                let contents = try await load()
                // The document can be deleted while a large photo is still loading.
                guard !document.isDeleted, document.modelContext != nil else { return }
                try document.add(contents, in: modelContext)
            } catch let error as AttachmentContent.Failure {
                failure = error.message
            } catch {
                failure = "The scan could not be added."
            }
        }
    }

    private func delete(_ attachment: DocumentAttachment) {
        modelContext.delete(attachment)
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            failure = "The scan could not be deleted."
        }
    }
}

extension BikeDocument {
    func add(_ contents: [AttachmentContent], in context: ModelContext) throws {
        for content in contents {
            let attachment = DocumentAttachment(kind: content.kind, data: content.data)
            context.insert(attachment)
            attachment.document = self
        }
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}

private struct AttachmentThumbnail: View {
    private static let maximumPixels = 400

    let attachment: DocumentAttachment
    let isCovered: Bool

    @State private var image: CGImage?

    var body: some View {
        RoundedRectangle(cornerRadius: KestrelRadius.tile, style: .continuous)
            .fill(Color.boxRaised)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image, !isCovered {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: attachment.kind == .pdf ? "doc.richtext" : "photo")
                        .foregroundStyle(Color.boneSecondary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: KestrelRadius.tile, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: KestrelRadius.tile, style: .continuous))
            .task(id: attachment.id) {
                guard let data = attachment.data else { return }
                image = await AttachmentContent.thumbnail(of: attachment.kind, data: data, maximumPixels: Self.maximumPixels)
            }
    }
}
