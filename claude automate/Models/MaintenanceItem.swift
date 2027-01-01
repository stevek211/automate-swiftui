import Foundation

struct MaintenanceItem: Identifiable, Hashable, Codable {
    let id: UUID
    var vehicleId: UUID
    var name: String
    var status: MaintenanceStatus
    var dueDate: Date?
    var dueMileage: Int?
    /// When there's no record of it being done: the next mileage it's scheduled at.
    var nextScheduledMileage: Int? = nil
    var description: String
    var estimatedCostLow: Double
    var estimatedCostHigh: Double
    var category: String
    var diyDifficulty: Int // 1-5
    /// True when the due mileage comes from a rough answer, not a logged service.
    var isEstimate: Bool? = nil
    /// True when we go by what the owner told us, which they can correct.
    var isFromAnswer: Bool? = nil
    /// True when its mileage passed after the car was added and nothing was logged for it.
    var isMissed: Bool? = nil
    /// The name to save an answer under when the owner tells us when this was last done.
    var historyName: String? = nil

    var estimatedCostDisplay: String {
        "$\(Int(estimatedCostLow))–$\(Int(estimatedCostHigh))"
    }
}

enum MaintenanceStatus: String, Codable, CaseIterable, Identifiable {
    case overdue = "Overdue"
    case dueSoon = "Due Soon"
    case noRecord = "No Record"
    case onTrack = "On Track"
    case completed = "Completed"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .overdue: return "exclamationmark.circle.fill"
        case .dueSoon: return "clock.fill"
        case .noRecord: return "questionmark.circle.fill"
        case .onTrack: return "checkmark.circle.fill"
        case .completed: return "checkmark.seal.fill"
        }
    }
}
