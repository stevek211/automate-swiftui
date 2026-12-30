import CoreGraphics
import Foundation

/// The same request the server makes (supabase/functions/receipt-read), with settings to compare.
struct Setup: Sendable {
    var model: String, detail: String, longestSide: Double, effort: String?

    /// Written as "gpt-6-luna,original,2400,low".
    init(_ text: String) {
        let parts = text.split(separator: ",").map(String.init)
        model = parts[0]; detail = parts[1]; longestSide = Double(parts[2])!
        effort = parts.count > 3 ? parts[3] : nil
    }

    var name: String { "\(model) \(detail) \(Int(longestSide))\(effort.map { " \($0)" } ?? "")" }

    /// Dollars per million tokens: https://developers.openai.com/api/docs/pricing, checked 2026-12-29.
    var price: (input: Double, output: Double) {
        switch model {
        case "gpt-6-luna": (0.10, 0.50)
        case "gpt-6.1-terra": (1, 5)
        default: (10, 50) // unknown: assume the dearest, so the limit is never passed
        }
    }

    /// More than a read should cost, set aside before sending it.
    func estimate(pages: Int) -> Double { (Double(pages) * 12_000 * price.input + 4_000 * price.output) / 1e6 }
}

enum OpenAIReader {
    struct Reply: Codable { var answer: ReceiptAnswer; var dollars: Double; var seconds: Double; var tokensOut: Int? }
    struct Failure: Error, CustomStringConvertible { var description: String; var dollars: Double }

    static let promptFile = URL(filePath: "../../../supabase/functions/receipt-read/prompt.json")

    static func read(_ pages: [Data], setup: Setup, prompt: Data, key: String) async throws -> Reply {
        let prompt = try JSONSerialization.jsonObject(with: prompt) as! [String: Any]
        var content: [[String: Any]] = [["type": "input_text", "text": prompt["text"]!]]
        for page in pages {
            content.append(["type": "input_image", "image_url": "data:image/jpeg;base64,\(page.base64EncodedString())", "detail": setup.detail])
        }
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = [
            "model": setup.model, "instructions": (prompt["instructions"] as! [String]).joined(separator: "\n"),
            "input": [["role": "user", "content": content]], "max_output_tokens": 4000, "store": false,
            "text": ["format": ["type": "json_schema", "name": prompt["name"]!, "schema": prompt["schema"]!, "strict": true] as [String: Any]],
        ]
        if let effort = setup.effort { body["reasoning"] = ["effort": effort] }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let start = Date.now
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) } catch {
            throw Failure(description: "no answer: \(error.localizedDescription)", dollars: setup.estimate(pages: pages.count)) // may still be charged
        }
        let reply = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw Failure(description: "OpenAI answered \(status): \((reply["error"] as? [String: Any])?["message"] ?? "")", dollars: 0)
        }
        let usage = reply["usage"] as? [String: Any]
        let dollars = (Double(usage?["input_tokens"] as? Int ?? 0) * setup.price.input + Double(usage?["output_tokens"] as? Int ?? 0) * setup.price.output) / 1e6
        let parts = (reply["output"] as? [[String: Any]] ?? []).flatMap { $0["content"] as? [[String: Any]] ?? [] }
        guard let text = parts.first(where: { $0["type"] as? String == "output_text" })?["text"] as? String,
              let answer = try? JSONDecoder().decode(ReceiptAnswer.self, from: Data(text.utf8)) else {
            throw Failure(description: "no full answer in the reply", dollars: dollars)
        }
        return Reply(answer: answer, dollars: dollars, seconds: Date.now.timeIntervalSince(start), tokensOut: usage?["output_tokens"] as? Int)
    }
}
