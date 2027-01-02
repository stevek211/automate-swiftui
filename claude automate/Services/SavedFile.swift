import Foundation

/// Reads and writes the JSON files that hold what someone saved. Service history and documents are only on the phone,
/// so a file that can't be read is put aside, never replaced with an empty one.
enum SavedFile {

    /// nil when there is no file yet, or it can't be read.
    static func read<T: Decodable>(_ type: T.Type, from url: URL, what: String) -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            return try JSONDecoder().decode(type, from: Data(contentsOf: url))
        } catch {
            // The account's id stays in the name, so deleting the account deletes this too.
            let name = url.deletingPathExtension().lastPathComponent
            let aside = url.deletingLastPathComponent().appendingPathComponent("\(name).unreadable-\(Int(Date.now.timeIntervalSince1970)).json")
            let isKept = (try? FileManager.default.moveItem(at: url, to: aside)) != nil
            print("Couldn't read saved \(what): \(error)")
            ErrorReporter.report(error, "Saved \(what) couldn't be read", feature: .savedData, details: ["old file kept": isKept ? "yes" : "no"])
            return nil
        }
    }

    static func write(_ value: some Encodable, to url: URL, what: String) {
        do {
            try JSONEncoder().encode(value).write(to: url, options: .atomic)
        } catch {
            print("Failed to save \(what): \(error)")
            ErrorReporter.report(error, "Saving \(what) on the phone failed", feature: .savedData)
        }
    }
}
