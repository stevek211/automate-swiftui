import AppKit
import PDFKit

// Draws made-up receipts, reads them with the app's real reader and checks the answers.

struct Line { var left: String; var right = ""; var size: CGFloat = 13; var bold = false }
struct Sample {
    var name: String, lines: [Line]
    var shop: String?, date: String?, miles: Int?, total: Double?
    /// A word each service must contain, with its cost.
    var services: [(String, Double?)]
    var recommended: [String] = []
}

let samples = [
    Sample(name: "design", lines: [
        Line(left: "Mission Auto", right: "PAID", size: 26, bold: true), Line(left: "FREMONT, CA     /     INV 00482"),
        Line(left: "Date     Dec 27, 2026"), Line(left: "Vehicle  2022 Honda CR-V LX"), Line(left: "Miles    47,230"), Line(left: ""),
        Line(left: "Oil & filter change", right: "$89.00"), Line(left: "Brake inspection", right: "$0.00"), Line(left: ""),
        Line(left: "RECOMMENDED / NOT PERFORMED"), Line(left: "Replace cabin air filter"), Line(left: ""),
        Line(left: "Total paid", right: "$89.00", size: 18, bold: true),
    ], shop: "Mission Auto", date: "2026-12-27", miles: 47230, total: 89, services: [("oil", 89), ("brake", 0)], recommended: ["cabin"]),
    Sample(name: "dealer", lines: [
        Line(left: "VALLEY HONDA SERVICE", size: 22, bold: true), Line(left: "4100 Stevens Creek Blvd, San Jose, CA 95129"), Line(left: "Phone (408) 555-0144"),
        Line(left: "Invoice Date: 03/14/2025", right: "RO# 448120"), Line(left: "Odometer In: 61,874", right: "Odometer Out: 61,876"),
        Line(left: "VIN 1HGCV1F30JA000000"), Line(left: "DESCRIPTION", right: "AMOUNT"),
        Line(left: "LABOR OIL CHANGE SERVICE", right: "45.00"), Line(left: "SYNTHETIC OIL 0W-20 5 QT", right: "42.50"), Line(left: "FILTER, OIL", right: "9.75"),
        Line(left: "TIRE ROTATION", right: "24.95"), Line(left: "MULTI-POINT INSPECTION PASSED", right: "0.00"), Line(left: "SHOP SUPPLIES", right: "4.80"),
        Line(left: "SUBTOTAL", right: "127.00"), Line(left: "SALES TAX 9.375%", right: "5.35"), Line(left: "TOTAL DUE", right: "$132.35", bold: true),
        Line(left: "Declined: Brake fluid flush", right: "$139.95"), Line(left: "Next service due at 66,874 miles or 09/14/2025"),
        Line(left: "Parts warranty 12 months / 12,000 miles"),
    ], shop: "Valley honda service", date: "2025-03-14", miles: 61874, total: 132.35, services: [("oil", 97.25), ("rotation", 24.95), ("inspection", 0)], recommended: ["brake fluid"]),
    Sample(name: "brakes", lines: [
        Line(left: "Joe's Brake & Tire", size: 24, bold: true), Line(left: "Repair Order 7781"), Line(left: "11/02/2024 3:15 PM"), Line(left: "2019 Toyota Camry SE  98,412 mi"),
        Line(left: "Replace front brake pads", right: "$189.99"), Line(left: "Resurface front rotors", right: "$80.00"), Line(left: "Wheel alignment", right: "$109.95"),
        Line(left: "Tax", right: "$17.10"), Line(left: "Total", right: "$397.04", bold: true), Line(left: "Visa ****4242", right: "$397.04"),
    ], shop: "Joe's Brake & Tire", date: "2024-11-02", miles: 98412, total: 397.04, services: [("pads", 189.99), ("rotors", 80), ("alignment", 109.95)]),
    Sample(name: "no mileage", lines: [
        Line(left: "Quick Battery Co", size: 24, bold: true), Line(left: "Date: 2026-01-09"), Line(left: "Battery replacement", right: "$214.00"), Line(left: "Total", right: "$214.00"),
        Line(left: "Come back every 5,000 miles!"),
    ], shop: "Quick Battery Co", date: "2026-01-09", miles: nil, total: 214, services: [("battery", 214)]),
    Sample(name: "small shop", lines: [
        Line(left: "RAMIREZ AUTO REPAIR LLC", size: 20, bold: true), Line(left: "221 Main St"), Line(left: "5 Aug 2025"),
        Line(left: "Mileage", right: "Plate"), Line(left: "128,900", right: "8ABC123"),
        Line(left: "1  Coolant flush", right: "$120.00"), Line(left: "2  Spark plugs (4)", right: "$164.00"), Line(left: "Check battery - good", right: "N/C"),
        Line(left: "Discount", right: "-$20.00"), Line(left: "Amount paid", right: "$264.00", bold: true),
        Line(left: "Suggested: rear shocks, drive belt"),
    ], shop: "Ramirez auto repair LLC", date: "2025-08-05", miles: 128900, total: 264, services: [("coolant", 120), ("spark", 164), ("battery", 0)], recommended: ["shocks", "belt"]),
    Sample(name: "free visit", lines: [
        Line(left: "LAKESIDE MOTORS", size: 24, bold: true), Line(left: "*INVOICE*  PAGE 1"), Line(left: "MILEAGE IN/OUT", right: "INV. DATE"),
        Line(left: "8450/8452   PO 512.00  CASH", right: "12MAY26"), Line(left: "IN SVC. DATE 03FEB24"), Line(left: "R.O. OPENED 08:10 12MAY26"),
        Line(left: "OIL & FILTER CHANGE", right: "N/C"), Line(left: "8450 PERFORMED AND COMPLETED MULTI POINT INSPECTION."),
        Line(left: "PREVIOUS ESTIMATE: 212.40", right: "NEW ESTIMATE: 0.00"), Line(left: "LABOR AMOUNT", right: "0.00"), Line(left: "GAS, OIL, LUBE", right: "0.00"),
        Line(left: "TOTAL CHARGES", right: "0.00", bold: true),
    ], shop: "Lakeside Motors", date: "2026-05-12", miles: 8450, total: 0, services: [("oil", 0), ("inspection", 0)]),
    Sample(name: "not a receipt", lines: [Line(left: "Happy Birthday Sam", size: 26), Line(left: "See you at the park")],
           shop: nil, date: nil, miles: nil, total: nil, services: []),
]

