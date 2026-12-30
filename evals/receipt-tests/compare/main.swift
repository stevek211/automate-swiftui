import CryptoKit
import Foundation
import ImageIO
import PDFKit

// Reads each visit with every reader and scores it against answers.json.

/// What a reader found.
struct Reading {
    struct Service { var name: String; var cost: Double? }
    var shop: String?, date: String?, mileage: Int?, total: Double?
    var services: [Service], recommended: [String]
    var doubts = ReceiptDoubts()
}

/// The correct answers for one visit. Names are patterns, since readers word things differently.
struct Answer: Codable {
    /// anyCost: the receipt doesn't give this job a price of its own, such as one labor charge for two jobs.
    /// orCost: a second price that's just as right, such as with a tire tax left out.
    struct Service: Codable { var name: String; var cost: Double?; var anyCost: Bool?; var orCost: Double? }
    struct Car: Codable { var year: Int, make: String, model: String, mileage: Int }
    /// The visit's pages. Left out when it's the one file it's named after.
    var files: [String]?
    /// The car it's saved to, for the checks that need one.
    var car: Car?
    /// The date is a pattern too: a visit can have a drop-off day and an invoice day.
    var shop: String?, date: String?, mileage: Int?, total: Double?
    /// Things the receipt only hints at, so leaving them blank is right too.
    var mayBeBlank: [String]?
    /// The receipt itself has the wrong mileage, so the app should say so even when it's read correctly.
    var mileageLooksWrong: Bool?
    var services: [Service], recommended: [String]
    /// Fine to list as done, but not required.
    var optional: [String]?
    /// Fine to list as suggested, but not required. Any other suggestion is made up.
    var maySuggest: [String]?
    /// Suggested work that must not be listed as done. Defaults to `recommended`.
    var notDone: [String]?
}

let folder = URL(filePath: CommandLine.arguments[1])
let arguments = Array(CommandLine.arguments.dropFirst(2))
let options = Set(arguments)
func values(_ option: String) -> [String] { arguments.indices.dropLast().filter { arguments[$0] == option }.map { arguments[$0 + 1] } }

let answers = try JSONDecoder().decode([String: Answer].self, from: Data(contentsOf: folder.appending(path: "answers.json")))
/// --only camry reads just the visits with "camry" in their name.
let visits = answers.keys.sorted().filter { visit in values("--only").isEmpty || values("--only").contains { visit.localizedCaseInsensitiveContains($0) } }
let setups = (values("--setup").isEmpty ? ["gpt-6-luna,original,2400,low"] : values("--setup")).map(Setup.init)
let runs = values("--runs").first.flatMap(Int.init) ?? 1
/// Dollars, for every OpenAI run ever made from this folder.
let limit = 1.0

let day = DateFormatter(); day.dateFormat = "yyyy-MM-dd"; day.locale = Locale(identifier: "en_US_POSIX")

func pages(of visit: String) throws -> [CGImage] {
    try (answers[visit]!.files ?? [visit]).flatMap { file -> [CGImage] in
        let url = folder.appending(path: file)
        if url.pathExtension.lowercased() == "pdf" {
            guard let document = PDFDocument(url: url) else { return [] }
            return (0..<document.pageCount).compactMap { document.page(at: $0).flatMap(ReceiptReader.picture) }
        }
        // Upright and at full size, whichever way the phone was held.
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 6000,
              ] as CFDictionary) else { throw CocoaError(.fileReadCorruptFile) }
        return [image]
    }
}

func onPhone(_ visit: String, usesModel: Bool) async throws -> ReceiptReader.Result {
    if answers[visit]!.files == nil, visit.lowercased().hasSuffix(".pdf") {
        return try await ReceiptReader.read(pdf: Data(contentsOf: folder.appending(path: visit)), usesModel: usesModel)
    }
    return try await ReceiptReader.read(photos: try pages(of: visit), usesModel: usesModel)
}

/// Runs the app's own checks on what was read.
func reading(_ result: ReceiptReader.Result, _ answer: ReceiptAnswer?, visit: String) -> Reading {
    let d = result.details
    let car = answers[visit]!.car.map { ReceiptCar(year: $0.year, make: $0.make, model: $0.model, mileage: $0.mileage) }
    return Reading(shop: d.shop, date: d.date.map(day.string), mileage: d.mileage, total: d.total,
                   services: d.services.map { .init(name: $0.name, cost: $0.cost) }, recommended: d.recommended,
                   doubts: car.map { ReceiptCheck.doubts(in: result, answer: answer, car: $0) } ?? result.doubts)
}

// MARK: - Scoring

