import Foundation

/// Looks up a Toyota's maintenance schedule in our own table, filled from Toyota's
/// Warranty & Maintenance Guides. Returns nil whenever the table can't answer with
/// confidence (car not listed, no connection, slow reply) so the caller can search instead.
enum ToyotaScheduleService {

    struct Item: Decodable {
        var name: String
        var action: String
        let type: String
        let interval_miles: Int?
        let interval_months: Int?
        let first_due_miles: Int?
        let first_due_months: Int?
        let subsequent_interval_miles: Int?
        let subsequent_interval_months: Int?
        let severe_only: Bool?
        let severe_condition: String?
        let category: String
        var notes: String?
        /// Which cars the guide limits this to, e.g. "2GR-FKS engine only", "4WD".
        let applies_to: String?
        /// Which cars it excludes, e.g. ["2GR-FKS engine only"].
        let not_for: [String]?
        /// The guide's boxed note: change the oil at this visit too, but only if the last
        /// change didn't use one of these grades.
        let only_if_last_oil_not: [OilGrade]?

        var isConditional: Bool { only_if_last_oil_not != nil }
    }

    struct OilGrade: Decodable {
        let grade: String
        let engine: String?
    }

    struct Guide {
        let model: String
        let sourceName: String
        let sourceURL: String?
        let items: [Item]
    }

    /// What we know about this car's powertrain. nil means "don't know".
    struct Powertrain {
        var engineCode: String?
        var isHybrid: Bool?
        var isPlugIn = false
        var isAllWheelDrive: Bool?
    }

    static func handles(_ vehicle: Vehicle) -> Bool {
        vehicle.make.trimmingCharacters(in: .whitespaces).lowercased() == "toyota"
    }

    static func schedule(for vehicle: Vehicle) async -> Guide? {
        guard handles(vehicle) else { return nil }
        do {
            async let decoded = decodeVIN(vehicle.vin)
            let models = try await fetchModels(year: vehicle.year)
            let powertrain = powertrain(for: vehicle, decoded: await decoded)
            guard let model = matchModel(for: vehicle, powertrain: powertrain, in: models) else {
                print("🔧 [ToyotaTable] No guide for \(vehicle.fullDisplayName)")
                return nil
            }
            guard let row = try await fetchRow(year: vehicle.year, model: model) else { return nil }
            let items = row.maintenance_items.compactMap { fit($0, to: powertrain) }
            guard !items.isEmpty else { return nil }
            return Guide(
                model: model,
                sourceName: row.source_name ?? "\(vehicle.year) Toyota \(model) Warranty & Maintenance Guide",
                sourceURL: row.source_url,
                items: withoutRepeats(items)
            )
        } catch {
            print("🔧 [ToyotaTable] Lookup failed: \(error.localizedDescription)")
            ErrorReporter.report(error, "Toyota's schedule couldn't be fetched", feature: .schedule)
            return nil
        }
    }

    // MARK: - Matching the car to a guide

    /// Toyota prints separate guides for gas and hybrid versions, so the wrong pick would
    /// give the wrong schedule. No exact match means nil, never the nearest model.
    static func matchModel(for vehicle: Vehicle, powertrain: Powertrain, in models: [String]) -> String? {
        var base = vehicle.model.lowercased()
            .replacingOccurrences(of: "\\(.*?\\)", with: "", options: .regularExpression)
        for word in ["toyota", "plug-in", "hybrid", "prime", "phev", "i-force max", "4wd", "awd", "2wd"] {
            base = base.replacingOccurrences(of: word, with: " ")
        }
        base = key(base)
        if base == "grsupra" { base = "supra" }
        if base == "corolla", vehicle.bodyStyle == "Hatchback" { base = "corollahatchback" }

        func find(_ name: String) -> String? { models.first { key($0) == name } }

        if powertrain.isPlugIn {
            return find(base + "prime") ?? find(base + "pluginhybrid")
        }
        if powertrain.isHybrid ?? isHybridOnly(base, year: vehicle.year) {
            if let hybrid = find(base + "hybrid") { return hybrid }
            // Models sold only as a hybrid are listed under their plain name.
            return isHybridOnly(base, year: vehicle.year) ? find(base) : nil
        }
        return find(base)
    }

