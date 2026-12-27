import Foundation
import Supabase

/// Schedules shared by everyone who has the same car (year, make, model, engine). A car nobody
/// has added before is looked up by our own service, which can take a few minutes, then saved.
/// The app only asks; it never searches or saves a schedule itself.
enum CarScheduleService {

    struct Found: Decodable {
        let source: String // "carmaker" | "neighbor_year" | "dealers" | "none"
        /// Always set when the mileages aren't from this exact car's own guide.
        let label: String?
        let guides: [String: String] // model year → link
        let services: [String: Service]
    }

    struct Service: Decodable {
        let due: String? // "miles" | "months" | "dashboard_reminder" | "not_scheduled" | "unknown"
        let first_miles: Int?
        let every_miles: Int?
        let first_months: Int?
        let every_months: Int?
        /// The longest a guide allows for a service it otherwise leaves to the dashboard.
        var at_least_every_months: Int? = nil
        /// What dealers and car sites say when they don't agree on one mileage: [lowest, highest].
        var range_miles: [Int]? = nil
        let one_time: Bool?
        let dashboard_reminder: Bool?
        let only_if_equipped: String?
        /// Where an oil mileage comes from when the guide has no plain "change it every N miles":
        /// "guide_check" | "guide_math" | "years" | "typical". See find_schedule.py.
        var basis: String? = nil
        let sources: [String]?
    }

    enum Answer {
        case ready(Found)
        case waiting(ScheduleLookup.State)
        case failed
    }

    private struct Reply: Decodable {
        let status: String
        let reason: String?
        let paused: String?
        let service_running: Bool?
        let schedule: Found?
    }

    private struct CarRequest: Encodable {
        let p_year: Int
        let p_make: String
        let p_model: String
        var p_engine: String? = nil
        var p_retry: Bool? = nil
    }

    /// The saved schedule, or where the lookup stands. Asking also puts a new car on the list.
    static func ask(for vehicle: Vehicle, retry: Bool = false) async throws -> Answer {
        let reply: Reply = try await SupabaseManager.client.rpc("request_schedule", params: CarRequest(
            p_year: vehicle.year, p_make: vehicle.make, p_model: vehicle.model,
            p_engine: vehicle.engine ?? "", p_retry: retry
        )).execute().value
        if let found = reply.schedule { return .ready(found) }
        if reply.reason == "daily_limit" { return .waiting(.ownerLimit) }
        // A brand we don't look up: nothing to retry, so treat it as "no schedule found".
        if reply.reason == "make_not_covered" { return .ready(Found(source: "none", label: nil, guides: [:], services: [:])) }
        if reply.status == "failed" { return .failed }
        if reply.paused != nil, reply.status == "queued" { return .waiting(.waitingForTomorrow) }
        return .waiting(reply.service_running == false ? .serviceOff : .looking)
    }

    /// The engines this car was sold with; nil while they're being looked up, empty if we don't know.
    static func engines(for vehicle: Vehicle) async throws -> [String]? {
        try await SupabaseManager.client.rpc("request_engines", params: CarRequest(
            p_year: vehicle.year, p_make: vehicle.make, p_model: vehicle.model
        )).execute().value
    }

    /// The engine to use without asking: the only one sold, or the only one that fits the VIN.
    static func knownEngine(from options: [String], vin vinEngine: String?) -> String? {
        if options.count == 1 { return options[0] }
        guard let vinEngine else { return nil }
        if options.isEmpty || options.contains(vinEngine) { return vinEngine }
        func size(_ text: String) -> String? { text.split(separator: " ").first.map(String.init) }
        let sameSize = options.filter { size($0) == size(vinEngine) }
        return sameSize.count == 1 ? sameSize[0] : nil
    }

    // MARK: - Shape the rest of the app uses

