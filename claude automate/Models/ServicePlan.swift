import Foundation

// MARK: - Service Plan Models
//
// Milestone-based representation of an OEM maintenance schedule used by the
// Service Plan timeline UI. Derived from a flat list of items with recurrence
// metadata (see ServicePlanBuilder).

enum ServiceAction: String, Codable {
    case replace
    case perform
    case inspect
    case rotate
    case clean
    case adjust
    case check

    /// Normalize an arbitrary OEM action string into one of our enum cases.
    /// Handles compound actions like "rotate and inspect" or "inspect and replace if necessary"
    /// by picking the most specific primary verb; unknown verbs fall back to `.perform`.
    static func normalize(_ raw: String) -> ServiceAction {
        let lower = raw.lowercased()
        // Exact or prefix matches first
        if lower.hasPrefix("replace")                       { return .replace }
        if lower.hasPrefix("inspect")                       { return .inspect }
        if lower.hasPrefix("rotate")                        { return .rotate }
        if lower.hasPrefix("clean")                         { return .clean }
        if lower.hasPrefix("adjust")                        { return .adjust }
        if lower.hasPrefix("check")                         { return .check }
        if lower.hasPrefix("perform")                       { return .perform }
        // Compound phrases — pick the dominant verb by presence
        if lower.contains("replace")                        { return .replace }
        if lower.contains("rotate")                         { return .rotate }
        if lower.contains("inspect")                        { return .inspect }
        if lower.contains("check")                          { return .check }
        if lower.contains("clean")                          { return .clean }
        if lower.contains("adjust")                         { return .adjust }
        if lower.hasPrefix("change") || lower.contains("change") { return .replace }
        if lower.hasPrefix("lubricate") || lower.contains("lubricate") { return .perform }
        if lower.hasPrefix("drain") || lower.contains("drain and fill") { return .replace }
        return .perform
    }

    var displayText: String {
        switch self {
        case .replace: return "REPLACE"
        case .perform: return "PERFORM"
        case .inspect: return "INSPECT"
        case .rotate:  return "ROTATE"
        case .clean:   return "CLEAN"
        case .adjust:  return "ADJUST"
        case .check:   return "CHECK"
        }
    }

    /// Used by the UI to group items on a milestone card into "Replacements"
    /// vs "Inspections & Service".
    var group: ServiceItemGroup {
        switch self {
        case .replace: return .replacements
        case .perform, .inspect, .rotate, .clean, .adjust, .check: return .inspections
        }
    }
}

enum ServiceItemGroup: String {
    case replacements = "REPLACEMENTS"
    case inspections  = "INSPECTIONS & SERVICE"
}

struct ServicePlanItem: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let action: ServiceAction
    let category: String // oil, tires, brakes, filters, etc. — drives icon choice
    /// A condition or tip from the manufacturer's guide, shown under the name.
    var note: String? = nil
    /// Only needed when `note` applies, so it isn't counted or logged as due.
    var isConditional = false
    /// See `OEMScheduleItemInput.typicalIntervalText`.
    var typicalIntervalText: String? = nil
}

struct ServicePlanMilestone: Identifiable, Hashable {
    let id = UUID()
    let mileage: Int
    let items: [ServicePlanItem]

    var replacements: [ServicePlanItem] {
        items.filter { $0.action.group == .replacements && !$0.isConditional }
    }

    var inspections: [ServicePlanItem] {
        items.filter { $0.action.group == .inspections && !$0.isConditional }
    }

    /// Items needed only if their note applies ("only if your last oil change didn't use 0W-20").
    var conditionals: [ServicePlanItem] { items.filter(\.isConditional) }

    /// Items that are due whatever the owner's situation.
    var dueItems: [ServicePlanItem] { items.filter { !$0.isConditional } }

    var replaceCount: Int { replacements.count }

    /// Items in the order the logbook lists them: replace, then rotate and anything else
    /// (including "if needed"), then inspect and check. Each group keeps the schedule's order.
    var itemsByAction: [ServicePlanItem] {
        func rank(_ item: ServicePlanItem) -> Int {
            if item.isConditional { return 1 }
            switch item.action {
            case .replace: return 0
            case .rotate, .perform, .clean, .adjust: return 1
            case .inspect, .check: return 2
            }
        }
        return (0...2).flatMap { group in items.filter { rank($0) == group } }
    }
}

