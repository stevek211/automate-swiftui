import Foundation

/// Builds a milestone-based ServicePlan from a flat list of OEM maintenance
/// items with recurrence metadata.
///
/// There is one milestone for every mileage at which something is due, up to
/// `maxMileage`. Mileages are the guide's own and are never rounded: a 7,500-mile
/// service shows at 7,500, not 10,000. Services the guide schedules only by time
/// aren't on the timeline (see `OEMScheduleItemInput.isTimeOnly`).
enum ServicePlanBuilder {

    static let defaultMaxMileage = 150_000

    static func build(
        items: [OEMScheduleItemInput],
        currentMileage: Int,
        maxMileage: Int = defaultMaxMileage,
        severeDuty: Bool = false
    ) -> ServicePlan {

        var bucketed: [Int: [ServicePlanItem]] = [:]

        for input in items {
            // Skip severe-only items if user isn't in severe-duty conditions.
            if input.severeOnly && !severeDuty { continue }

            let dueMileages = dueMileages(for: input, upTo: maxMileage)
            for mi in dueMileages {
                bucketed[mi, default: []].append(
                    ServicePlanItem(
                        name: input.name, action: input.action, category: input.category,
                        note: input.note, isConditional: input.conditional ?? false,
                        typicalIntervalText: input.typicalIntervalText,
                        fromGuide: input.fromGuide ?? false, addedOn: input.addedOn,
                        estimatedMileage: input.isMileageEstimate
                    )
                )
            }
        }

        let milestones: [ServicePlanMilestone] = bucketed
            .sorted { $0.key < $1.key }
            .map { mileage, all in
                // "Only if..." adds nothing at a visit where the same service is due anyway.
                let due = Set(all.filter { !$0.isConditional }.map { "\($0.name)|\($0.action.rawValue)" })
                let items = all.filter { !$0.isConditional || !due.contains("\($0.name)|\($0.action.rawValue)") }
                return ServicePlanMilestone(mileage: mileage, items: items)
            }

        return ServicePlan(milestones: milestones, currentMileage: currentMileage)
    }

    // MARK: - Private

    /// Returns every mileage at which this item is due, up to `maxMileage`.
    private static func dueMileages(for item: OEMScheduleItemInput, upTo maxMileage: Int) -> [Int] {
        if item.isTimeOnly || item.timing != nil { return [] }
        switch item.type {
        case .oneTime:
            if let first = item.resolvedFirstDueMiles, first > 0, first <= maxMileage { return [first] }
            return []

        case .recurring:
            // Falls back to a typical interval when the OEM gives none
            // (Maintenance Minder / oil-life-monitor cars) — see MaintenanceScheduleMath.
            guard let interval = item.resolvedIntervalMiles, interval > 0 else { return [] }
            let first = item.resolvedFirstDueMiles ?? interval
            guard first <= maxMileage else { return [] }
            return Array(stride(from: first, through: maxMileage, by: interval))

        case .recurringAfterFirst:
            guard let first = item.resolvedFirstDueMiles, first <= maxMileage else { return [] }
            guard let interval = item.resolvedIntervalMiles, interval > 0 else { return [first] }
            return Array(stride(from: first, through: maxMileage, by: interval))
        }
    }
}

// MARK: - Demo data for previews