    struct Item {
        let name: String
        let action: String
        let category: String
        let type: String
        var firstMiles: Int? = nil
        var everyMiles: Int? = nil
        var firstMonths: Int? = nil
        var everyMonths: Int? = nil
        var timing: OEMScheduleItemInput.Timing? = nil
        var note: String? = nil
        var typicalMileageNote: String? = nil
        var rangeMiles: [Int]? = nil
    }

    /// Our service keys in the order they're listed, with the app's names.
    private static let known: [(key: String, name: String, action: String, category: String)] = [
        ("engine_oil", "Oil & filter change", "replace", "oil"),
        ("tire_rotation", "Tire rotation", "rotate", "tires"),
        ("brake_inspection", "Brake inspection", "inspect", "brakes"),
        ("cabin_filter", "Cabin air filter", "replace", "filters"),
        ("engine_air_filter", "Engine air filter", "replace", "filters"),
        ("brake_fluid", "Brake fluid", "replace", "fluids"),
        ("transmission_fluid", "Transmission fluid", "replace", "transmission"),
        ("spark_plugs", "Spark plugs", "replace", "ignition"),
        ("coolant", "Engine coolant", "replace", "cooling"),
        ("drive_belt", "Drive belt", "inspect", "belts"),
        ("transfer_case_fluid", "Transfer case fluid", "replace", "transmission"),
        ("differential_fluid", "Differential fluid", "replace", "transmission"),
        ("fuel_filter", "Fuel filter", "replace", "filters"),
        ("timing_belt", "Timing belt", "replace", "belts")
    ]

    static func items(from found: Found, vehicle: Vehicle) -> [Item] {
        known.compactMap { entry in
            let service = found.services[entry.key]
            // Every car with an engine gets an oil change with a mileage, whatever the lookup found.
            if entry.key == "engine_oil" {
                if vehicle.isElectric { return nil }
                if service?.due != "miles" || (service?.every_miles ?? 0) <= 0 {
                    return typicalOilChange(for: vehicle, dashboardDecides: service?.due == "dashboard_reminder")
                }
            }
            guard let service else { return nil }
            var name = entry.name
            var note: String?
            if let equipment = service.only_if_equipped, !equipment.isEmpty {
                name += " (if equipped)"
                note = "Only for cars with: \(equipment)"
            }
            func item(_ type: String) -> Item {
                Item(name: name, action: entry.action, category: entry.category, type: type, note: note)
            }
            switch service.due {
            case "miles":
                guard let first = service.first_miles ?? service.every_miles, first > 0 else { return unsure(item("recurring")) }
                let advice = switch service.basis {
                case "guide_check": "Check the oil life and change the oil if needed. Go sooner if your dashboard tells you to"
                case "typical": typicalOilNote(for: vehicle, dashboardDecides: service.dashboard_reminder == true)
                default: service.dashboard_reminder == true ? "Your dashboard may remind you sooner" : nil as String?
                }
                // Honda and Acura: every such mileage comes from dealers, and says so.
                let isHonda = ["honda", "acura"].contains(vehicle.make.lowercased())
                let typicalNote = service.basis == "typical" && isHonda
                    ? dealerMileageNote(for: vehicle, range: service.range_miles, isOnce: service.one_time == true) : nil
                note = [note, typicalNote ?? advice].compactMap { $0 }.joined(separator: ". ")
                if note?.isEmpty == true { note = nil }
                guard service.one_time != true, let every = service.every_miles, every > 0 else {
                    var once = item("one_time")
                    once.firstMiles = first
                    once.typicalMileageNote = typicalNote
                    once.rangeMiles = service.range_miles
                    return once
                }
                var repeating = item(first == every ? "recurring" : "recurring_after_first")
                repeating.firstMiles = first
                repeating.everyMiles = every
                repeating.typicalMileageNote = typicalNote
                repeating.rangeMiles = service.range_miles
                return repeating
            case "months":
                guard let every = service.every_months ?? service.first_months else { return unsure(item("recurring")) }
                var timed = item("recurring")
                timed.firstMonths = service.first_months
                timed.everyMonths = every
                return timed
            case "dashboard_reminder":
                var reminder = item("recurring")
                reminder.timing = .dashboard
                reminder.everyMonths = service.at_least_every_months
                reminder.rangeMiles = service.range_miles
                return reminder
            case "not_scheduled":
                return nil // the guide doesn't schedule it, so there is nothing to show
            default:
                return unsure(item("recurring"))
            }
        }
    }

