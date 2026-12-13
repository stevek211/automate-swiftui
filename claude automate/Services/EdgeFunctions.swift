import Foundation
import Supabase

/// Builds requests to the app's Supabase Edge Functions (supabase/functions in the repo).
/// Third-party API keys (Perplexity, CarAPI) live there as secrets, never in the app.
enum EdgeFunctions {
    static let baseURL = SupabaseManager.projectURL.appendingPathComponent("functions/v1")

    enum EdgeFunctionError: LocalizedError {
        case notSignedIn
        var errorDescription: String? { "You need to be signed in to do that." }
    }

    /// A request to `url` (under `baseURL`) signed with the current user's session.
    /// `auth.session` refreshes an expired access token first.
    static func authorizedRequest(url: URL, method: String = "GET") async throws -> URLRequest {
        guard let session = try? await SupabaseManager.client.auth.session else {
            throw EdgeFunctionError.notSignedIn
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(SupabaseManager.anonKey, forHTTPHeaderField: "apikey")
        return request
    }

    static func authorizedRequest(function name: String, method: String = "POST") async throws -> URLRequest {
        try await authorizedRequest(url: baseURL.appendingPathComponent(name), method: method)
    }
}