extension ServicePlanBuilder {
    /// Sample items approximating a 2024 Audi A4 OEM schedule — used for
    /// SwiftUI previews and the demo screen entry point.
    static var demoItems: [OEMScheduleItemInput] {
        [
            .make(name: "Oil & Filter Change", action: "replace", category: "oil",
                  type: "recurring", intervalMiles: 10_000, firstDueMiles: 5_000,
                  subsequentIntervalMiles: nil),
            .make(name: "Tire Rotation", action: "perform", category: "tires",
                  type: "recurring", intervalMiles: 10_000, firstDueMiles: 10_000,
                  subsequentIntervalMiles: nil),
            .make(name: "Cabin Air Filter", action: "replace", category: "filters",
                  type: "recurring", intervalMiles: 20_000, firstDueMiles: 15_000,
                  subsequentIntervalMiles: nil),
            .make(name: "Brake Inspection", action: "inspect", category: "brakes",
                  type: "recurring", intervalMiles: 20_000, firstDueMiles: 20_000,
                  subsequentIntervalMiles: nil),
            .make(name: "Brake Fluid", action: "replace", category: "fluids",
                  type: "recurring", intervalMiles: 40_000, firstDueMiles: 40_000,
                  subsequentIntervalMiles: nil),
            .make(name: "Spark Plugs", action: "replace", category: "ignition",
                  type: "recurring", intervalMiles: 40_000, firstDueMiles: 40_000,
                  subsequentIntervalMiles: nil),
            .make(name: "Engine Air Filter", action: "replace", category: "filters",
                  type: "recurring", intervalMiles: 30_000, firstDueMiles: 30_000,
                  subsequentIntervalMiles: nil),
            .make(name: "Transmission Fluid", action: "replace", category: "transmission",
                  type: "recurring", intervalMiles: 60_000, firstDueMiles: 60_000,
                  subsequentIntervalMiles: nil),
            .make(name: "Engine Coolant", action: "replace", category: "cooling",
                  type: "recurring_after_first", intervalMiles: nil, firstDueMiles: 100_000,
                  subsequentIntervalMiles: 50_000),
            .make(name: "PCV Valve", action: "inspect", category: "engine",
                  type: "one_time", intervalMiles: nil, firstDueMiles: 90_000,
                  subsequentIntervalMiles: nil),
            .make(name: "Timing Belt", action: "replace", category: "belts",
                  type: "one_time", intervalMiles: nil, firstDueMiles: 75_000,
                  subsequentIntervalMiles: nil),
            .make(name: "Drive Belt", action: "inspect", category: "belts",
                  type: "recurring", intervalMiles: 30_000, firstDueMiles: 60_000,
                  subsequentIntervalMiles: nil),
        ]
    }
}

/// Preserve the original visits for receipts. Project remaining work independently so
/// a partial visit can appear in both history and the active plan.
struct LogbookSchedule {
    let completedMilestones: [ServicePlanMilestone]
    let upcomingMilestones: [ServicePlanMilestone]
    let records: [Int: [ServiceLog]]
    let intervalStart: Int?

    /// Work done a little early or late repeats a little off the guide's visits. Visits this close
    /// are shown as one, at the earlier mileage, so nothing is put off past its limit.
    static let sameVisitMiles = 1_000

    /// The services the logbook plans for this car. "Only if", time and dashboard services are kept:
    /// the logbook lists them in their own sections.
    static func entries(for vehicle: Vehicle, in schedule: [OEMScheduleItemInput]) -> [OEMScheduleItemInput] {
        let active = Set(ServiceStatus.itemsThatApply(to: vehicle, in: schedule))
        return schedule.filter { entry in
            if entry.conditional == true || entry.timing != nil || entry.isTimeOnly { return !entry.severeOnly }
            return active.contains(entry)
        }
    }

    init(vehicle: Vehicle, entries: [OEMScheduleItemInput], logs: [ServiceLog]) {
        self.init(plan: ServicePlanBuilder.build(items: entries, currentMileage: vehicle.mileage, severeDuty: true),
                  entries: entries, vehicle: vehicle, logs: logs)
    }

    /// The first mileage each service is still due at, split by whether the car has reached it.
    func dueMileages(at mileage: Int) -> (reached: [String: Int], ahead: [String: Int]) {
        var reached: [String: Int] = [:], ahead: [String: Int] = [:]
        for visit in upcomingMilestones {
            for item in visit.dueItems {
                let due = item.dueMileage ?? visit.mileage, key = Self.key(item.name, item.action)
                if due <= mileage { reached[key] = min(reached[key] ?? due, due) } else { ahead[key] = min(ahead[key] ?? due, due) }
            }
        }
        return (reached, ahead)
    }

    static func key(_ name: String, _ action: ServiceAction) -> String { "\(name)|\(action.rawValue)" }