let page = CGSize(width: 480, height: 640)

func draw(_ sample: Sample) {
    NSColor.white.setFill(); CGRect(origin: .zero, size: page).fill()
    var y = page.height - 50
    for line in sample.lines {
        let font = line.bold ? NSFont.boldSystemFont(ofSize: line.size) : NSFont.monospacedSystemFont(ofSize: line.size, weight: .regular)
        let style: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        (line.left as NSString).draw(at: CGPoint(x: 28, y: y), withAttributes: style)
        let width = (line.right as NSString).size(withAttributes: style).width
        (line.right as NSString).draw(at: CGPoint(x: page.width - 28 - width, y: y), withAttributes: style)
        y -= line.size + 13
    }
}

func pdf(_ sample: Sample) -> Data {
    let data = NSMutableData(); var box = CGRect(origin: .zero, size: page)
    let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
    context.beginPDFPage(nil)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    draw(sample); context.endPDFPage(); context.closePDF()
    return data as Data
}

/// The receipt lying crooked on a gray table.
func photo(_ sample: Sample, degrees: CGFloat) -> CGImage {
    let scale: CGFloat = 2.5, size = CGSize(width: 620, height: 780)
    let context = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.scaleBy(x: scale, y: scale)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    NSColor(white: 0.8, alpha: 1).setFill(); CGRect(origin: .zero, size: size).fill()
    context.translateBy(x: size.width / 2, y: size.height / 2)
    context.rotate(by: degrees * .pi / 180)
    context.translateBy(x: -page.width / 2, y: -page.height / 2)
    draw(sample)
    return context.makeImage()!
}

var failures = 0
let day = DateFormatter(); day.dateFormat = "yyyy-MM-dd"; day.locale = Locale(identifier: "en_US_POSIX")

