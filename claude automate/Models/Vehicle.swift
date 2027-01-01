import Foundation

struct Vehicle: Identifiable, Hashable, Codable {
    let id: UUID
    var year: Int
    var make: String
    var model: String
    var trim: String?
    var mileage: Int
    var color: String
    var vin: String?
    var healthScore: Int
    var lastService: Date?
    var nextService: Date?
    var maintenanceCurrent: Int
    var maintenanceTotal: Int
    var usage: [String]
    var conditions: [String]
    var annualMileage: String?
    /// When `mileage` was last entered or updated. nil for vehicles saved
    /// before this was tracked (decodes as nil from older persisted data).
    var mileageUpdatedAt: Date? = nil
    /// First tracked reading. Older cars start at their saved reading on the first edit.
    var serviceTrackingStart: Int? = nil

    var logbookTimestamp: String {
        guard let updated = mileageUpdatedAt, let days = daysSinceMileageUpdate() else { return "Update date unknown" }
        if days == 0 && Date.now.timeIntervalSince(updated) < 60 { return "Updated just now" }
        if days < 7 { return "Updated " + (mileageUpdatedAgo() ?? "today") }
        let months = Calendar.current.dateComponents([.month], from: updated, to: .now).month ?? 0
        let count = months > 0 ? months : days / 7
        let unit = months > 0 ? "month" : "week"
        return "Updated \(count) \(unit)\(count == 1 ? "" : "s") ago"
    }

    /// Calendar days since then, so last night counts as 1 this morning. nil when unknown.
    func daysSinceMileageUpdate(now: Date = .now, calendar: Calendar = .current) -> Int? {
        guard let updated = mileageUpdatedAt else { return nil }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: updated), to: calendar.startOfDay(for: now)).day
        return days.map { max(0, $0) }
    }
    /// "today", "yesterday" or "5 days ago". nil when unknown.
    func mileageUpdatedAgo(now: Date = .now, calendar: Calendar = .current) -> String? {
        switch daysSinceMileageUpdate(now: now, calendar: calendar) {
        case nil: nil
        case 0: "today"
        case 1: "yesterday"
        case let days?: "\(days) days ago"
        }
    }
    /// One of `bodyStyleOptions`, from the VIN lookup or the picker. Picks the
    /// right body in the car picture; nil when unknown.
    var bodyStyle: String? = nil
    /// Pickups only: "Regular Cab", "Extended Cab" or "Crew Cab", from the VIN, for the car picture.
    /// nil when never looked up, "" when the VIN doesn't say.
    var cab: String? = nil
    /// e.g. "1.5L 4-cylinder turbo", from the VIN or the setup questions. nil when unknown.
    var engine: String? = nil

    /// Body styles offered in the picker. The first five tell apart bodies of one model;
    /// SUVs, trucks and vans come in one body per model.
    static let bodyStyleOptions = ["Sedan", "Coupe", "Convertible", "Hatchback", "Wagon", "SUV", "Truck", "Van"]

    /// Maps an NHTSA body class ("Sedan/Saloon", "Sport Utility Vehicle (SUV)/Multi-Purpose
    /// Vehicle (MPV)", ...) to one of `bodyStyleOptions`, or nil if none fits.
    static func bodyStyle(fromNHTSA bodyClass: String?) -> String? {
        guard let body = bodyClass?.lowercased(), !body.isEmpty else { return nil }
        if body.contains("convertible") || body.contains("cabriolet") || body.contains("roadster") { return "Convertible" }
        if body.contains("coupe") { return "Coupe" }
        if body.contains("wagon") { return "Wagon" }
        if body.contains("hatchback") || body.contains("liftback") { return "Hatchback" }
        if body.contains("sedan") || body.contains("saloon") { return "Sedan" }
        if body.contains("sport utility") || body.contains("suv") || body.contains("crossover") { return "SUV" }
        if body.contains("pickup") || body.contains("truck") { return "Truck" }
        if body.contains("van") || body.contains("minivan") { return "Van" }
        return nil
    }

    /// Maps an NHTSA cab type ("Crew/Super Crew/Crew Max", "Extra/Super/Quad/Double/King/Extended") to one of ours.
    static func cab(fromNHTSA cabType: String?) -> String? {
        guard let cab = cabType?.lowercased() else { return nil }
        if cab.contains("crew") || cab.contains("mega") { return "Crew Cab" }
        if cab.contains("extra") || cab.contains("extended") { return "Extended Cab" }
        if cab.contains("regular") || cab.contains("standard") { return "Regular Cab" }
        return nil
    }

    /// No engine, so no oil changes. The engine decides when we know it, otherwise the model's name
    /// (the same list as find_schedule.py).
    var isElectric: Bool {
        if let engine = engine?.trimmingCharacters(in: .whitespaces).lowercased(), !engine.isEmpty {
            return engine.hasPrefix("electric")
        }
        return "\(make) \(model)".lowercased().range(of: #"^(tesla|rivian|lucid|polestar) |\b(leaf|ariya|bolt|mach-?e|lightning|ioniq (5|6|9)|ev6|ev9|id\.? ?4|id\.? ?buzz|bz4x|bz|solterra|lyriq|taycan|e-tron|i4|ix|i7|eq[abes]|prologue|(blazer|equinox|silverado|sierra|hummer) ev)\b"#, options: .regularExpression) != nil
    }

    var displayName: String {
        "\(year) \(make) \(model)"
    }

    var fullDisplayName: String {
        if let trim {
            return "\(year) \(make) \(model) \(trim)"
        }
        return displayName
    }
}
