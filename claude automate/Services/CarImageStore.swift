import CryptoKit
import OSLog
import SwiftUI

/// The pictures we have of each car. The numbers are the camera angles in the `car-image` Edge Function (prompt.ts).
enum CarAngle: Int, CaseIterable {
    /// A studio photo from the front corner, nose to the left: Home and the car's page. 2:1.
    case front = 45
    /// An illustration from straight ahead: Garage. Square, with the car 85% of the width.
    case illustration = 0
}

/// The pictures of people's cars. Asks the `car-image` Edge Function, which shares one picture between
/// everyone with the same car and makes new ones with OpenAI. Keeps them on the phone, so a car's picture
/// is downloaded once and then shows instantly, offline too.
@MainActor @Observable
final class CarImageStore {
    static let shared = CarImageStore()

    enum Phase {
        /// Not looked at yet. Lasts a moment, so views show nothing.
        case unknown
        case making
        case ready(UIImage)
        /// No picture for now: views show the fallback.
        case unavailable
    }

    /// A factory color that fits the basic color someone chose, e.g. "Misano Blue Metallic" for "Blue".
    struct Shade: Codable, Hashable {
        let name: String
        let rgb: [Int]?
    }

    /// What's remembered on the phone about a saved picture, next to the picture itself.
    private struct Saved: Codable {
        var url: URL
        var shades: [Shade]
        var checkedAt: Date
    }

    private struct Reply: Decodable {
        let status: String
        let url: URL?
        let shades: [Shade]?
        let reason: String?
    }

    private struct Unavailable: LocalizedError {
        let reason: String
        var errorDescription: String? { "the server said \(reason)" }
        /// The rest (a limit reached, given up on, switched off) won't change in a few minutes.
        var mayPass: Bool { ["retry_soon", "lookup_failed"].contains(reason) }
    }

    private var phases: [String: Phase] = [:]
    private var shadesByCar: [String: [Shade]] = [:]
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var lastFailure: [String: Date] = [:]

    /// How often to ask whether a saved picture has been replaced by a better one.
    private static let recheckAfter: TimeInterval = 24 * 60 * 60
    private static let retryAfter: TimeInterval = 5 * 60
    private static let pollEvery: Duration = .seconds(4)
    /// Two tries of up to two minutes each.
    private static let pollLimit = 75
    /// Failed requests in a row to put up with while waiting, so a brief drop in the connection doesn't end it.
    private static let failuresAllowed = 5
    /// Fresh starts after giving up, `retryAfter` apart.
    private static let retries = 3

    @ObservationIgnored private let log = Logger(subsystem: "steve.kurien.claude-automate", category: "CarImage")

    // MARK: - For views

    func phase(for vehicle: Vehicle, _ angle: CarAngle) -> Phase { phases[Self.key(vehicle, angle)] ?? .unknown }

    /// Factory colors to choose between. Empty when the color is already exact.
    func shades(for vehicle: Vehicle) -> [Shade] { shadesByCar[Self.carKey(vehicle)] ?? [] }

    /// Starts getting the picture if it isn't here or on its way. Returns at once, and carries on when the
    /// screen that asked has gone, so nothing ever waits for a picture.
    func load(_ vehicle: Vehicle, _ angle: CarAngle) {
        let key = Self.key(vehicle, angle)
        guard tasks[key] == nil else { return }
        if case .ready = phases[key] { return }
        if let failed = lastFailure[key], Date.now.timeIntervalSince(failed) < Self.retryAfter { return }
        tasks[key] = Task {
            await run(vehicle, angle, key: key)
            tasks[key] = nil
        }
    }

    // MARK: - Getting a picture

    private func run(_ vehicle: Vehicle, _ angle: CarAngle, key: String) async {
        let car = Self.carKey(vehicle)
        let saved = await Self.readSaved(key)
        if let (image, info) = saved {
            shadesByCar[car] = info.shades
            phases[key] = .ready(image) // already on the phone: no fade
            guard Date.now.timeIntervalSince(info.checkedAt) > Self.recheckAfter else { return }
        }

        for attempt in 0...Self.retries {
            do {
                try await fetch(vehicle, angle, key: key, saved: saved?.1)
                return
            } catch {
                log.error("No \(angle.rawValue) picture for \(vehicle.displayName, privacy: .public): \(error.localizedDescription, privacy: .public)")
                // The server tells us about its own refusals, such as a spent budget.
                if !(error is Unavailable) { ErrorReporter.report(error, "A car picture couldn't be fetched", feature: .carPictures) }
                lastFailure[key] = .now
                if saved == nil { withAnimation(.easeIn(duration: 0.3)) { phases[key] = .unavailable } }
                if let answer = error as? Unavailable, !answer.mayPass { return }
                guard attempt < Self.retries else { return }
                try? await Task.sleep(for: .seconds(Self.retryAfter))
            }
        }
    }