    private static func key(_ name: String) -> String {
        name.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private static func isHybridOnly(_ base: String, year: Int) -> Bool {
        switch base {
        case "prius", "priusc", "priusv": return true
        case "sienna", "venza": return year >= 2021
        case "sequoia", "crown", "crownsignia": return year >= 2023
        case "landcruiser": return year >= 2024
        case "camry": return year >= 2025
        case "rav4": return year >= 2026
        default: return false
        }
    }

    /// Truck trims Toyota only sells with the hybrid engine.
    private static func isHybridOnlyTrim(_ text: String, year: Int) -> Bool {
        func has(_ trims: String...) -> Bool { trims.contains(where: text.contains) }
        if text.contains("tundra") { return year >= 2022 && has("trd pro", "capstone") }
        if text.contains("tacoma") { return year >= 2024 && has("trd pro", "trailhunter") }
        if text.contains("4runner") { return year >= 2025 && has("trd pro", "trailhunter", "platinum") }
        return false
    }

    // MARK: - Engine, hybrid and drivetrain

    static func powertrain(for vehicle: Vehicle, decoded: Powertrain?) -> Powertrain {
        var result = decoded ?? Powertrain()
        let text = "\(vehicle.model) \(vehicle.trim ?? "")".lowercased()
        // The name the owner picked is explicit, so it wins over a blank in the VIN data.
        if ["prime", "plug-in", "phev"].contains(where: text.contains) {
            result.isPlugIn = true
            result.isHybrid = true
        } else if text.contains("hybrid") || text.contains("i-force max") || isHybridOnlyTrim(text, year: vehicle.year) {
            result.isHybrid = true
        }
        if result.isAllWheelDrive == nil {
            if ["awd", "4wd", "4x4"].contains(where: text.contains) { result.isAllWheelDrive = true }
            if ["2wd", "fwd", "rwd", "4x2"].contains(where: text.contains) { result.isAllWheelDrive = false }
        }
        return result
    }

    private struct VINResponse: Decodable {
        struct Result: Decodable {
            let EngineModel: String?
            let ElectrificationLevel: String?
            let DriveType: String?
        }
        let Results: [Result]
    }

    private static func decodeVIN(_ vin: String?) async -> Powertrain? {
        guard let vin = vin?.trimmingCharacters(in: .whitespaces).uppercased(), vin.count == 17,
              vin.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
              let url = URL(string: "https://vpic.nhtsa.dot.gov/api/vehicles/decodevinvalues/\(vin)?format=json"),
              let data = try? await get(URLRequest(url: url, timeoutInterval: 8)),
              let result = try? JSONDecoder().decode(VINResponse.self, from: data).Results.first
        else { return nil }
        return powertrain(
            engineModel: result.EngineModel ?? "",
            electrification: result.ElectrificationLevel ?? "",
            driveType: result.DriveType ?? ""
        )
    }

    static func powertrain(engineModel: String, electrification: String, driveType: String) -> Powertrain {
        var result = Powertrain()
        let codes = engineCodes(in: engineModel)
        if codes.count == 1 { result.engineCode = codes[0] }
        let level = electrification.uppercased()
        if level.contains("PHEV") { result.isPlugIn = true }
        // A blank level is not proof of a gas car, so only a hybrid is ever recorded.
        if level.contains("HEV") { result.isHybrid = true }
        let drive = driveType.uppercased()
        if ["AWD", "4WD", "4X4"].contains(where: drive.contains) {
            result.isAllWheelDrive = true
        } else if ["4X2", "FWD", "RWD", "2WD"].contains(where: drive.contains) {
            result.isAllWheelDrive = false
        }
        return result
    }

    private static func engineCodes(in text: String) -> [String] {
        let text = text.uppercased().replacingOccurrences(of: "VALVEMATIC", with: "2ZR-FAE")
        return text.matches(of: /[A-Z0-9]{3,4}-[A-Z]{2,4}/).map { String($0.output) }
    }

    // MARK: - Fitting guide items to this car

    /// Drops an item the guide says isn't for this car. When we can't tell, keeps it with
    /// the condition in its name, so the owner sees "Spark plugs (3.5L V6 only)".
    static func fit(_ item: Item, to car: Powertrain) -> Item? {
        var item = item
        let name = item.name.lowercased()
        // Admin steps, not services.
        if item.action == "reset" || name.contains("floor mat") { return nil }

        // Remarks about gaps in the printed log are for us, not the owner.
        if item.notes?.hasPrefix("The guide does not list") == true {
            item.notes = item.notes?.components(separatedBy: " miles.").dropFirst().joined(separator: " miles.")
                .trimmingCharacters(in: .whitespaces)
            if item.notes?.isEmpty == true { item.notes = nil }
        }
        if let grades = item.only_if_last_oil_not {
            item.notes = "Only if your last oil change didn't use \(oilName(grades, engine: car.engineCode))"
        }

        var labels: [String] = []

        if let rule = item.applies_to {
            let lower = rule.lowercased()
            // Extra fuel additive for island fuel; not part of the mainland schedule.
            if ["hawaii", "island", "puerto rico", "saipan", "samoa"].contains(where: lower.contains) { return nil }
            let codes = engineCodes(in: rule)
            if !codes.isEmpty {
                if let engine = car.engineCode {
                    if !codes.contains(engine) { return nil }
                } else {
                    labels.append(codes.map { engineName($0) }.joined(separator: "/") + " only")
                }
            }
            if lower.contains("4wd") || lower.contains("awd") {
                if car.isAllWheelDrive == false { return nil }
                if car.isAllWheelDrive == nil { labels.append(lower.contains("4wd") ? "4WD only" : "AWD only") }
            }
            if lower.contains("if applicable") || lower.contains("if equipped") { labels.append("if equipped") }
            if lower.contains("except for off-road package") { labels.append("except off-road package") }
        }

        for rule in item.not_for ?? [] {
            for code in engineCodes(in: rule) {
                if let engine = car.engineCode {
                    if engine == code { return nil }
                } else {
                    labels.append("except \(engineName(code))")
                }
            }
            let lower = rule.lowercased()
            if lower.contains("4wd") || lower.contains("awd") {
                if car.isAllWheelDrive == true { return nil }
                if car.isAllWheelDrive == nil { labels.append("except AWD") }
            }
        }

        // The app has no "tighten" or "lubricate" action, so say it in the name.
        let verbs = ["torque": "Tighten", "tighten": "Tighten", "lubricate": "Lubricate", "add": "Add", "fill": "Fill"]
        if let verb = verbs[item.action] {
            item.name = verb + " " + item.name.prefix(1).lowercased() + item.name.dropFirst()
            item.action = "perform"
        }
        if item.action == "rotate", name == "tires" { item.name = "Tire rotation" }
        if !labels.isEmpty { item.name += " (\(labels.joined(separator: ", ")))" }
        return item
    }

    /// "0W-20 oil", or every option with its engine when we don't know which one this car has.
    private static func oilName(_ grades: [OilGrade], engine: String?) -> String {
        if grades.contains(where: { $0.grade == "recommended" }) { return "the oil recommended in your owner's manual" }
        let mine = grades.filter { $0.engine == nil || $0.engine == engine }
        return (mine.isEmpty ? grades : mine).map { option in
            guard mine.isEmpty, let code = option.engine else { return option.grade }
            return "\(option.grade) (\(engineName(code)))"
        }.joined(separator: " or ") + " oil"
    }

    private static func engineName(_ code: String) -> String {
        switch code {
        case "2GR-FKS": return "3.5L V6"
        case "T24A-FTS": return "2.4L turbo"
        case "A25A-FKS", "A25A-FXS": return "2.5L"
        case "M20A-FKS": return "2.0L"
        case "2ZR-FAE": return "1.8L Valvematic"
        default: return code
        }
    }

    /// Two engines can share an interval ("2.4L turbo only" and "except 2.4L turbo", both
    /// every 60,000). Together they cover every car, so show the service once.
    private static func withoutRepeats(_ items: [Item]) -> [Item] {
        func plain(_ name: String) -> String {
            name.replacingOccurrences(of: " \\((except )?[^()]*?( only)?\\)$", with: "", options: .regularExpression)
        }
        func coverEveryCar(_ a: String, _ b: String) -> Bool {
            [a, b].contains { $0 == plain($0) || $0.contains("(except ") }
        }
        var result: [Item] = []
        for item in items {
            if let i = result.firstIndex(where: {
                plain($0.name) == plain(item.name) && coverEveryCar($0.name, item.name) && $0.action == item.action && $0.type == item.type
                    && $0.first_due_miles == item.first_due_miles && $0.interval_miles == item.interval_miles
                    && $0.subsequent_interval_miles == item.subsequent_interval_miles
                    && ($0.severe_only ?? false) == (item.severe_only ?? false)
            }) {
                result[i].name = plain(item.name)
            } else {
                result.append(item)
            }
        }
        // "Cabin air filter" can be both inspected and replaced. Lists that show only the
        // name need to tell the two apart.
        let replaced = Set(result.filter { $0.action == "replace" }.map { plain($0.name) })
        for i in result.indices where result[i].action == "inspect" {
            let base = plain(result[i].name)
            guard replaced.contains(base) else { continue }
            result[i].name = base + " inspection" + result[i].name.dropFirst(base.count)
        }
        return result
    }

    // MARK: - Table

    private struct ModelRow: Decodable { let model: String }
    private struct ScheduleRow: Decodable {
        let maintenance_items: [Item]
        let source_name: String?
        let source_url: String?
    }

    private static func fetchModels(year: Int) async throws -> [String] {
        try await rows([ModelRow].self, select: "model", filters: ["year": "eq.\(year)"]).map(\.model)
    }

    private static func fetchRow(year: Int, model: String) async throws -> ScheduleRow? {
        try await rows(
            [ScheduleRow].self, select: "maintenance_items,source_name,source_url",
            filters: ["year": "eq.\(year)", "model": "eq.\(model)"]
        ).first
    }

    private static func rows<T: Decodable>(_ type: T.Type, select: String, filters: [String: String]) async throws -> T {
        var url = URLComponents(
            url: SupabaseConfig.url.appendingPathComponent("rest/v1/oem_maintenance_schedules"),
            resolvingAgainstBaseURL: false
        )!
        url.queryItems = [
            URLQueryItem(name: "select", value: select),
            URLQueryItem(name: "make", value: "eq.Toyota"),
            // Rows from an older import have no interval data.
            URLQueryItem(name: "maintenance_items", value: "not.is.null")
        ] + filters.map { URLQueryItem(name: $0.key, value: $0.value) }
        // Short wait: a slow table should hand over to the search, not hold up setup.
        var request = URLRequest(url: url.url!, timeoutInterval: 8)
        request.setValue(SupabaseConfig.publicKey, forHTTPHeaderField: "apikey")
        return try JSONDecoder().decode(type, from: try await get(request))
    }

    private static func get(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
}
