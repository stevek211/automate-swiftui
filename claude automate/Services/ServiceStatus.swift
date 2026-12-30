import CryptoKit
import Foundation

/// Works out what a car has due from its schedule, its services and its mileage. Nothing here is
/// saved: every screen asks again, so logging a service or updating the mileage shows at once.
///
/// - Overdue: past the due mileage.
/// - Due soon: in the last 15% of the interval, or the last 500 miles if that's more.
/// - No record: a scheduled mileage has passed and we don't know whether it was done.
/// - On track: everything else.
///
/// Services with no mileage to judge by (time only, or the dashboard decides) get no status.
/// The logbook lists those on their own.
enum ServiceStatus {

    static func items(for vehicle: Vehicle, schedule: [OEMScheduleItemInput], logs: [ServiceLog], sourceLabel: String? = nil) -> [MaintenanceItem] {
        let logs = logs.filter { $0.vehicleId == vehicle.id }
        return itemsThatApply(to: vehicle, in: schedule).enumerated().map { index, entry in
            item(entry, index: index, vehicle: vehicle, logs: logs, advice: advice(for: entry, in: schedule) + (sourceLabel.map { " (\($0).)" } ?? ""))
        }
    }

    /// The schedule without services that have no status, or that this owner's driving rules out.
    private static func itemsThatApply(to vehicle: Vehicle, in schedule: [OEMScheduleItemInput]) -> [OEMScheduleItemInput] {
        let severeConditions = ["Snow", "Dust", "Delivery/Rideshare", "City driving"]
        let isSevere = vehicle.conditions.contains(where: severeConditions.contains) || vehicle.usage.contains("Delivery/Rideshare")
        return schedule.filter { entry in
            // An "only if" rule isn't a service of its own; `advice` adds it to the normal one.
            if entry.conditional == true || entry.isTimeOnly || entry.timing != nil { return false }
            if entry.severeOnly { return isSevere }
            // In severe conditions the shorter severe interval replaces the normal one.
            guard isSevere, let normal = entry.resolvedIntervalMiles else { return true }
            return !schedule.contains {
                $0.severeOnly && $0.name == entry.name && $0.action == entry.action && ($0.resolvedIntervalMiles ?? .max) < normal
            }
        }
    }

    private static func item(
        _ entry: OEMScheduleItemInput, index: Int, vehicle: Vehicle, logs: [ServiceLog], advice: String
    ) -> MaintenanceItem {
        let last = lastDone(entry, in: logs)
        let result = status(of: entry, last: last, mileage: vehicle.mileage)
        return MaintenanceItem(
            id: stableId("\(vehicle.id)|\(index)|\(entry.name)|\(entry.action.rawValue)"),
            vehicleId: vehicle.id, name: entry.name, status: result.status, dueDate: nil, dueMileage: result.due,
            nextScheduledMileage: result.status == .noRecord ? entry.occurrences(around: vehicle.mileage).next : nil,
            description: result.text + advice, estimatedCostLow: 0, estimatedCostHigh: 0,
            category: entry.category, diyDifficulty: 3,
            isEstimate: last.isEstimate, isFromAnswer: last.isFromAnswer, historyName: historyName(for: entry)
        )
    }

    /// What the car needs next, and at what mileage. A service with no record counts at its next
    /// scheduled mileage; without it, logging only spark plugs would put the next service 100,000 miles away.
    static func next(in items: [MaintenanceItem]) -> (item: MaintenanceItem, mileage: Int)? {
        items.compactMap { item in (item.dueMileage ?? item.nextScheduledMileage).map { (item, $0) } }
            .min { $0.1 < $1.1 }
    }

    // MARK: - Status