struct Score {
    var right = 0, missing = 0, wrong = 0
    /// Wrong mileages and totals, and how many of those the app wouldn't have warned about.
    var wrongNumbers = 0, unflagged = 0
    /// Warnings about something that was right.
    var falseAlarms = 0
    var suggestedAsDone = 0, madeUp = 0
    var notes: [String] = []

    mutating func field<T: Equatable>(_ name: String, _ got: T?, _ want: T?, doubt: String? = nil, isNumber: Bool = false, same: (T, T) -> Bool = { $0 == $1 }) {
        let isRight: Bool
        switch (got, want) {
        case (nil, nil): isRight = true
        case (nil, let want?): missing += 1; notes.append("\(name) missing (\(want))"); return
        case (let got?, nil): isRight = false; notes.append("\(name) should be blank, read \(got)")
        case (let got?, let want?):
            isRight = same(got, want)
            if !isRight { notes.append("\(name) \(got), should be \(want)") }
        }
        if isRight { right += 1 } else { wrong += 1 }
        if let doubt { notes.append("  \(isRight ? "false alarm" : "flagged"): \(doubt)") }
        if isRight, doubt != nil { falseAlarms += 1 }
        if !isRight, isNumber { wrongNumbers += 1; if doubt == nil { unflagged += 1; notes.append("  NOT FLAGGED") } }
    }

    static func += (a: inout Score, b: Score) {
        a.right += b.right; a.missing += b.missing; a.wrong += b.wrong
        a.wrongNumbers += b.wrongNumbers; a.unflagged += b.unflagged; a.falseAlarms += b.falseAlarms
        a.suggestedAsDone += b.suggestedAsDone; a.madeUp += b.madeUp
    }
}

