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

    private struct ReceiptReply: Decodable {
        let status: String
        let answer: ReceiptAnswer?
    }

    /// Has OpenAI read the pages of one visit. nil when the server can't right now, such as over a daily limit.
    static func readReceipt(pages: [Data]) async throws -> ReceiptAnswer? {
        var request = try await receiptRequest()
        let boundary = "receipt-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var body = Data()
        for page in pages {
            // No real file name: it can say where or when the photo was taken.
            body += Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"page\"; filename=\"page.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n".utf8)
            body += page + Data("\r\n".utf8)
        }
        request.httpBody = body + Data("--\(boundary)--\r\n".utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try JSONDecoder().decode(ReceiptReply.self, from: data).answer
    }

    private static func receiptRequest() async throws -> URLRequest {
        #if DEBUG
        if let url = debugReceiptServer {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            return request
        }
        #endif
        return try await authorizedRequest(url: baseURL.appendingPathComponent("receipt-read"), method: "POST")
    }

    #if DEBUG
    /// `-receiptServer <url>`: a stand-in for the receipt-read function on this Mac, which needs no login (UI checks only).
    static let debugReceiptServer: URL? = {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-receiptServer"), index + 1 < args.count else { return nil }
        return URL(string: args[index + 1])
    }()
    #endif
}
