import PDFKit
import SwiftUI

// One scan, full screen. Images are shown as a one-page PDF, so both kinds zoom and scroll the same way.
struct AttachmentViewer: View {
    let file: SharedAttachment
    // True while the scan must not be seen, such as in the app switcher.
    let isCovered: Bool
    let delete: () -> Void

    @State private var isConfirmingDelete = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                if !isCovered {
                    AttachmentPages(file: file)
                        .ignoresSafeArea(edges: .bottom)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.background)
            .navigationTitle(file.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: file, preview: SharePreview(file.fileName))
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Delete scan", systemImage: "trash") {
                        isConfirmingDelete = true
                    }
                    .confirmationDialog("Delete this scan?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                        Button("Delete scan", role: .destructive) {
                            dismiss()
                            delete()
                        }
                    } message: {
                        Text("This cannot be undone.")
                    }
                }
            }
        }
    }
}

private struct AttachmentPages: UIViewRepresentable {
    let file: SharedAttachment

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.backgroundColor = .clear
        view.autoScales = true
        view.document = document
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}

    private var document: PDFDocument? {
        switch file.kind {
        case .pdf:
            return PDFDocument(data: file.data)
        case .image:
            guard let image = UIImage(data: file.data), let page = PDFPage(image: image) else { return nil }
            let document = PDFDocument()
            document.insert(page, at: 0)
            return document
        }
    }
}