func matches(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
func money(_ value: Double?) -> String { value.map { String(format: "$%.2f", $0) } ?? "no price" }

func score(_ reading: Reading, _ answer: Answer) -> Score {
    var score = Score(), answer = answer
    for field in answer.mayBeBlank ?? [] {
        switch field {
        case "shop": answer.shop = reading.shop == nil ? nil : answer.shop
        case "date": answer.date = reading.date == nil ? nil : answer.date
        case "mileage": answer.mileage = reading.mileage == nil ? nil : answer.mileage
        case "total": answer.total = reading.total == nil ? nil : answer.total
        default: fatalError("mayBeBlank: \(field)?")
        }
    }
    score.field("shop", reading.shop, answer.shop) { matches($0, $1) }
    score.field("date", reading.date, answer.date, doubt: reading.doubts.date) { matches($0, "^(\($1))$") }
    let isWarnedRightly = answer.mileageLooksWrong == true && reading.mileage == answer.mileage && reading.doubts.mileage != nil
    if answer.mileageLooksWrong == true, reading.doubts.mileage == nil { score.unflagged += 1; score.notes.append("  NOT FLAGGED: the mileage printed is wrong") }
    score.field("mileage", reading.mileage, answer.mileage, doubt: isWarnedRightly ? nil : reading.doubts.mileage, isNumber: true)
    // The app shows a blank total and $0.00 the same way when every job was free.
    let isFree = (reading.total ?? 0) == 0 && (answer.total ?? 0) == 0
    score.field("total", isFree ? answer.total : reading.total, answer.total, doubt: answer.total == nil && reading.total == nil ? nil : reading.doubts.total, isNumber: true) { abs($0 - $1) < 0.005 }
    // With no total the app shows the prices added up, so it has to say that's what they are.
    if reading.total == nil, reading.services.contains(where: { ($0.cost ?? 0) > 0 }), reading.doubts.total == nil {
        score.unflagged += 1; score.notes.append("  NOT FLAGGED: no total, so the prices are added up")
    }
    if let car = reading.doubts.car { score.falseAlarms += 1; score.notes.append("  false alarm: \(car)") }

    var left = reading.services
    for want in answer.services {
        guard let index = left.firstIndex(where: { matches($0.name, want.name) }) else {
            score.missing += 1; score.notes.append("work missing: \(want.name)"); continue
        }
        let got = left.remove(at: index)
        // No price where the receipt has none, or $0.00 for free work, both read as free.
        if want.anyCost == true || [want.cost ?? 0, want.orCost].compactMap({ $0 }).contains(where: { abs((got.cost ?? 0) - $0) < 0.005 }) { score.right += 1 } else {
            score.wrong += 1; score.notes.append("\(got.name) \(money(got.cost)), should be \(money(want.cost))")
        }
    }
    let suggested = answer.notDone ?? answer.recommended
    for extra in left {
        if suggested.contains(where: { matches(extra.name, $0) }) {
            score.suggestedAsDone += 1; score.wrong += 1; score.notes.append("SUGGESTED ONLY, listed as done: \(extra.name)")
        } else if !(answer.optional ?? []).contains(where: { matches(extra.name, $0) }) {
            score.wrong += 1; score.notes.append("not a job on this receipt: \(extra.name)")
        }
    }
    for want in answer.recommended {
        if reading.recommended.contains(where: { matches($0, want) }) { score.right += 1 } else {
            score.missing += 1; score.notes.append("suggestion missing: \(want)")
        }
    }
    let known = answer.recommended + (answer.maySuggest ?? [])
    for extra in reading.recommended where !known.contains(where: { matches(extra, $0) }) {
        score.madeUp += 1; score.wrong += 1; score.notes.append("made-up suggestion: \(extra)")
    }
    return score
}

// MARK: - Run

struct Run { var visit: String; var reading: Reading?; var error: String?; var seconds = 0.0; var dollars = 0.0 }

/// A phone reading in a form that can be saved.
struct Kept: Codable {
    struct Service: Codable { var name: String; var cost: Double?; var passed: Bool? }
    var shop: String?, date: Date?, mileage: Int?, total: Double?, services: [Service], recommended: [String]
    var text: String, isMileageExact: Bool, seconds: Double

    init(_ r: ReceiptReader.Result, seconds: Double) {
        let d = r.details
        (shop, date, mileage, total, recommended) = (d.shop, d.date, d.mileage, d.total, d.recommended)
        services = d.services.map { .init(name: $0.name, cost: $0.cost, passed: $0.passed) }
        (text, isMileageExact, self.seconds) = (r.text, r.isMileageExact, seconds)
    }

    var result: ReceiptReader.Result {
        .init(details: ReceiptDetails(shop: shop, date: date, mileage: mileage, services: services.map { .init(name: $0.name, cost: $0.cost, passed: $0.passed) },
                                      recommended: recommended, total: total), isMileageExact: isMileageExact, text: text)
    }
}

let phoneVersion = SHA256.hash(data: try ["ReceiptParser", "ReceiptReader"].reduce(Data()) {
    $0 + (try Data(contentsOf: URL(filePath: "../../../claude automate/Services/\($1).swift")))
}).prefix(4).map { String(format: "%02x", $0) }.joined()

/// One at a time, as in the app: Apple's text recognition has crashed when several ran at once.
var phoneResults: [String: ReceiptReader.Result] = [:]
func phone(usesModel: Bool) async -> [Run] {
    var runs: [Run] = []
    for visit in visits {
        let start = Date.now
        do {
            // Kept until the reader's code changes, since it gives the same answer every time.
            let file = folder.appending(path: "replies/phone-\(phoneVersion)/\(visit).\(usesModel ? "model" : "rules").json")
            let kept: Kept
            if let data = try? Data(contentsOf: file) { kept = try JSONDecoder().decode(Kept.self, from: data) } else {
                kept = Kept(try await onPhone(visit, usesModel: usesModel), seconds: Date.now.timeIntervalSince(start))
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(kept).write(to: file)
            }
            if usesModel { phoneResults[visit] = kept.result }
            runs.append(Run(visit: visit, reading: reading(kept.result, nil, visit: visit), seconds: kept.seconds))
        } catch { runs.append(Run(visit: visit, error: "\(error)", seconds: Date.now.timeIntervalSince(start))) }
    }
    return runs
}

var readers: [(String, [Run])] = [("On-phone, with Apple's model", await phone(usesModel: true))]
if !options.contains("--openai") { readers.append(("On-phone, rules only", await phone(usesModel: false))) }

/// What has been spent, one line per read.
let ledger = folder.appending(path: "spent.txt")
var spent = ((try? String(contentsOf: ledger, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { Double($0.split(separator: " ")[0]) }.reduce(0, +)
func spend(_ dollars: Double, on what: String) throws {
    spent += dollars
    // Added to the end in one write, so runs at the same time don't lose each other's lines.
    let file = open(ledger.path, O_WRONLY | O_APPEND | O_CREAT, 0o600)
    defer { close(file) }
    let line = Array((String(format: "%.6f", dollars) + " \(what)\n").utf8)
    guard file >= 0, write(file, line, line.count) == line.count else { throw CocoaError(.fileWriteUnknown) }
}

if options.contains("--openai") {
    let key = ProcessInfo.processInfo.environment["OPENAI_API_KEY"] ?? ""
    let prompt = try Data(contentsOf: OpenAIReader.promptFile)
    // A changed prompt is a new question, so its replies are kept apart.
    let version = SHA256.hash(data: prompt).prefix(4).map { String(format: "%02x", $0) }.joined()
    for setup in setups {
        let saved = folder.appending(path: "replies/\(version)/\(setup.name)")
        struct Job { var visit: String; var url: URL; var pages: [Data] }
        var jobs: [Job] = [], estimate = 0.0
        for visit in visits {
            let urls = (1...runs).map { saved.appending(path: "\(visit).\($0).json") }.filter { !FileManager.default.fileExists(atPath: $0.path) }
            if urls.isEmpty && !options.contains("--pictures") { continue }
            var jpegs: [Data] = []
            for page in try pages(of: visit) {
                jpegs.append(ReceiptPage.jpeg(page, longestSide: setup.longestSide)!)
            }
            // --pictures <folder> saves exactly what would be sent.
            if let pictures = values("--pictures").first {
                for (index, jpeg) in jpegs.enumerated() { try jpeg.write(to: URL(filePath: pictures).appending(path: "\(visit)-\(index + 1).jpg")) }
            }
            jobs += urls.map { Job(visit: visit, url: $0, pages: jpegs) }
            estimate += Double(urls.count) * setup.estimate(pages: jpegs.count)
        }
        print(String(format: "\n%@: %d reads to send, at most $%.3f. Spent so far $%.3f of $%.2f.", setup.name, jobs.count, estimate, spent, limit))
        if !jobs.isEmpty {
            guard options.contains("--send") else { print("Nothing was sent. Add --send to send them."); continue }
            guard !key.isEmpty else { print("Add OPENAI_API_KEY to evals/receipt-tests/service.env first."); exit(1) }
            guard spent + estimate <= limit else { print("That could pass the $\(limit) limit, so nothing was sent."); continue }
            try FileManager.default.createDirectory(at: saved, withIntermediateDirectories: true)
            for start in stride(from: 0, to: jobs.count, by: 10) {
                let batch = jobs[start..<min(start + 10, jobs.count)].map { job in
                    (job, Task.detached { try await OpenAIReader.read(job.pages, setup: setup, prompt: prompt, key: key) })
                }
                for (job, task) in batch {
                    do {
                        let reply = try await task.value
                        try JSONEncoder().encode(reply).write(to: job.url)
                        try spend(reply.dollars, on: "\(setup.name), \(job.visit)")
                    } catch {
                        if let failure = error as? OpenAIReader.Failure { try spend(failure.dollars, on: "failed: \(setup.name), \(job.visit)") }
                        print("  \(job.visit): FAILED \(error)")
                    }
                }
            }
        }
        var all: [Run] = [], changed: [String] = []
        for visit in visits {
            let replies = (1...runs).compactMap { try? JSONDecoder().decode(OpenAIReader.Reply.self, from: Data(contentsOf: saved.appending(path: "\(visit).\($0).json"))) }
            if replies.count < runs { all.append(Run(visit: visit, error: "\(runs - replies.count) of \(runs) reads failed")) }
            all += replies.map { Run(visit: visit, reading: reading($0.answer.result(checkedAgainst: phoneResults[visit]), $0.answer, visit: visit), seconds: $0.seconds, dollars: $0.dollars) }
            let facts = Set(replies.map { "\($0.answer.date ?? "") \($0.answer.mileage ?? 0) \($0.answer.total ?? -1) \($0.answer.services.count)" })
            if facts.count > 1 { changed.append(visit) }
        }
        readers.append((setup.name + (changed.isEmpty ? "" : " (answer changed between reads: \(changed.joined(separator: ", ")))"), all))
    }
}

var summary: [String] = []
for (name, runs) in readers {
    print("\n== \(name)")
    var all = Score(), failed = 0
    for run in runs {
        guard let reading = run.reading else { failed += 1; print("  \(run.visit): FAILED \(run.error ?? "")"); continue }
        let s = score(reading, answers[run.visit]!)
        all += s
        print("  \(run.visit): \(s.right) right, \(s.missing) missing, \(s.wrong) wrong")
        for note in s.notes { print("      \(note)") }
    }
    let total = max(1, all.right + all.missing + all.wrong), count = Double(max(runs.count, 1))
    summary.append("""
        \(name)
          \(all.right) of \(total) right (\(all.right * 100 / total)%), \(all.missing) missing, \(all.wrong) wrong, \(failed) failed
          wrong mileage or total \(all.wrongNumbers), not flagged \(all.unflagged) | false alarms \(all.falseAlarms) | suggested listed as done \(all.suggestedAsDone) | made-up suggestions \(all.madeUp)
          \(String(format: "%.1f s and $%.4f each", runs.map(\.seconds).reduce(0, +) / count, runs.map(\.dollars).reduce(0, +) / count))
        """)
}
print("\n" + summary.joined(separator: "\n"))