    private static func status(
        of entry: OEMScheduleItemInput, last: LastDone, mileage: Int
    ) -> (status: MaintenanceStatus, due: Int?, text: String) {
        guard let first = entry.resolvedFirstDueMiles, first > 0 else {
            return (.onTrack, nil, "There's no mileage for this in your car's schedule.")
        }
        let interval = entry.resolvedIntervalMiles
        let typical = entry.usesTypicalInterval
            ? " Your car has no fixed mileage for this, so this is a typical one. Go sooner if your dashboard tells you to." : ""

        let due: Int
        let history: String
        switch last {
        case .at(let miles, let isEstimate, _):
            history = "Last done at \(isEstimate ? "around " : "")\(miles.formatted()) miles\(isEstimate ? ", going by your answer" : "")."
            guard let interval, interval > 0 else { return (.onTrack, nil, history + (entry.typicalMileageNote == nil ? " It's only scheduled once." : "")) }
            // Done long before the first scheduled time: that first time still stands.
            due = miles < first ? max(first, miles + interval) : miles + interval
        case .never:
            history = "You told us this hasn't been done yet."
            due = first
        case .unknown:
            if mileage > first, isRoutineLookOver(entry), let next = entry.occurrences(around: mileage).next {
                return (.onTrack, next, "Shops usually look at this during a visit. Next scheduled at \(next.formatted()) miles.")
            }
            if mileage > first {
                return (.noRecord, nil, "We don't know if this has been done. It was first scheduled at \(first.formatted()) miles." + typical)
            }
            history = "This is the first time it's scheduled."
            due = first
        }

        let left = due - mileage
        let window = max(500, Int(Double(interval ?? first) * 0.15))
        let status: MaintenanceStatus = left < 0 ? .overdue : left <= window ? .dueSoon : .onTrack
        let about = last.isEstimate ? "around " : ""
        return (status, due, history + (left < 0 ? " It was due at " : " Next due at ") + "\(about)\(due.formatted()) miles." + typical)
    }

    /// Guides list a dozen small look-overs (exhaust mounts, steering gear, hoses). Asking about each
    /// would bury the ones that matter, so only brakes and belts are worth checking.
    private static func isRoutineLookOver(_ entry: OEMScheduleItemInput) -> Bool {
        guard isInspection(entry) else { return false }
        let part = parts(in: entry.name).first
        return part != .brakes && part != .driveBelt && part != .timingBelt
    }

    private static func isInspection(_ entry: OEMScheduleItemInput) -> Bool {
        entry.action == .inspect || entry.action == .check
    }

    /// The guide's tip for a service, plus any "only if" rule that can bring it forward.
    private static func advice(for entry: OEMScheduleItemInput, in schedule: [OEMScheduleItemInput]) -> String {
        let rule = schedule.first { $0.conditional == true && $0.name == entry.name && $0.action == entry.action }
        let early = entry.severeOnly ? nil : rule?.note.map {
            "\($0), have it changed at your next 5,000-mile visit instead.".replacingOccurrences(of: "Only if", with: "If")
        }
        return [entry.note, early].compactMap { $0 }.map { " " + $0 }.joined()
    }

    // MARK: - When it was last done

    private enum LastDone {
        /// `isLogged` is false when it comes from an answer.
        case at(Int, isEstimate: Bool, isLogged: Bool)
        case never, unknown

        var isEstimate: Bool {
            if case .at(_, let isEstimate, _) = self { return isEstimate }
            return false
        }

        var isFromAnswer: Bool {
            switch self {
            case .at(_, _, let isLogged): return !isLogged
            case .never: return true
            case .unknown: return false
            }
        }
    }

