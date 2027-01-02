import Foundation

// Stands in for the server connection, so the app's own conversion of a saved schedule can run here.
// The tests never ask the server for anything.
enum SupabaseManager {
    static let client = Client()
    struct Client { func rpc(_ name: String, params: some Encodable) -> Query { Query() } }
    struct Query { func execute<T>() async throws -> Reply<T> { throw CancellationError() } }
    struct Reply<T> { let value: T }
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
