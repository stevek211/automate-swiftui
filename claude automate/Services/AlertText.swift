import Foundation
import Synchronization

/// What an alert may say, and which errors deserve one. Kept apart from ErrorReporter so it can be tested without Sentry.
nonisolated enum AlertText {

    /// Takes out anything that could say who someone is or open their account, in case an error repeats it.
    static func scrub(_ text: String) -> String {
        let rules = [
            (#"[\w.+-]+@[\w-]+\.[\w.-]+"#, "[email]"),
            (#"\beyJ[\w-]+\.[\w-]+\.[\w-]*"#, "[token]"),
            (#"(?i)\bBearer\s+[\w.-]+"#, "[token]"),
            (#"(?i)\b[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\b"#, "[id]"),
            (#"(?i)\b(?=[A-HJ-NPR-Z]*\d)(?=\d*[A-HJ-NPR-Z])[A-HJ-NPR-Z0-9]{17}\b"#, "[VIN]"),
            (#"(https?://[^\s?"']+)\?[^\s"']*"#, "$1"),
            (#"file://\S+|/(private/)?var/\S+"#, "[file]")
        ]
        let clean = rules.reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: .regularExpression) }
        return String(clean.prefix(500))
    }

    static func describe(_ error: Error) -> String {
        // Its own description can quote the data that couldn't be read.
        if let error = error as? DecodingError {
            func path(_ context: DecodingError.Context) -> String {
                context.codingPath.map { $0.intValue == nil ? $0.stringValue : "#" }.joined(separator: ".")
            }
            return switch error {
            case .typeMismatch(let type, let context): "expected \(type) at \(path(context))"
            case .valueNotFound(let type, let context): "no \(type) at \(path(context))"
            case .keyNotFound(let key, let context): "no \(key.stringValue) at \(path(context))"
            case .dataCorrupted(let context): "not valid at \(path(context))"
            @unknown default: "couldn't be decoded"
            }
        }
        let plain = error as NSError
        // File errors quote the file's name, which can be what someone called their document.
        if plain.domain == NSCocoaErrorDomain { return "\(plain.domain) \(plain.code)" }
        return scrub("\(plain.domain) \(plain.code): \(error.localizedDescription)")
    }

    /// Not a fault of ours: the person closed something, or the phone has no connection.
    static func isExpected(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        let plain = error as NSError
        switch plain.domain {
        case NSURLErrorDomain:
            // cancelled, connection lost, not connected, roaming off, mobile data off
            if [-999, -1005, -1009, -1018, -1020].contains(plain.code) { return true }
        case NSCocoaErrorDomain:
            if plain.code == CocoaError.userCancelled.rawValue { return true }
        case "com.apple.AuthenticationServices.AuthorizationError":
            if plain.code == 1001 { return true }
        case "com.apple.AuthenticationServices.WebAuthenticationSession":
            if plain.code == 1 { return true }
        default: break
        }
        return (plain.userInfo[NSUnderlyingErrorKey] as? Error).map(isExpected) ?? false
    }

    private static let lastSent = Mutex<[String: Date]>([:])

    /// False when the same problem was sent in the last 10 minutes, so a loop can't use up the month's alerts.
    static func isFirst(_ group: String, now: Date = .now) -> Bool {
        lastSent.withLock { sent in
            if let last = sent[group], now.timeIntervalSince(last) < 600 { return false }
            sent[group] = now
            return true
        }
    }
}
