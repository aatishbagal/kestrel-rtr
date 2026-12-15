import FuelKit
import Foundation
import SwiftData

// A document that belongs to the bike, such as a PUC certificate or an insurance policy. Synced to the rider's
// private iCloud with the rest of the store. Every property has a default or is optional and nothing is unique, as
// CloudKit requires.
@Model
final class BikeDocument {
    var id: UUID = UUID()
    var bikeID: UUID?
    var rawKind: String = DocumentKind.custom.rawValue
    // The rider's own name for a custom document.
    var customName: String?
    var expiryDate: Date = Date.now
    var issueDate: Date?
    var referenceNumber: String?
    var provider: String?
    var cost: Double?
    var notes: String?
    var remindersEnabled: Bool = true
    // Set when a renewal replaced this document. Archived documents are kept.
    var isArchived: Bool = false
    var renewedFromID: UUID?
    var createdAt: Date = Date.now
    @Relationship(deleteRule: .cascade, inverse: \DocumentAttachment.document) var attachments: [DocumentAttachment]?

    init(
        id: UUID = UUID(),
        bikeID: UUID? = nil,
        kind: DocumentKind,
        customName: String? = nil,
        expiryDate: Date,
        issueDate: Date? = nil,
        referenceNumber: String? = nil,
        provider: String? = nil,
        cost: Double? = nil,
        notes: String? = nil,
        remindersEnabled: Bool = true,
        renewedFromID: UUID? = nil,
        createdAt: Date = .now
    ) {
        self.id = id
        self.bikeID = bikeID
        rawKind = kind.rawValue
        self.customName = customName
        self.expiryDate = expiryDate
        self.issueDate = issueDate
        self.referenceNumber = referenceNumber
        self.provider = provider
        self.cost = cost
        self.notes = notes
        self.remindersEnabled = remindersEnabled
        self.renewedFromID = renewedFromID
        self.createdAt = createdAt
    }

    var kind: DocumentKind {
        get { DocumentKind(rawValue: rawKind) ?? .custom }
        set { rawKind = newValue.rawValue }
    }

    var title: String {
        DocumentRecord.title(kind: kind, customName: customName)
    }

    var record: DocumentRecord {
        DocumentRecord(
            id: id,
            kind: kind,
            customName: customName,
            expiryDate: expiryDate,
            issueDate: issueDate,
            cost: cost,
            hasNotes: notes != nil,
            remindersEnabled: remindersEnabled,
            isArchived: isArchived,
            createdAt: createdAt
        )
    }
}

extension BikeDocument {
    // Adds the document that replaces this one and archives this one. Both are kept, and the scans stay with the
    // document they belong to. The reference number is left empty, because a renewal usually has a new one.
    @discardableResult
    func renew(expiryDate: Date, cost: Double?, notes: String?, at date: Date = .now, in context: ModelContext) throws -> BikeDocument {
        let renewed = BikeDocument(
            bikeID: Bike.activeID(in: context),
            kind: kind,
            customName: customName,
            expiryDate: expiryDate,
            provider: provider,
            cost: cost,
            notes: notes,
            remindersEnabled: remindersEnabled,
            renewedFromID: id,
            createdAt: date
        )
        context.insert(renewed)
        isArchived = true
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        return renewed
    }
}

// A scan, photo or PDF of a document. The data is an external file, so CloudKit stores it as an asset in the
// rider's private database. Never exported, logged or read by Kestrel.
@Model
final class DocumentAttachment {
    enum Kind: String {
        case image
        case pdf
    }

    var id: UUID = UUID()
    var document: BikeDocument?
    var rawKind: String = Kind.image.rawValue
    @Attribute(.externalStorage) var data: Data?
    var createdAt: Date = Date.now

    init(id: UUID = UUID(), kind: Kind, data: Data, createdAt: Date = .now) {
        self.id = id
        rawKind = kind.rawValue
        self.data = data
        self.createdAt = createdAt
    }

    var kind: Kind {
        Kind(rawValue: rawKind) ?? .image
    }
}
