import Supabase
import Foundation

enum SupabaseManager {
    static let client = SupabaseClient(
        supabaseURL: SupabaseConfig.url,
        supabaseKey: SupabaseConfig.publicKey
    )

    /// nil when nobody has a real login. Dev Bypass and the demo don't.
    static var signedInUserId: UUID? { client.auth.currentUser?.id }

    // MARK: - Vehicle Sync

    /// Upserts a vehicle row for the given user. Safe to call on add or update.
    static func upsertVehicle(_ vehicle: Vehicle, userId: UUID) async {
        let iso = ISO8601DateFormatter()
        var payload: [String: AnyEncodable] = [
            "id":                   AnyEncodable(vehicle.id.uuidString),
            "user_id":              AnyEncodable(userId.uuidString),
            "year":                 AnyEncodable(vehicle.year),
            "make":                 AnyEncodable(vehicle.make),
            "model":                AnyEncodable(vehicle.model),
            "mileage":              AnyEncodable(vehicle.mileage),
            "color":                AnyEncodable(vehicle.color),
            "health_score":         AnyEncodable(vehicle.healthScore),
            "usage":                AnyEncodable(vehicle.usage),
            "conditions":           AnyEncodable(vehicle.conditions),
            "maintenance_current":  AnyEncodable(vehicle.maintenanceCurrent),
            "maintenance_total":    AnyEncodable(vehicle.maintenanceTotal),
        ]
        // Optional fields — only include if non-nil
        if let trim = vehicle.trim             { payload["trim"]            = AnyEncodable(trim) }
        if let vin  = vehicle.vin              { payload["vin"]             = AnyEncodable(vin) }
        if let am   = vehicle.annualMileage    { payload["annual_mileage"]  = AnyEncodable(am) }
        if let ls   = vehicle.lastService      { payload["last_service"]    = AnyEncodable(iso.string(from: ls)) }
        if let ns   = vehicle.nextService      { payload["next_service"]    = AnyEncodable(iso.string(from: ns)) }

        do {
            try await client.from("vehicles").upsert(payload).execute()
        } catch {
            ErrorReporter.report(error, "A car couldn't be saved to the account", feature: .cars)
        }
    }

    /// The cars saved to the signed-in account, oldest first. Removed ones are left out.
    static func fetchVehicles(userId: UUID) async throws -> [Vehicle] {
        // Dev Bypass isn't a real login, so it has nothing on the server.
        guard signedInUserId == userId else { return [] }
        let rows: [VehicleRow] = try await client
            .from("vehicles")
            .select()
            .eq("user_id", value: userId.uuidString)
            .is("deleted_at", value: nil)
            .order("created_at")
            .execute()
            .value
        return rows.map(\.vehicle)
    }

    /// Soft-deletes a vehicle by setting deleted_at to now.
    static func softDeleteVehicle(id: UUID) async {
        let payload: [String: AnyEncodable] = [
            "deleted_at": AnyEncodable(ISO8601DateFormatter().string(from: Date()))
        ]
        do {
            try await client
                .from("vehicles")
                .update(payload)
                .eq("id", value: id.uuidString)
                .execute()
        } catch {
            ErrorReporter.report(error, "A car couldn't be removed from the account", feature: .cars)
        }
    }
}

/// A row of the `vehicles` table. It has no body style, cab, engine or mileage date.
private struct VehicleRow: Decodable {
    let id: UUID
    let year: Int
    let make: String
    let model: String
    let trim: String?
    let vin: String?
    let mileage: Int
    let annual_mileage: String?
    let color: String?
    let health_score: Int?
    let usage: [String]?
    let conditions: [String]?
    let maintenance_current: Int?
    let maintenance_total: Int?
    let last_service: Date?
    let next_service: Date?

    var vehicle: Vehicle {
        Vehicle(
            id: id, year: year, make: make, model: model, trim: trim,
            mileage: mileage, color: color ?? "Unknown", vin: vin,
            healthScore: health_score ?? 100, lastService: last_service, nextService: next_service,
            maintenanceCurrent: maintenance_current ?? 0, maintenanceTotal: maintenance_total ?? 0,
            usage: usage ?? [], conditions: conditions ?? [], annualMileage: annual_mileage
        )
    }
}

// Wrapper to make heterogeneous dictionaries encodable for Supabase
struct AnyEncodable: Encodable {
    private let encode: (Encoder) throws -> Void
    init<T: Encodable>(_ value: T) { self.encode = { try value.encode(to: $0) } }
    func encode(to encoder: Encoder) throws { try encode(encoder) }
}