    /// The one service we never leave out. Used when nothing gives a mileage; its note says so.
    static func typicalOilChange(for vehicle: Vehicle, dashboardDecides: Bool) -> Item {
        let miles = dashboardDecides ? 7_500 : 5_000 // no reminder that we know of: err on the early side
        return Item(name: "Oil & filter change", action: "replace", category: "oil", type: "recurring",
                    firstMiles: miles, everyMiles: miles, note: typicalOilNote(for: vehicle, dashboardDecides: dashboardDecides))
    }

    private static func typicalOilNote(for vehicle: Vehicle, dashboardDecides: Bool) -> String {
        dashboardDecides
            ? "Typical mileage. \(vehicle.make) lets your dashboard decide, so go sooner if it tells you to"
            : "Typical mileage. We couldn't confirm the exact one for your car, so check your owner's manual"
    }

    /// "Estimate, not from Honda. Dealers say 5,000 to 10,000 miles". For a one-time service the
    /// range is for the changes after the first.
    private static func dealerMileageNote(for vehicle: Vehicle, range: [Int]?, isOnce: Bool) -> String {
        let start = "Estimate, not from \(vehicle.make)"
        guard let range, range.count == 2 else { return start }
        let span = "\(range[0].formatted()) to \(range[1].formatted()) miles"
        return start + (isOnce ? ". After this, most say every \(span)" : ". Dealers say \(span)")
    }

    /// We looked and couldn't settle it: listed as unknown, never given a guessed mileage.
    private static func unsure(_ item: Item) -> Item {
        var item = item
        item.timing = .unknown
        return item
    }

    static func sources(from found: Found, vehicle: Vehicle) -> [OEMScheduleSource] {
        if found.source == "none" {
            return [OEMScheduleSource(type: "none", name: "", url: nil,
                                      label: "We couldn't find a schedule for this car, so only a typical oil change is shown")]
        }
        let pages: [OEMScheduleSource]
        if found.source == "dealers" {
            let urls = Set(found.services.values.flatMap { $0.sources ?? [] }).sorted()
            pages = urls.map {
                OEMScheduleSource(type: "dealer", name: URL(string: $0)?.host?.replacingOccurrences(of: "www.", with: "") ?? $0,
                                  url: $0, label: found.label)
            }
        } else {
            pages = found.guides.sorted { $0.key < $1.key }.map { year, url in
                OEMScheduleSource(type: found.source == "carmaker" ? "official" : "neighbor_year",
                                  name: "\(year) \(vehicle.make) \(vehicle.model) maintenance guide", url: url, label: found.label)
            }
        }
        // The label must never be lost, even if a page list came back empty.
        if pages.isEmpty, let label = found.label { return [OEMScheduleSource(type: found.source, name: label, url: nil, label: label)] }
        return pages
    }
}

/// Where a car's schedule stands while there is none to show. Saved, so a lookup carries on
/// after the app is closed.
struct ScheduleLookup: Codable {
    enum State: String, Codable {
        case looking, serviceOff, notFound, failed
        /// We've spent today's budget for new cars; this one is on the list.
        case waitingForTomorrow
        /// This owner has added as many new cars as one person can today; it isn't on the list yet.
        case ownerLimit
    }
    var state: State = .looking

    var isWaiting: Bool { state != .notFound && state != .failed }
    var isForTomorrow: Bool { state == .waitingForTomorrow || state == .ownerLimit }
}