    init(plan: ServicePlan, entries: [OEMScheduleItemInput], vehicle: Vehicle, logs: [ServiceLog]) {
        let logs = logs.filter { $0.vehicleId == vehicle.id }
        let start = max(0, min(vehicle.serviceTrackingStart ?? vehicle.mileage, vehicle.mileage))
        let grouped = ServiceStatus.visitLogs(plan.milestones, logs: logs)
        records = grouped
        let guideMiles = Set(plan.milestones.map(\.mileage))
        func isNear(_ a: Int, _ b: Int) -> Bool { abs(a - b) <= Self.sameVisitMiles }
        var history = plan.milestones.filter { visit in
            if grouped[visit.mileage] != nil { return true }
            // Passed since the car was added: it's on the overdue card until it's caught up on, so it
            // isn't listed here too. Mileages that are only typical never go on that card.
            if visit.mileage >= start, visit.dueItems.contains(where: { !$0.estimatedMileage }) { return false }
            // Not "No record" when it was done as part of a visit just beside it.
            return visit.mileage < vehicle.mileage
                && !grouped.keys.contains { !guideMiles.contains($0) && isNear($0, visit.mileage) }
        }
        // A repeat anchored to actual work can fall between the guide's original visits.
        for (miles, lines) in grouped where !history.contains(where: { $0.mileage == miles }) {
            let items = lines.map { line in
                let entry = entries.first { $0.name == line.planName && $0.action.isInspection == line.isInspectionResult }
                return ServicePlanItem(name: line.planName, action: entry?.action ?? (line.isInspectionResult ? .inspect : .perform),
                                       category: entry?.category ?? line.category.rawValue)
            }
            history.append(ServicePlanMilestone(mileage: miles, items: items))
        }
        completedMilestones = history.map { visit in
            // Work caught up on with this visit isn't on the guide's list for it.
            let extra = (grouped[visit.mileage] ?? []).compactMap { line -> ServicePlanItem? in
                guard line.scheduledMileage != nil,
                      !visit.items.contains(where: { $0.name == line.planName && $0.action.isInspection == line.isInspectionResult }),
                      let entry = entries.first(where: { $0.name == line.planName && $0.action.isInspection == line.isInspectionResult })
                else { return nil }
                return ServicePlanItem(name: entry.name, action: entry.action, category: entry.category, note: entry.note,
                                       fromGuide: entry.fromGuide ?? false)
            }
            return extra.isEmpty ? visit : ServicePlanMilestone(mileage: visit.mileage, items: visit.items + extra)
        }.sorted { $0.mileage < $1.mileage }

        // An inspection left at "Not checked" stays that way in its visit's history and comes up again
        // at the next one. Otherwise a visit would stay open until every look-over was ticked off.
        var uncheckedThrough: [String: Int] = [:]
        for (scheduled, lines) in grouped {
            for line in lines where line.notes == ServiceLog.notCheckedNote {
                uncheckedThrough[line.planName] = max(uncheckedThrough[line.planName] ?? 0, scheduled, line.mileage)
            }
        }
        func wasLeftUnchecked(_ name: String, _ action: ServiceAction, at miles: Int) -> Bool {
            guard action.isInspection, let through = uncheckedThrough[name] else { return false }
            return miles <= through + Self.sameVisitMiles
        }

        var pending: [Int: [ServicePlanItem]] = [:]
        var repeats = Set<String>()
        for entry in entries where entry.conditional != true && entry.timing == nil && !entry.isTimeOnly {
            guard let every = entry.resolvedIntervalMiles, every > 0,
                  let target = ServiceStatus.repeatTarget(entry, logs: logs, mileage: vehicle.mileage),
                  target.due > 0 else { continue }
            repeats.insert(entry.name + "|" + entry.action.rawValue)
            var item = ServicePlanItem(name: entry.name, action: entry.action, category: entry.category,
                                       note: entry.note, fromGuide: entry.fromGuide ?? false, addedOn: entry.addedOn)
            for miles in stride(from: target.due, through: max(target.due, ServicePlanBuilder.defaultMaxMileage), by: every)
            where !wasLeftUnchecked(entry.name, entry.action, at: miles) {
                item.intervalStart = miles == target.due ? target.start : miles - every
                item.dueMileage = miles
                pending[miles, default: []].append(item)
            }
        }
        // A recorded partial visit at the most recent milestone is evidence even
        // for a legacy car with no tracking start. Do not reopen arbitrary older visits.
        let previous = plan.milestones.last { $0.mileage < start }?.mileage
        for original in plan.milestones where original.mileage > 0 {
            if original.mileage < start {
                guard original.mileage == previous,
                      grouped[original.mileage]?.contains(where: { $0.scheduledMileage == original.mileage }) == true else { continue }
            }
            let lines = grouped[original.mileage] ?? []
            let visit = ServiceStatus.asLogged(original, logs: lines)
            let finished = Set(ServiceStatus.servicedItems(visit, logs: lines).map(\.id))
            // Logged with a visit that was grouped with this one, or caught up on with an earlier one.
            let nearby = grouped.filter { $0.key != original.mileage }.flatMap { scheduled, lines in
                lines.filter {
                    $0.scheduledMileage != nil && (isNear(scheduled, original.mileage)
                        || (scheduled < original.mileage && $0.mileage >= original.mileage))
                }
            }
            let finishedNearby = Set(ServiceStatus.servicedItems(visit, logs: Array(nearby)).map(\.id))
            let wasLogged = (lines + nearby).contains { $0.scheduledMileage != nil }
            for item in visit.items where !finished.contains(item.id) && !finishedNearby.contains(item.id) {
                if wasLeftUnchecked(item.name, item.action, at: visit.mileage) { continue }
                // "Only if" work isn't logged as due, so it can't hold a logged visit open.
                if item.isConditional && wasLogged { continue }
                if !item.isConditional && repeats.contains(item.name + "|" + item.action.rawValue) { continue }
                if item.estimatedMileage && visit.mileage <= vehicle.mileage { continue }
                var item = item
                item.dueMileage = visit.mileage
                pending[visit.mileage, default: []].append(item)
            }
        }
        pending = Self.grouping(Self.catchingUp(pending, entries: entries, mileage: vehicle.mileage), guideMiles: guideMiles)
        let order = Dictionary(entries.enumerated().map { ($1.name, $0) }, uniquingKeysWith: min)
        let upcoming = pending.keys.sorted().compactMap { miles -> ServicePlanMilestone? in
            guard let items = pending[miles], items.contains(where: { !$0.isConditional }) || miles > vehicle.mileage else { return nil }
            // In the guide's order, however the visit was put together.
            return ServicePlanMilestone(mileage: miles, items: items.enumerated().sorted {
                let a = order[$0.element.name] ?? .max, b = order[$1.element.name] ?? .max
                return (a, $0.offset) < (b, $1.offset)
            }.map(\.element))
        }
        upcomingMilestones = upcoming
        if let next = upcoming.first {
            let preceding = plan.milestones.last { $0.mileage < next.mileage && $0.dueItems.contains { !$0.estimatedMileage } }
            intervalStart = next.dueItems.compactMap(\.intervalStart).max() ?? preceding?.mileage ?? 0
        } else { intervalStart = nil }
    }

