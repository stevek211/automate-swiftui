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
                        typicalIntervalText: input.typicalIntervalText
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
            if let first = item.resolvedFirstDueMiles, first <= maxMileage { return [first] }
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
            var dues: [Int] = [first]
            var cursor = first + interval
            while cursor <= maxMileage {
                dues.append(cursor)
                cursor += interval
            }
            return dues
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
