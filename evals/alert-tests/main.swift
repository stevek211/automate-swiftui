import Foundation

/// Stands in for Sentry and remembers what it was told.
enum ErrorReporter {
    enum Feature { case savedData }
    nonisolated(unsafe) static var told: [String] = []
    static func report(_ error: Error, _ name: String, feature: Feature, details: [String: String] = [:]) {
        told.append("\(name) | \(AlertText.describe(error)) | \(details)")
    }
}

var failed = 0
func check(_ name: String, _ passed: Bool) {
    print(passed ? "ok  " : "FAIL", name)
    if !passed { failed += 1 }
}

// What alerts may say
check("emails, VINs and ids go", AlertText.scrub("a.b@c.com 1HGCM82633A004352 3f2504e0-4f89-41d3-9a0c-0305e82c3301") == "[email] [VIN] [id]")
check("sign-in tokens go", AlertText.scrub("Bearer abc.def eyJhbGci.eyJpc3Mi.sig") == "[token] [token]")
check("the end of a web address goes", AlertText.scrub("https://x.com/a?vin=1&b=2 failed") == "https://x.com/a failed")
check("places on the phone go", AlertText.scrub("at /var/mobile/Containers/x.pdf") == "at [file]")
check("cars and long numbers stay", AlertText.scrub("2018 Subaru Outback 12345678901234567") == "2018 Subaru Outback 12345678901234567")
let named = CocoaError(.fileReadNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "“Jo's insurance.pdf” couldn't be opened"])
check("a document's name stays on the phone", !AlertText.describe(named).contains("Jo"))

// Which errors deserve one
check("closing something isn't a problem", AlertText.isExpected(CancellationError()) && AlertText.isExpected(URLError(.cancelled)))
check("no connection isn't a problem", AlertText.isExpected(URLError(.notConnectedToInternet)))
check("no connection inside another error isn't either", AlertText.isExpected(NSError(domain: "x", code: 1, userInfo: [NSUnderlyingErrorKey: URLError(.notConnectedToInternet)])))
check("a slow or broken server is", !AlertText.isExpected(URLError(.timedOut)) && !AlertText.isExpected(URLError(.badServerResponse)))
let now = Date.now
check("once in ten minutes", AlertText.isFirst("a", now: now) && !AlertText.isFirst("a", now: now + 60) && AlertText.isFirst("b", now: now) && AlertText.isFirst("a", now: now + 601))

// Saved files
struct Service: Codable, Equatable { let name: String, mileage: Int }
let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let account = UUID().uuidString, file = folder.appendingPathComponent("autoguard_service_logs_\(account).json")
func names() -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()) ?? [] }
check("no file yet says nothing", SavedFile.read([Service].self, from: file, what: "services") == nil && ErrorReporter.told.isEmpty)
let saved = [Service(name: "Oil", mileage: 5000)]
SavedFile.write(saved, to: file, what: "services")
check("what's saved comes back", SavedFile.read([Service].self, from: file, what: "services") == saved && ErrorReporter.told.isEmpty)
let broken = Data(#"[{"name":"Oil change at Jo's","mileage":"oops"}]"#.utf8)
try broken.write(to: file)
check("an unreadable file gives nothing", SavedFile.read([Service].self, from: file, what: "services") == nil)
SavedFile.write([Service](), to: file, what: "services") // what the app does next
let aside = names().first { $0.contains("unreadable") }
check("but it's kept, whole", try aside.map { try Data(contentsOf: folder.appendingPathComponent($0)) } == broken)
check("and goes when the account does", aside?.contains(account) == true)
check("we hear where it broke, not what it said", ErrorReporter.told.count == 1 && ErrorReporter.told[0].contains("#.mileage") && !ErrorReporter.told[0].contains("Jo"))
SavedFile.write(saved, to: folder.appendingPathComponent("missing/x.json"), what: "services")
check("a failed save is reported", ErrorReporter.told.count == 2)
try? FileManager.default.removeItem(at: folder)

print(failed == 0 ? "All passed" : "\(failed) failed")
exit(failed == 0 ? 0 : 1)
