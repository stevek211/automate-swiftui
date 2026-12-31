import Foundation

struct ServiceLog: Identifiable, Hashable, Codable {
    let id: UUID
    var vehicleId: UUID
    var name: String
    var date: Date
    var mileage: Int
    var cost: Double
    var shop: String?
    var notes: String?
    var category: ServiceCategory
    /// The receipt photo saved with this service, as a document in the
    /// vehicle's Documents. Every service in one visit shares the same receipt.
    var receiptDocumentId: UUID?
    /// The scheduled visit this was logged for (22,500), however early or late it was done.
    /// nil when it wasn't logged from one, or was saved before this was kept.
    var scheduledMileage: Int?
    /// The details were read from a receipt, not typed in. nil means typed in.
    var isFromReceiptScan: Bool?
    /// This service's part of the receipt's tax, fees or discount. Already included in `cost`,
    /// so spending adds up to what was paid.
    var otherCharges: Double?
    /// The name in the service plan, kept when the owner renames a service logged from it, so it
    /// still counts toward that visit. nil when it hasn't been renamed.
    var scheduledName: String?

    /// What to look this service up by in the service plan.
    var planName: String { scheduledName ?? name }

    /// Changes the name the owner sees. The category follows the new name, except that a service
    /// from the plan keeps its category when the new name doesn't suggest one.
    mutating func rename(to newName: String) {
        guard newName != name else { return }
        let original = planName
        name = newName
        let inferred = ServiceCategory.inferred(from: newName)
        if scheduledMileage == nil {
            category = inferred
        } else {
            scheduledName = newName == original ? nil : original
            if inferred != .general { category = inferred }
        }
    }

    /// Shop name on the estimated records created from the add-car questions.
    static let baselineShop = "AutoGuard Baseline"

    /// An estimate from the add-car questions, not a service the user logged.
    /// Feeds the service plan, but isn't real spending.
    var isBaselineEstimate: Bool { shop == Self.baselineShop }

    // What an answer from the owner is based on, kept in `notes`.
    static let roughAnswerNote = "Status: known"
    static let exactAnswerNote = "Status: exact"
    static let neverDoneNote = "Status: never"

    /// The owner gave the mileage itself, not a rough time.
    var isExactAnswer: Bool { isBaselineEstimate && notes == Self.exactAnswerNote }
    /// The owner said it hasn't been done. An answer, not a service.
    var isNeverDone: Bool { isBaselineEstimate && notes == Self.neverDoneNote }

    // How the Log Service sheet records an inspection in `notes`.
    static let notCheckedNote = "Not checked"
    static let checkedNotePrefix = "Checked — "
}

enum ServiceCategory: String, Codable, CaseIterable, Identifiable {
    case oil = "Oil"
    case brakes = "Brakes"
    case tires = "Tires"
    case battery = "Battery"
    case transmission = "Transmission"
    case filters = "Filters"
    case cooling = "Cooling"
    case electrical = "Electrical"
    case fluids = "Fluids"
    case general = "General"
    case inspection = "Inspection"
    case other = "Other"

    var id: String { rawValue }

    /// The category a service-plan item belongs to ("oil", "Tires"), matched
    /// case-insensitively; nil when the plan uses a name we don't have.
    static func fromPlanCategory(_ raw: String) -> ServiceCategory? {
        let lower = raw.lowercased()
        return allCases.first { $0.rawValue.lowercased() == lower }
    }

    /// Best guess from a service's name, e.g. "Oil & Filter Change" → .oil.
    static func inferred(from name: String) -> ServiceCategory {
        let text = name.lowercased()
        if text.contains("oil") { return .oil }
        if text.contains("brake") { return .brakes }
        if text.contains("tire") || text.contains("wheel") || text.contains("alignment") { return .tires }
        if text.contains("battery") { return .battery }
        if text.contains("transmission") || text.contains("cvt") { return .transmission }
        if text.contains("filter") { return .filters }
        if text.contains("coolant") || text.contains("ac service") || text.contains("a/c") { return .cooling }
        if text.contains("spark") || text.contains("wiper") { return .electrical }
        if text.contains("fluid") { return .fluids }
        if text.contains("inspect") { return .inspection }
        return .general
    }

    var iconName: String {
        switch self {
        case .oil: return "drop.fill"
        case .brakes: return "brake.signal"
        case .tires: return "tire"
        case .battery: return "battery.100percent"
        case .transmission: return "gearshape.2.fill"
        case .filters: return "air.purifier.fill"
        case .cooling: return "thermometer.snowflake"
        case .electrical: return "bolt.fill"
        case .fluids: return "drop.fill"
        case .general: return "wrench.and.screwdriver.fill"
        case .inspection: return "magnifyingglass"
        case .other: return "ellipsis.circle.fill"
        }
    }
}
