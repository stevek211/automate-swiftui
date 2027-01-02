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
        /// Everything else the guide asks for. nil from a server that doesn't send it yet.
        var items: [GuideItem]? = nil
        /// How thoroughly the guide was read. Below `fullFormat`, `items` is missing.
        var format: Int? = nil
    }

    /// From this format on, a schedule lists every item in the guide.
    static let fullFormat = 2

    /// One row of the carmaker's guide that the main services don't already say.
    struct GuideItem: Decodable {
        let name: String
        let action: String
        var service: String? = nil
        let category: String
        let due: String // "miles" | "months" | "oil_change" | "dashboard" | "unknown"
        var first_miles: Int? = nil
        var every_miles: Int? = nil
        var one_time: Bool? = nil
        var first_months: Int? = nil
        var every_months: Int? = nil
        /// Due at every oil change (1), every second one (2), and so on.
        var oil_changes: Int? = nil
        var when: String? = nil
        var severe_only: Bool? = nil
        var only_for: String? = nil
        var if_needed: String? = nil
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
        /// Set when the guide asks for something other than the usual ("replace" the drive belt).
        var action: String? = nil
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
        var conditional: Bool? = nil
        var fromGuide: Bool? = nil
        var when: String? = nil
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
        // Severe-driving rows are saved with the schedule but not listed: they only apply to some
        // owners, and the logbook has no place for them yet.
        let rows = (found.items ?? []).filter { $0.severe_only != true }
        var main = mainServices(from: found, vehicle: vehicle)
        // A main service we couldn't settle gives way to the guide's own row for it.
        func settles(_ row: GuideItem) -> Bool { row.service != nil && row.only_for == nil && row.due != "unknown" }
        for row in rows where settles(row) {
            guard let name = known.first(where: { $0.key == row.service })?.name else { continue }
            if row.service == "engine_oil" {
                guard let index = main.firstIndex(where: { $0.name == name }), found.services["engine_oil"]?.due != "miles",
                      row.due == "miles", let miles = row.every_miles, miles > 0 else { continue }
                main[index] = Item(name: name, action: "replace", category: "oil", type: "recurring", firstMiles: miles, everyMiles: miles)
            } else {
                main.removeAll { $0.name.hasPrefix(name) && $0.timing == .unknown }
            }
        }
        let oil = main.first { $0.category == "oil" && $0.action == "replace" }
        var taken = Set(main.map { nameKey($0.name, $0.action) })
        let extras = rows.filter { $0.service != "engine_oil" }.map { row in
            var item = guideItem(row, oil: oil, vehicle: vehicle)
            // The same part can be both cleaned and adjusted. Logs go by name, so each needs its own.
            if !taken.insert(nameKey(item.name, item.action)).inserted, item.conditional != true {
                item = item.renamed("\(item.name) \(ServiceAction.normalize(item.action).kind.lowercased())")
                taken.insert(nameKey(item.name, item.action))
            }
            return item
        }
        return main + extras
    }

    private static func nameKey(_ name: String, _ action: String) -> String {
        "\(name.lowercased())|\(ServiceAction.normalize(action).isInspection)"
    }

    private static func guideItem(_ row: GuideItem, oil: Item?, vehicle: Vehicle) -> Item {
        func sentence(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }
        let condition = row.only_for.map { text in
            let lower = text.lowercased()
            // Words that only mean "some cars have this part".
            if ["if equipped", "all applicable vehicles", "applicable vehicles", "where fitted", "if so equipped", "if fitted"].contains(lower) {
                return "Only if your car has this"
            }
            return ["if ", "only ", "for ", "when "].contains(where: lower.hasPrefix) ? sentence(text) : "Only for: \(text)"
        }
        let note = [condition, row.if_needed.map(sentence)].compactMap { $0 }.joined(separator: ". ")
        var item = Item(name: sentence(row.name), action: row.action, category: row.category, type: "recurring",
                        note: note.isEmpty ? nil : note, conditional: condition == nil ? nil : true, fromGuide: true)
        switch row.due {
        case "oil_change":
            // Lands on the same visits as the oil change we show, whatever its mileage is based on.
            let count = max(1, row.oil_changes ?? 1)
            if let every = oil?.everyMiles ?? oil?.firstMiles {
                item.everyMiles = every * count
                item.firstMiles = count == 1 ? oil?.firstMiles ?? every : every * count
                return item.firstMiles == item.everyMiles ? item : item.typed("recurring_after_first")
            }
            item.when = count == 1 ? "At every oil change" : "At every \(count) oil changes"
            return unsure(item)
        case "miles":
            guard let first = row.first_miles ?? row.every_miles, first > 0 else { return unsure(item) }
            item.firstMiles = first
            guard row.one_time != true, let every = row.every_miles, every > 0 else { return item.typed("one_time") }
            item.everyMiles = every
            return first == every ? item : item.typed("recurring_after_first")
        case "months":
            guard let every = row.every_months ?? row.first_months, every > 0 else { return unsure(item) }
            item.firstMonths = row.first_months
            item.everyMonths = every
            return item
        default:
            item.when = row.when.map { text in
                // Honda's dashboard shows a code: "B", "4".
                text.count <= 2 ? "Service \(text.uppercased())" : sentence(text)
            }
            item.timing = row.due == "dashboard" ? .dashboard : .unknown
            return item
        }
    }

    private static func mainServices(from found: Found, vehicle: Vehicle) -> [Item] {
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
                Item(name: name, action: service.action ?? entry.action, category: entry.category, type: type, note: note)
            }
            switch service.due {
            case "miles":
                guard let first = service.first_miles ?? service.every_miles, first > 0 else { return unsure(item("recurring")) }
                let advice = switch service.basis {
                case "guide_check": "Check the oil life and change the oil if needed. Go sooner if your dashboard tells you to"
                case "typical": typicalOilNote(for: vehicle, dashboardDecides: service.dashboard_reminder == true)
                // Said once, on the oil change: work due at the same mileage goes along with it.
                default: service.dashboard_reminder == true && (entry.key == "engine_oil" || service.every_miles != found.services["engine_oil"]?.every_miles)
                    ? dashboardNote(every: service.one_time == true ? nil : service.every_miles) : nil as String?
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

    /// The guide sets a longest distance and lets the dashboard ask sooner, so the mileage isn't a target.
    private static func dashboardNote(every miles: Int?) -> String {
        (miles.map { "At most every \($0.formatted()) miles. " } ?? "") + "Go sooner if your dashboard tells you to"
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
            : OEMScheduleItemInput.unconfirmedMileageNote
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

private extension CarScheduleService.Item {
    func typed(_ type: String) -> Self { copy(name: name, type: type) }
    func renamed(_ name: String) -> Self { copy(name: name, type: type) }

    private func copy(name: String, type: String) -> Self {
        .init(name: name, action: action, category: category, type: type, firstMiles: firstMiles, everyMiles: everyMiles,
              firstMonths: firstMonths, everyMonths: everyMonths, timing: timing, note: note,
              typicalMileageNote: typicalMileageNote, rangeMiles: rangeMiles,
              conditional: conditional, fromGuide: fromGuide, when: when)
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
    /// When the person asked, to know how long they waited. nil for lookups saved before this was kept.
    var startedAt: Date? = nil

    var isWaiting: Bool { state != .notFound && state != .failed }
    var isForTomorrow: Bool { state == .waitingForTomorrow || state == .ownerLimit }
}
