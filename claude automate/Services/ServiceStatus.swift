import CryptoKit
import Foundation

/// Works out what a car has due from its schedule, its services and its mileage. Nothing here is
/// saved: every screen asks again, so logging a service or updating the mileage shows at once.
///
/// - Overdue: past the due mileage, or the mileage passed after the car was added with nothing logged.
/// - Due soon: in the last 15% of the interval, or the last 500 miles if that's more.
/// - No record: a scheduled mileage has passed and we don't know whether it was done.
/// - On track: everything else.
///
/// Services with no mileage to judge by (time only, or the dashboard decides) get no status.
/// The logbook lists those on their own.
enum ServiceStatus {

    static func items(for vehicle: Vehicle, schedule: [OEMScheduleItemInput], logs: [ServiceLog], sourceLabel: String? = nil) -> [MaintenanceItem] {
        let logs = logs.filter { $0.vehicleId == vehicle.id }
        // The logbook decides which visits were missed, so Home can't say anything different.
        let logbook = LogbookSchedule(vehicle: vehicle, entries: LogbookSchedule.entries(for: vehicle, in: schedule), logs: logs)
            .dueMileages(at: vehicle.mileage)
        return itemsThatApply(to: vehicle, in: schedule).enumerated().map { index, entry in
            let key = LogbookSchedule.key(entry.name, entry.action)
            return item(entry, index: index, vehicle: vehicle, logs: logs, planned: (logbook.reached[key], logbook.ahead[key]), advice: advice(for: entry, in: schedule) + (sourceLabel.map { " (\($0).)" } ?? ""))
        }
    }

    /// The schedule without services that have no status, or that this owner's driving rules out.
    static func itemsThatApply(to vehicle: Vehicle, in schedule: [OEMScheduleItemInput]) -> [OEMScheduleItemInput] {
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
        _ entry: OEMScheduleItemInput, index: Int, vehicle: Vehicle, logs: [ServiceLog],
        planned: (reached: Int?, ahead: Int?), advice: String
    ) -> MaintenanceItem {
        let last = lastDone(entry, in: logs)
        // A car added exactly at a scheduled mileage hasn't missed that visit.
        let missed = vehicle.mileage > (vehicle.serviceTrackingStart ?? vehicle.mileage) || planned.reached != vehicle.mileage ? planned.reached : nil
        let result = status(of: entry, last: last, mileage: vehicle.mileage, missed: missed, ahead: planned.ahead)
        return MaintenanceItem(
            id: stableId("\(vehicle.id)|\(index)|\(entry.name)|\(entry.action.rawValue)"),
            vehicleId: vehicle.id, name: entry.name, status: result.status, dueDate: nil, dueMileage: result.due,
            nextScheduledMileage: result.status == .noRecord
                ? planned.reached ?? planned.ahead ?? entry.occurrences(around: vehicle.mileage).next : nil,
            description: result.text + advice, estimatedCostLow: 0, estimatedCostHigh: 0,
            category: entry.category, diyDifficulty: 3,
            isEstimate: last.isEstimate, isFromAnswer: last.isFromAnswer,
            isMissed: last.isUnknown && missed != nil && result.status == .overdue, historyName: historyName(for: entry)
        )
    }

    /// What the car needs next, and at what mileage. A service with no record counts at its next
    /// scheduled mileage; without it, logging only spark plugs would put the next service 100,000 miles away.
    static func next(in items: [MaintenanceItem]) -> (item: MaintenanceItem, mileage: Int)? {
        items.compactMap { item in (item.dueMileage ?? item.nextScheduledMileage).map { (item, $0) } }
            .min { $0.1 < $1.1 }
    }

    // MARK: - Status