    /// One visit for everything already due, at the earliest mileage it was due. Each service is in it
    /// once however many times it was missed, since doing it once catches up.
    private static func catchingUp(_ pending: [Int: [ServicePlanItem]], entries: [OEMScheduleItemInput], mileage: Int) -> [Int: [ServicePlanItem]] {
        let late = pending.keys.filter { $0 <= mileage }.sorted()
        guard let first = late.first(where: { pending[$0]!.contains { !$0.isConditional } }) else { return pending }
        var seen = Set<String>()
        let due = late.flatMap { pending[$0] ?? [] }.filter { seen.insert("\(key($0.name, $0.action))|\($0.isConditional)").inserted }

        let overdue = Set(due.filter { !$0.isConditional }.map { key($0.name, $0.action) })
        let intervals = Dictionary(entries.compactMap { entry in
            entry.conditional == true ? nil : entry.resolvedIntervalMiles.map { (key(entry.name, entry.action), $0) }
        }, uniquingKeysWith: min)
        var result = pending.filter { $0.key > mileage }
        for (miles, items) in result {
            // Done now, it won't be needed again almost at once.
            result[miles] = items.filter { item in
                let id = key(item.name, item.action)
                guard !item.isConditional, overdue.contains(id), let every = intervals[id] else { return true }
                return miles - mileage >= every / 2
            }
            if result[miles]?.isEmpty == true { result[miles] = nil }
        }
        result[first] = due
        return result
    }

    /// Joins visits within `sameVisitMiles` of each other. The guide's own visits are left apart
    /// unless work that repeats off the guide falls beside them.
    private static func grouping(_ pending: [Int: [ServicePlanItem]], guideMiles: Set<Int>) -> [Int: [ServicePlanItem]] {
        var result: [Int: [ServicePlanItem]] = [:]
        var rest = pending.keys.sorted()[...]
        while let first = rest.first {
            let near = rest.prefix { $0 - first <= sameVisitMiles }
            let visit = near.contains { !guideMiles.contains($0) } ? Array(near) : [first]
            var seen = Set<String>()
            result[first] = visit.flatMap { pending[$0] ?? [] }.filter {
                seen.insert("\($0.name)|\($0.action.rawValue)|\($0.isConditional)").inserted
            }
            rest = rest.dropFirst(visit.count)
        }
        return result
    }
}

private extension ServiceLog {
    var isInspectionResult: Bool {
        notes == Self.notCheckedNote || notes?.hasPrefix(Self.checkedNotePrefix) == true
    }
}