struct ServicePlan {
    let milestones: [ServicePlanMilestone]
    let currentMileage: Int
    /// Mileages of visits already logged, which can be ahead of the odometer
    /// (see `ServiceStatus.visitsDone`).
    var visitsDone: Set<Int> = []

    private func isBehind(_ milestone: ServicePlanMilestone) -> Bool {
        milestone.mileage <= currentMileage || visitsDone.contains(milestone.mileage)
    }

    /// Visits the odometer has passed, and ones done early.
    var completedMilestones: [ServicePlanMilestone] { milestones.filter(isBehind) }

    var upcomingMilestones: [ServicePlanMilestone] { milestones.filter { !isBehind($0) } }

    /// Miles remaining until the next milestone (0 if none).
    var milesUntilNext: Int {
        guard let next = upcomingMilestones.first else { return 0 }
        return max(0, next.mileage - currentMileage)
    }
}

// MARK: - Builder input type
//
// A simplified representation of a single OEM maintenance item with recurrence
// metadata. Callers convert the private OEMMaintenanceItem from
// AIMaintenanceAnalyzer into this shape (or populate directly from any source).

/// A single citation for the OEM schedule (manufacturer PDF, dealer page,
/// specialist site, forum) — rendered as a clickable link in the Service Plan
/// footer so users can verify the schedule against its source.
struct OEMScheduleSource: Codable, Hashable, Identifiable {
    let type: String   // "official" | "dealer" | "specialist" | "forum"
    let name: String
    let url: String?
    /// Shown above the plan when the mileages aren't from this exact car's own guide.
    var label: String? = nil

    var id: String { name + (url ?? "") }

    /// Parsed URL if the string is well-formed; nil otherwise.
    var linkURL: URL? {
        guard let url, let parsed = URL(string: url), parsed.scheme != nil else { return nil }
        return parsed
    }
}

struct OEMScheduleItemInput: Codable, Hashable {
    enum Recurrence: String, Codable {
        case recurring
        case oneTime = "one_time"
        case recurringAfterFirst = "recurring_after_first"
    }

    /// Why a service has no mileage or time of its own. Such a service is never given a typical one.
    enum Timing: String, Codable {
        case dashboard // the car's own reminder decides
        case unknown   // we looked and couldn't settle it
    }

    let name: String
    let action: ServiceAction
    let category: String
    let type: Recurrence
    let intervalMiles: Int?
    let firstDueMiles: Int?
    let subsequentIntervalMiles: Int?
    let severeOnly: Bool
    /// A condition or tip from the manufacturer's guide. Optional so older saved schedules still load.
    var note: String? = nil
    /// True when the service is only needed if `note` applies.
    var conditional: Bool? = nil
    /// Set only when the guide gives a time and no mileage ("every 3 years"). Shown apart
    /// from the mileage timeline.
    var intervalMonths: Int? = nil
    /// The first time it's due, when that differs from the repeat ("at 3 years, then every 2").
    var firstDueMonths: Int? = nil
    var timing: Timing? = nil
    /// Set when the carmaker leaves this to the dashboard and the mileage is what dealers usually
    /// say. Shown wherever the mileage is, so it's never taken for the carmaker's.
    var typicalMileageNote: String? = nil
    /// What dealers and car sites say when they don't agree on one mileage: [lowest, highest].
    var rangeMiles: [Int]? = nil

    /// Convenience factory from the raw strings our schedules use.
    static func make(
        name: String,
        action: String,
        category: String,
        type: String,
        intervalMiles: Int?,
        firstDueMiles: Int?,
        subsequentIntervalMiles: Int?,
        severeOnly: Bool = false,
        note: String? = nil,
        conditional: Bool? = nil,
        intervalMonths: Int? = nil,
        firstDueMonths: Int? = nil,
        timing: Timing? = nil,
        typicalMileageNote: String? = nil,
        rangeMiles: [Int]? = nil
    ) -> OEMScheduleItemInput {
        OEMScheduleItemInput(
            name: name,
            action: ServiceAction.normalize(action),
            category: category,
            type: Recurrence(rawValue: type) ?? .recurring,
            intervalMiles: intervalMiles,
            firstDueMiles: firstDueMiles,
            subsequentIntervalMiles: subsequentIntervalMiles,
            severeOnly: severeOnly,
            note: note,
            conditional: conditional,
            intervalMonths: intervalMonths,
            firstDueMonths: firstDueMonths,
            timing: timing,
            typicalMileageNote: typicalMileageNote,
            rangeMiles: rangeMiles
        )
    }
}