    /// `missed` and `ahead` are where the logbook has this service, before and after the car's mileage.
    private static func status(
        of entry: OEMScheduleItemInput, last: LastDone, mileage: Int, missed: Int? = nil, ahead: Int? = nil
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
            guard miles >= 0, miles <= Int.max - interval else { return (.onTrack, nil, history) }
            let next = max(first, miles + interval)
            // Left at "Not checked" at a later visit: it comes up again at the one after.
            due = next <= mileage && entry.action.isInspection ? missed ?? ahead ?? next : next
        case .never:
            history = "You told us this hasn't been done yet."
            due = first
        case .unknown where missed != nil:
            history = "We have no record of this being done."
            due = missed ?? first
        case .unknown:
            if mileage > first, isRoutineLookOver(entry), let next = ahead ?? entry.occurrences(around: mileage).next {
                return (.onTrack, next, "Shops usually \(entry.action.isInspection ? "look at" : "do") this during a visit. Next scheduled at \(next.formatted()) miles.")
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
    /// The same goes for small jobs the guide lists, like adjusting the parking brake.
    private static func isRoutineLookOver(_ entry: OEMScheduleItemInput) -> Bool {
        if entry.fromGuide == true, [.adjust, .clean, .lubricate, .tighten, .topUp, .perform].contains(entry.action) { return true }
        guard entry.action.isInspection else { return false }
        let part = parts(in: entry.name).first
        return part != .brakes && part != .driveBelt && part != .timingBelt
    }

    /// The guide's tip for a service, plus any "only if" rule that can bring it forward.
    private static func advice(for entry: OEMScheduleItemInput, in schedule: [OEMScheduleItemInput]) -> String {
        let rule = schedule.first { $0.conditional == true && $0.fromGuide != true && $0.name == entry.name && $0.action == entry.action }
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

        var isUnknown: Bool { if case .unknown = self { true } else { false } }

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
        let matching = logs.filter { log in
            if log.scheduledMileage != nil {
                return log.planName == entry.name && log.notes != ServiceLog.notCheckedNote
                    && (log.notes?.hasPrefix(ServiceLog.checkedNotePrefix) == true) == entry.action.isInspection
            }
            return covers(log, entry)
        }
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
        entry.action.isInspection && !saysInspection(entry.name) ? entry.name + " inspection" : entry.name
    }

    // MARK: - Visits already done

    /// A loose receipt line belongs to one occurrence, even when entered early or late.
    static func visitLogs(_ milestones: [ServicePlanMilestone], logs: [ServiceLog]) -> [Int: [ServiceLog]] {
        var result: [Int: [ServiceLog]] = [:]
        for log in logs where !log.isBaselineEstimate {
            if let scheduled = log.scheduledMileage {
                result[scheduled, default: []].append(log)
            } else if log.mileage > 0 {
                let candidates = milestones.filter { visit in
                    visit.items.contains { item in
                        log.planName == item.name || covers(log, name: item.name, action: item.action)
                    }
                }
                if let match = candidates.min(by: { abs($0.mileage - log.mileage) < abs($1.mileage - log.mileage) }) {
                    result[match.mileage, default: []].append(log)
                }
            }
        }
        return result
    }

    static func visitsDone(_ milestones: [ServicePlanMilestone], logs: [ServiceLog]) -> Set<Int> {
        let grouped = visitLogs(milestones, logs: logs)
        return Set(milestones.compactMap { original in
            guard let lines = grouped[original.mileage] else { return nil }
            let visit = asLogged(original, logs: lines)
            return !visit.dueItems.isEmpty && servicedCount(visit, logs: lines) == visit.dueItems.count ? visit.mileage : nil
        })
    }

    /// Only known completion dates can establish a repeat deadline.
    static func timeDue(_ entry: OEMScheduleItemInput, logs: [ServiceLog], now: Date = .now) -> Bool {
        guard entry.conditional != true, let months = entry.intervalMonths, months > 0,
              let last = logs.filter({ !$0.isBaselineEstimate && covers($0, entry) }).map(\.date).max(),
              let due = Calendar.current.date(byAdding: .month, value: months, to: last) else { return false }
        return Calendar.current.startOfDay(for: due) <= now
    }

    /// Reuse the same completion and onboarding rules as the vehicle status screen.
    static func repeatTarget(_ entry: OEMScheduleItemInput, logs: [ServiceLog], mileage: Int) -> (start: Int, due: Int)? {
        guard entry.type != .oneTime, !entry.isMileageEstimate else { return nil }
        let last = lastDone(entry, in: logs)
        guard let due = status(of: entry, last: last, mileage: mileage).due else { return nil }
        switch last {
        case .unknown: return nil
        case .never: return (0, due)
        case .at(let start, _, _): return (start, due)
        }
    }

    /// A visit without the items that joined the schedule after it was logged, so "4 of 4" doesn't
    /// turn into "4 of 11". Logging one of those items shows the visit was logged with them.
    static func asLogged(_ visit: ServicePlanMilestone, logs: [ServiceLog]) -> ServicePlanMilestone {
        guard let added = visit.items.compactMap(\.addedOn).min(), !logs.isEmpty else { return visit }
        let newNames = Set(visit.items.filter { $0.addedOn != nil }.map(\.name))
        if logs.contains(where: { $0.date >= added || ($0.scheduledMileage == visit.mileage && newNames.contains($0.planName)) }) { return visit }
        return ServicePlanMilestone(mileage: visit.mileage, items: visit.items.filter { $0.addedOn == nil })
    }

    /// How many of a visit's items were done. See `servicedItems`.
    static func servicedCount(_ visit: ServicePlanMilestone, logs: [ServiceLog]) -> Int {
        servicedItems(visit, logs: logs).count
    }

    /// The items of a visit that were done, going by the logs from that visit. An inspection
    /// left at "Not checked" doesn't count.
    static func servicedItems(_ visit: ServicePlanMilestone, logs: [ServiceLog]) -> [ServicePlanItem] {
        let done = logs.filter { $0.notes != ServiceLog.notCheckedNote }

        return visit.dueItems.filter { item in
            let isInspection = item.action.isInspection
            // A visit can both replace and inspect the same part, so the name alone isn't enough.
            let isLogged = done.contains {
                $0.planName == item.name && ($0.notes?.hasPrefix(ServiceLog.checkedNotePrefix) == true) == isInspection
            }
            if isLogged { return true }
            if isInspection, logs.contains(where: { $0.planName == item.name && $0.notes == ServiceLog.notCheckedNote }) { return false }
            return done.contains { $0.scheduledMileage == nil && covers($0, name: item.name, action: item.action) }
        }
    }

    /// True when `log` counts as having done `entry`.
    static func covers(_ log: ServiceLog, _ entry: OEMScheduleItemInput) -> Bool {
        covers(log, name: entry.name, action: entry.action)
    }

    private static func covers(_ log: ServiceLog, name: String, action: ServiceAction) -> Bool {
        let isInspection = action.isInspection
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

    static func saysInspection(_ name: String) -> Bool {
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
