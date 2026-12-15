import Foundation

public enum DocumentKind: String, Hashable, Sendable, CaseIterable {
    case puc
    case insurance
    case custom
}

// One bike document as the calculations, reminders and exports see it. It deliberately has no reference number,
// provider, notes text or scan, so none of them can reach a notification, a log or an export from here.
public struct DocumentRecord: Hashable, Sendable, Identifiable {
    public static let untitled = "Document"

    public var id: UUID
    public var kind: DocumentKind
    public var customName: String?
    public var expiryDate: Date
    public var issueDate: Date?
    public var cost: Double?
    public var hasNotes: Bool
    public var remindersEnabled: Bool
    public var isArchived: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        kind: DocumentKind,
        customName: String? = nil,
        expiryDate: Date,
        issueDate: Date? = nil,
        cost: Double? = nil,
        hasNotes: Bool = false,
        remindersEnabled: Bool = true,
        isArchived: Bool = false,
        createdAt: Date
    ) {
        self.id = id
        self.kind = kind
        self.customName = customName
        self.expiryDate = expiryDate
        self.issueDate = issueDate
        self.cost = cost
        self.hasNotes = hasNotes
        self.remindersEnabled = remindersEnabled
        self.isArchived = isArchived
        self.createdAt = createdAt
    }

    public var title: String {
        Self.title(kind: kind, customName: customName)
    }

    public static func title(kind: DocumentKind, customName: String?) -> String {
        switch kind {
        case .puc: return "PUC"
        case .insurance: return "Insurance"
        case .custom:
            let name = ServiceNames.tidy(customName ?? "")
            return name.isEmpty ? untitled : name
        }
    }

    // The day the cost counts on: the issue date, or the day it was entered when there is none or it is later.
    public var costDate: Date {
        min(issueDate ?? createdAt, createdAt)
    }
}

extension Sequence where Element == DocumentRecord {
    // The first to expire comes first.
    public func byExpiry() -> [DocumentRecord] {
        sorted { ($0.expiryDate, $0.createdAt) < ($1.expiryDate, $1.createdAt) }
    }
}
