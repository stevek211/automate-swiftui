import Foundation

// Stand-ins for the two app types the analyzer touches that can't be compiled outside the
// app (Amplitude analytics, notification scheduling). Everything else — the prompts, the
// Perplexity calls, the parsing, the schedule math — is the app's real source.

enum AnalyticsEvent {
    case perplexityCallSucceeded(durationMs: Int)
    case perplexityCallFailed(reason: String)
    case oemScheduleDecodeFailed(
        errorType: String, path: String, details: String, vehicleKey: String, jsonSample: String
    )
}

final class AnalyticsService {
    static let shared = AnalyticsService()
    func track(_ event: AnalyticsEvent) {}
}

/// Copy of MileageReminder.annualMiles in the app (Services/MileageReminder.swift).
enum MileageReminder {
    static func annualMiles(for vehicle: Vehicle) -> Int {
        switch vehicle.annualMileage {
        case "under5k": return 4_000
        case "5k-10k": return 7_500
        case "10k-15k": return 12_500
        case "15k-25k": return 20_000
        case "25k+": return 28_000
        default: return 12_000
        }
    }
}

/// Stands in for Sentry. Nothing is reported from here.
enum ErrorReporter {
    enum Feature { case schedule }
    static func report(_ error: Error, _ name: String, feature: Feature, details: [String: String] = [:]) {}
}