    /// Asks until the picture is ready, then shows it.
    private func fetch(_ vehicle: Vehicle, _ angle: CarAngle, key: String, saved: Saved?) async throws {
        let car = Self.carKey(vehicle)
        var failures = 0
        for _ in 0..<Self.pollLimit {
            do {
                let reply = try await ask(for: vehicle, angle)
                if let shades = reply.shades { shadesByCar[car] = shades }
                switch reply.status {
                case "ready":
                    guard let url = reply.url else { throw URLError(.badServerResponse) }
                    try await show(url, shades: shadesByCar[car] ?? [], key: key, saved: saved)
                    return
                case "working":
                    failures = 0
                    if saved == nil { phases[key] = .making }
                default:
                    throw Unavailable(reason: reply.reason ?? reply.status)
                }
            } catch let answer as Unavailable {
                throw answer
            } catch {
                failures += 1
                if failures >= Self.failuresAllowed { throw error }
                if saved == nil { phases[key] = .making } // still trying, so don't leave the space blank
            }
            try await Task.sleep(for: Self.pollEvery)
        }
        throw URLError(.timedOut)
    }

    private func ask(for vehicle: Vehicle, _ angle: CarAngle) async throws -> Reply {
        // Only what the picture depends on. Never the VIN.
        struct Body: Encodable {
            let year: Int, make: String, model: String, trim: String?, bodyStyle: String?, cab: String?, color: String, angle: Int
        }
        var request = try await EdgeFunctions.authorizedRequest(url: EdgeFunctions.baseURL.appendingPathComponent("car-image"), method: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 45
        request.httpBody = try JSONEncoder().encode(Body(
            year: vehicle.year, make: vehicle.make, model: vehicle.model, trim: vehicle.trim,
            bodyStyle: vehicle.bodyStyle, cab: vehicle.cab, color: vehicle.color, angle: angle.rawValue
        ))
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Reply.self, from: data)
    }

    private func show(_ url: URL, shades: [Shade], key: String, saved: Saved?) async throws {
        let info = Saved(url: url, shades: shades, checkedAt: .now)
        if saved?.url == url {
            await Self.write(info, picture: nil, key: key)
            return
        }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200, let image = await UIImage(data: data)?.byPreparingForDisplay() else {
            throw URLError(.cannotDecodeContentData)
        }
        await Self.write(info, picture: data, key: key)
        withAnimation(.easeIn(duration: 0.35)) { phases[key] = .ready(image) }
    }

    // MARK: - On the phone

    /// Pictures of kinds of car, not of anyone's car, so they aren't tied to an account.
    /// iOS may clear this folder when space is low; they are then downloaded again, not remade.
    nonisolated private static let folder = URL.cachesDirectory.appendingPathComponent("CarImages", isDirectory: true)

    private static func key(_ vehicle: Vehicle, _ angle: CarAngle) -> String { "\(carKey(vehicle))|\(angle.rawValue)" }

    private static func carKey(_ vehicle: Vehicle) -> String {
        // The cab is added only when there is one, so pictures saved before it existed are still found.
        let cab = vehicle.cab.map { $0.isEmpty ? [] : [$0] } ?? []
        return ([String(vehicle.year), vehicle.make, vehicle.model, vehicle.trim ?? "", vehicle.bodyStyle ?? "", vehicle.color] + cab)
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .joined(separator: "|")
    }

    nonisolated private static func file(_ key: String, _ type: String) -> URL {
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent("\(name).\(type)")
    }

    @concurrent private static func readSaved(_ key: String) async -> (UIImage, Saved)? {
        guard let info = try? Data(contentsOf: file(key, "json")),
              let picture = try? Data(contentsOf: file(key, "png")),
              let saved = try? await decode(info),
              let image = await UIImage(data: picture)?.byPreparingForDisplay() else { return nil }
        return (image, saved)
    }

    private static func decode(_ data: Data) throws -> Saved { try JSONDecoder().decode(Saved.self, from: data) }

    private static func write(_ info: Saved, picture: Data?, key: String) async {
        guard let json = try? JSONEncoder().encode(info) else { return }
        await writeFiles(json, picture: picture, key: key)
    }

    @concurrent private static func writeFiles(_ json: Data, picture: Data?, key: String) async {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if let picture { try picture.write(to: file(key, "png"), options: .atomic) }
            try json.write(to: file(key, "json"), options: .atomic)
        } catch {
            print("🚗 [CarImage] Couldn't save a picture: \(error.localizedDescription)")
        }
    }
}
