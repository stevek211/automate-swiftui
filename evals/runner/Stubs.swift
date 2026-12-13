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

/// The app sends Perplexity calls through a Supabase Edge Function signed with the user's
/// session. The eval has no session, so it calls Perplexity directly with the key from the
/// PERPLEXITY_API_KEY environment variable.
enum EdgeFunctions {
    static func authorizedRequest(function name: String, method: String = "POST") async throws -> URLRequest {
        precondition(name == "perplexity", "eval only stubs the perplexity function")
        guard let key = ProcessInfo.processInfo.environment["PERPLEXITY_API_KEY"], !key.isEmpty else {
            fatalError("Set PERPLEXITY_API_KEY to run the schedule eval")
        }
        var request = URLRequest(url: URL(string: "https://api.perplexity.ai/chat/completions")!)
        request.httpMethod = method
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        return request
    }
}