    /// A service the owner logged beats what they told us in the setup questions, unless it's
    /// clearly an older one (an old receipt added after answering "last month").
    private static func lastDone(_ entry: OEMScheduleItemInput, in logs: [ServiceLog]) -> LastDone {
        let matching = logs.filter { covers($0, entry) }
        let logged = matching.filter { !$0.isBaselineEstimate && $0.mileage > 0 }.max { $0.mileage < $1.mileage }
        let answers = matching.filter(\.isBaselineEstimate)
        // An answer given for this very service later on beats the broader setup question.
        let own = "[Baseline] " + historyName(for: entry)
        let answer = answers.first { $0.name == own } ?? answers.max { $0.mileage < $1.mileage }

        if let logged {
            let isOlder = answer.map {
                !$0.isNeverDone && logged.mileage < $0.mileage && logged.date < $0.date.addingTimeInterval(-90 * 86_400)
            } ?? false
            if !isOlder { return .at(logged.mileage, isEstimate: false, isLogged: true) }
        }
        guard let answer else { return .unknown }
        return answer.isNeverDone ? .never : .at(answer.mileage, isEstimate: !answer.isExactAnswer, isLogged: false)
    }

    /// The name an owner's answer about this service is saved under.
    static func historyName(for entry: OEMScheduleItemInput) -> String {
        isInspection(entry) && !saysInspection(entry.name) ? entry.name + " inspection" : entry.name
    }

    // MARK: - Visits already done

    /// Mileages of the scheduled visits the owner has logged, including ones done early.
    static func visitsDone(_ milestones: [ServicePlanMilestone], logs: [ServiceLog]) -> Set<Int> {
        let logs = logs.filter { !$0.isBaselineEstimate }
        let recorded = Set(logs.compactMap(\.scheduledMileage))
        // Logs that don't say which visit they were for count toward the nearest one with that service.
        let loose = logs.filter { $0.scheduledMileage == nil && $0.mileage > 0 }

        func isMatch(_ log: ServiceLog, _ item: ServicePlanItem) -> Bool {
            // An inspection left at "Not checked" was still part of the visit.
            log.name == item.name || covers(log, name: item.name, action: item.action)
        }
        func isDone(_ item: ServicePlanItem, at mileage: Int) -> Bool {
            let visits = milestones.filter { $0.dueItems.contains { $0.name == item.name && $0.action == item.action } }.map(\.mileage)
            return loose.contains { log in
                visits.min { abs($0 - log.mileage) < abs($1 - log.mileage) } == mileage && isMatch(log, item)
            }
        }
        let matched = loose.isEmpty ? [] : milestones.filter { visit in
            !visit.dueItems.isEmpty && visit.dueItems.allSatisfy { isDone($0, at: visit.mileage) }
        }
        return recorded.union(matched.map(\.mileage))
    }

    /// How many of a visit's items were done. See `servicedItems`.
    static func servicedCount(_ visit: ServicePlanMilestone, logs: [ServiceLog]) -> Int {
        servicedItems(visit, logs: logs).count
    }

    /// The items of a visit that were done, going by the logs from that visit. An inspection
    /// left at "Not checked" doesn't count.
    static func servicedItems(_ visit: ServicePlanMilestone, logs: [ServiceLog]) -> [ServicePlanItem] {
        let done = logs.filter { $0.notes != ServiceLog.notCheckedNote }
        // Logs that don't say which visit they were for are matched more loosely, by category.
        let looseCategories = Set(done.filter { $0.scheduledMileage == nil }.map { $0.category.rawValue.lowercased() })

        return visit.dueItems.filter { item in
            let isInspection = item.action == .inspect || item.action == .check
            // A visit can both replace and inspect the same part, so the name alone isn't enough.
            let isLogged = done.contains {
                $0.planName == item.name && ($0.notes?.hasPrefix(ServiceLog.checkedNotePrefix) == true) == isInspection
            }
            if isLogged { return true }
            if isInspection, logs.contains(where: { $0.planName == item.name && $0.notes == ServiceLog.notCheckedNote }) { return false }
            return looseCategories.contains(item.category.lowercased())
        }
    }

    /// True when `log` counts as having done `entry`.
    static func covers(_ log: ServiceLog, _ entry: OEMScheduleItemInput) -> Bool {
        covers(log, name: entry.name, action: entry.action)
    }

