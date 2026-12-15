import CoreTransferable
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

// Turns what the rider picked into what is stored. Images are scaled down and saved again as JPEG, which also
// drops their location and camera details. PDFs are kept as they are. Contents are never logged or read.
nonisolated struct AttachmentContent: Hashable, Sendable {
    static let maximumImagePixels = 1600
    static let jpegQuality = 0.8
    static let maximumPDFBytes = 10_000_000

    enum Failure: Error, Equatable {
        case tooLarge
        case unreadable

        var message: String {
            switch self {
            case .tooLarge:
                "This PDF is too large. Kestrel keeps PDFs of up to \(AttachmentContent.maximumPDFBytes / 1_000_000) MB."
            case .unreadable:
                "Kestrel could not read this file."
            }
        }
    }

    let kind: DocumentAttachment.Kind
    let data: Data

    @concurrent
    static func image(_ data: Data) async throws(Failure) -> AttachmentContent {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = scaled(source, to: maximumImagePixels),
              let jpeg = jpeg(image) else { throw .unreadable }
        return AttachmentContent(kind: .image, data: jpeg)
    }

    @concurrent
    static func file(at url: URL) async throws(Failure) -> AttachmentContent {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer {
            if isScoped {
                url.stopAccessingSecurityScopedResource()
            }
        }
        let values = try? url.resourceValues(forKeys: [.contentTypeKey, .fileSizeKey])
        let isPDF = values?.contentType?.conforms(to: .pdf) ?? (url.pathExtension.lowercased() == "pdf")
        if isPDF, let size = values?.fileSize, size > maximumPDFBytes { throw .tooLarge }
        guard let data = try? Data(contentsOf: url) else { throw .unreadable }
        return isPDF ? try pdf(data) : try await image(data)
    }

    static func pdf(_ data: Data) throws(Failure) -> AttachmentContent {
        guard data.count <= maximumPDFBytes else { throw .tooLarge }
        guard PDFDocument(data: data) != nil else { throw .unreadable }
        return AttachmentContent(kind: .pdf, data: data)
    }

    @concurrent
    static func thumbnail(of kind: DocumentAttachment.Kind, data: Data, maximumPixels: Int) async -> CGImage? {
        switch kind {
        case .image:
            return CGImageSourceCreateWithData(data as CFData, nil).flatMap { scaled($0, to: maximumPixels) }
        case .pdf:
            let size = CGSize(width: maximumPixels, height: maximumPixels)
            return PDFDocument(data: data)?.page(at: 0)?.thumbnail(of: size, for: .cropBox).cgImage
        }
    }

    // Never larger than the original.
    private static func scaled(_ source: CGImageSource, to maximumPixels: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumPixels,
        ] as CFDictionary)
    }

    private static func jpeg(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: jpegQuality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}

// One scan for the share sheet, handed over directly so Kestrel leaves no copy in its temporary folder.
nonisolated struct SharedAttachment: Transferable {
    let kind: DocumentAttachment.Kind
    let data: Data
    let title: String

    var fileName: String {
        let name = title.components(separatedBy: CharacterSet(charactersIn: "/\\:")).joined(separator: "-")
        return "\(name).\(kind == .pdf ? "pdf" : "jpg")"
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .pdf) { $0.data }
            .suggestedFileName { $0.fileName }
            .exportingCondition { $0.kind == .pdf }
        DataRepresentation(exportedContentType: .jpeg) { $0.data }
            .suggestedFileName { $0.fileName }
            .exportingCondition { $0.kind == .image }
    }
}
