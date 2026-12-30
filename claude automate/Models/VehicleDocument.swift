import Foundation

/// A file (photo or PDF) the user attached to one of their cars.
/// The file itself lives on disk; see `VehicleDocumentFiles`.
struct VehicleDocument: Identifiable, Hashable, Codable {
    let id: UUID
    var vehicleId: UUID
    var title: String
    var category: DocumentCategory
    var kind: Kind
    /// File name inside the documents folder (e.g. "<id>.pdf").
    var fileName: String
    var addedAt: Date
    /// Receipts only: the day the service was done. nil when it isn't known.
    var serviceDate: Date?

    enum Kind: String, Codable {
        case image, pdf
    }

    /// Receipts used to be saved with the date in their name, "QuickLube · Jan 27, 2026".
    /// Moves it out of the name, so older receipts match new ones.
    func separatingServiceDate() -> VehicleDocument {
        guard category == .receipts, serviceDate == nil,
              let separator = title.range(of: " · ", options: .backwards) else { return self }
        let name = title[..<separator.lowerBound].trimmingCharacters(in: .whitespaces)
        let dateText = String(title[separator.upperBound...])
        // The phone may have been set to another region since; English is the likeliest one.
        let date = [Locale.current, Locale(identifier: "en_US")].lazy.compactMap { locale in
            try? Date(dateText, strategy: Date.FormatStyle(locale: locale).month(.abbreviated).day().year().parseStrategy)
        }.first
        guard !name.isEmpty, let date else { return self }
        var document = self
        document.title = name
        document.serviceDate = date
        return document
    }
}

enum DocumentCategory: String, Codable, CaseIterable, Identifiable {
    case receipts = "Receipts"
    case insurance = "Insurance"
    case registration = "Registration"
    case other = "Other"

    var id: String { rawValue }

    /// Label for the button that adds one while this category is showing.
    var addLabel: String {
        switch self {
        case .receipts: return "Add a receipt"
        case .insurance: return "Add insurance"
        case .registration: return "Add registration"
        case .other: return "Add a document"
        }
    }

    /// Shown in place of the list when this category has nothing in it.
    var emptyMessage: String {
        switch self {
        case .receipts: return "No receipts yet"
        case .insurance: return "No insurance yet"
        case .registration: return "No registration yet"
        case .other: return "No other documents yet"
        }
    }

    var iconName: String {
        switch self {
        case .receipts: return "doc-icon-receipts"
        case .insurance: return "doc-icon-insurance"
        case .registration: return "doc-icon-registration"
        case .other: return "doc-icon-other"
        }
    }
}

/// Reads and writes the files behind `VehicleDocument`s.
/// Files go in Documents/vehicle_documents/<user or "guest">/.
enum VehicleDocumentFiles {
    static func folder(for userId: UUID?) -> URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("vehicle_documents", isDirectory: true)
            .appendingPathComponent(userId?.uuidString ?? "guest", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    static func url(for document: VehicleDocument, userId: UUID?) -> URL {
        folder(for: userId).appendingPathComponent(document.fileName)
    }

    /// Writes `data` for a new document and returns its file name.
    static func write(_ data: Data, id: UUID, kind: VehicleDocument.Kind, userId: UUID?) throws -> String {
        let name = "\(id.uuidString).\(kind == .pdf ? "pdf" : "jpg")"
        try data.write(to: folder(for: userId).appendingPathComponent(name), options: [.atomic, .completeFileProtection])
        return name
    }

    static func delete(_ document: VehicleDocument, userId: UUID?) {
        try? FileManager.default.removeItem(at: url(for: document, userId: userId))
    }
}