func check(_ label: String, _ sample: Sample, _ result: ReceiptReader.Result, isPDF: Bool) {
    var problems: [String] = []
    let d = result.details
    func expect(_ ok: Bool, _ what: String) { if !ok { problems.append(what) } }
    if sample.services.isEmpty {
        expect(d.isEmpty, "should be empty: \(d)")
    } else {
        expect(d.shop?.lowercased() == sample.shop?.lowercased(), "shop \(d.shop ?? "nil")")
        expect(d.date.map(day.string) == sample.date, "date \(d.date.map(day.string) ?? "nil")")
        expect(d.mileage == sample.miles, "miles \(d.mileage.map(String.init) ?? "nil")")
        expect(d.total == sample.total, "total \(d.total.map { "\($0)" } ?? "nil")")
        expect(d.services.count == sample.services.count, "service count")
        for (word, cost) in sample.services {
            let match = d.services.first { $0.name.lowercased().contains(word) }
            expect(match != nil && abs((match?.cost ?? -1) - (cost ?? -1)) < 0.005, "\(word) \(cost ?? -1)")
        }
        expect(d.recommended.count == sample.recommended.count && sample.recommended.allSatisfy { word in d.recommended.contains { $0.lowercased().contains(word) } }, "recommended")
        if sample.miles != nil { expect(result.isMileageExact == isPDF, "exact mileage \(result.isMileageExact)") }
    }
    if problems.isEmpty { print("ok    \(label)") } else {
        failures += 1
        print("FAIL  \(label): \(problems.joined(separator: "; "))\n      services \(d.services.map { "\($0.name)=\($0.cost.map { "\($0)" } ?? "nil")" }), recommended \(d.recommended)")
    }
}

enum Input { case photo(CGImage), pdf(Data) }
struct Job { var label: String; var sample: Sample; var input: Input; var usesModel: Bool }
var jobs: [Job] = []
for sample in samples {
    var inputs: [(String, Input)] = [0, 3, -6].map { ("photo at \($0)°", .photo(photo(sample, degrees: CGFloat($0)))) }
    inputs.append(("PDF", .pdf(pdf(sample))))
    for (name, input) in inputs {
        jobs.append(Job(label: "\(sample.name), \(name), rules only", sample: sample, input: input, usesModel: false))
        jobs.append(Job(label: "\(sample.name), \(name)", sample: sample, input: input, usesModel: true))
    }
}

func read(_ job: Job) async throws -> ReceiptReader.Result {
    switch job.input {
    case .photo(let image): try await ReceiptReader.read(photos: [image], usesModel: job.usesModel)
    case .pdf(let data): try await ReceiptReader.read(pdf: data, usesModel: job.usesModel)
    }
}

if ProcessInfo.processInfo.environment["PART"].map({ $0 == "0" }) ?? true {
    failures += runChecks()
    failures += await runServiceChecks(receipt: photo(samples[0], degrees: 0), blank: photo(Sample(name: "blank", lines: [], services: []), degrees: 0))
}

// run.sh starts four of these, each taking every fourth job. Reads inside one process go one at a time, as in the
// app: Apple's text recognition has crashed when several ran at once.
let part = ProcessInfo.processInfo.environment["PART"].flatMap(Int.init)
for (index, job) in jobs.enumerated() where part == nil || index % 4 == part {
    let isPDF = if case .pdf = job.input { true } else { false }
    do { check(job.label, job.sample, try await read(job), isPDF: isPDF) }
    catch { failures += 1; print("FAIL  \(job.label): \(error)") }
}

// Saves the samples as files, for trying them in the simulator.
if CommandLine.arguments.count > 1 {
    let folder = URL(filePath: CommandLine.arguments[1])
    for sample in samples {
        try pdf(sample).write(to: folder.appending(path: "\(sample.name).pdf"))
        let image = NSBitmapImageRep(cgImage: photo(sample, degrees: -3))
        try image.representation(using: .jpeg, properties: [.compressionFactor: 0.9])!.write(to: folder.appending(path: "\(sample.name).jpg"))
    }
    // The right answers, for compare/run.sh.
    var answers: [String: Any] = [:]
    for sample in samples {
        let answer: [String: Any?] = [
            "shop": sample.shop, "date": sample.date, "mileage": sample.miles, "total": sample.total, "recommended": sample.recommended,
            "services": sample.services.map { ["name": $0.0, "cost": $0.1 as Any] },
        ]
        for type in ["pdf", "jpg"] { answers["\(sample.name).\(type)"] = answer.mapValues { $0 ?? NSNull() } }
    }
    try JSONSerialization.data(withJSONObject: answers).write(to: folder.appending(path: "answers.json"))
}

if part ?? 0 > 0 {} else if case .available = ReceiptModelStatus.current { print("On-device model: used") } else { print("On-device model: not available here, rules only") }
if part == nil || failures > 0 { print(failures == 0 ? "All passed" : "\(failures) failed") }
exit(failures == 0 ? 0 : 1)