    private static func covers(_ log: ServiceLog, name: String, action: ServiceAction) -> Bool {
        let isInspection = action == .inspect || action == .check
        if log.notes == ServiceLog.notCheckedNote { return false }
        // Looking at a part isn't replacing it. Replacing it does count as looking at it.
        let onlyLooked = log.notes?.hasPrefix(ServiceLog.checkedNotePrefix) == true || saysInspection(log.name)
        if onlyLooked && !isInspection { return false }
        // "Never changed" doesn't mean nobody looked at it.
        if log.isNeverDone && !onlyLooked && isInspection { return false }

        if normalized(log.name) == normalized(name) { return true }
        guard let wanted = parts(in: name).first else { return false }
        // Builds before the air filter question was split saved one answer for both filters.
        if log.isBaselineEstimate, log.name == "[Baseline] Air Filter" { return wanted == .engineAirFilter || wanted == .cabinFilter }
        return parts(in: log.name).contains(wanted)
    }

    private static func saysInspection(_ name: String) -> Bool {
        let name = name.lowercased()
        return (name.contains("inspect") || name.contains("check")) && !name.contains("replac") && !name.contains("change")
    }

    // MARK: - Matching names
    // Guides, our quick-pick list and owners all word the same service differently.

    enum Part: CaseIterable {
        case timingBelt, driveBelt, sparkPlugs, cabinFilter, fuelFilter, engineAirFilter, brakeFluid, coolant
        case transferCase, differential, transmission, engineOil, tireRotation, brakes
    }

    static func parts(in name: String) -> [Part] {
        let n = name.lowercased().replacingOccurrences(of: "-", with: " ")
        func has(_ words: String...) -> Bool { words.contains { n.contains($0) } }
        // "Transmission cooler hoses" isn't the transmission fluid.
        let isBrakeWear = has("brake") && has("pad", "lining", "rotor", "disc", "shoe", "inspection")
        if !isBrakeWear, has("hose", "leak", "connections", "booster", "bolts") { return [] }
        return Part.allCases.filter { part in
            switch part {
            case .timingBelt: has("timing") && has("belt")
            case .driveBelt: has("drive belt", "serpentine", "accessory belt", "poly v belt")
            case .sparkPlugs: has("spark plug")
            case .cabinFilter: has("cabin", "passenger compartment air", "pollen", "microfilter", "climate control air", "air conditioner filter", "air conditioning filter", "a/c filter")
            case .fuelFilter: has("fuel filter")
            case .engineAirFilter: has("air filter", "air cleaner") && (has("engine") || !has("cabin", "passenger", "pollen", "climate", "gauge", "fuel tank"))
            case .brakeFluid: has("brake fluid")
            case .coolant: has("coolant", "antifreeze") && (has("engine coolant") || !has("inverter", "power control", "battery", "intercooler", "generator"))
            case .transferCase: has("transfer")
            case .differential: has("differential")
            case .transmission: has("transmission", "transaxle", "cvt") || (has("gearbox") && !has("steering")) || n.split { !$0.isLetter }.contains("atf")
            case .engineOil:
                has("engine oil", "motor oil", "oil change", "oil & filter", "oil and filter", "oil filter", "oil service") || n == "oil"
            case .tireRotation: has("tire", "tyre", "wheel") && has("rotat")
            case .brakes: isBrakeWear || (has("brake") && !has("fluid", "line and", "lines", "pipe", "parking"))
            }
        }
    }

    /// "[Baseline] Wiper Blades Replacement" → "wiperblades".
    private static func normalized(_ name: String) -> String {
        var name = name.lowercased().replacingOccurrences(of: "[baseline]", with: "")
        for word in ["(if equipped)", "replacement", "inspection", "service", "change", "flush"] {
            name = name.replacingOccurrences(of: word, with: "")
        }
        return name.filter { $0.isLetter || $0.isNumber }
    }

    /// The same service keeps the same id each time, so lists don't redraw.
    private static func stableId(_ text: String) -> UUID {
        let b = Array(Insecure.MD5.hash(data: Data(text.utf8)))
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }
}
