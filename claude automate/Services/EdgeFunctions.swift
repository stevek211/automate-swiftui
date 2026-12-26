import Foundation
import Supabase

/// Builds requests to the app's Supabase Edge Functions (supabase/functions in the repo).
/// Outside API keys (CarAPI) live there as secrets, never in the app.
enum EdgeFunctions {
    static let baseURL = SupabaseConfig.url.appendingPathComponent("functions/v1")

    /// A request signed with the current user's session. Throws if nobody is signed in.
    /// `auth.session` refreshes an expired session first.
    static func authorizedRequest(url: URL, method: String = "GET") async throws -> URLRequest {
        let session = try await SupabaseManager.client.auth.session
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(SupabaseConfig.publicKey, forHTTPHeaderField: "apikey")
        return request
    }

    enum DeleteAccountError: Error { case refused(status: Int) }

    /// Permanently deletes the signed-in user and everything the server holds about them.
    static func deleteAccount() async throws {
        var request = try await authorizedRequest(url: baseURL.appendingPathComponent("delete-account"), method: "POST")
        request.timeoutInterval = 60
        let (_, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 200 else { throw DeleteAccountError.refused(status: status) }
    }
}
