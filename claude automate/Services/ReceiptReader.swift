import CoreGraphics
import Foundation
import FoundationModels
import ImageIO
import PDFKit
import Vision

/// Reads a photo or PDF of a shop receipt. Everything happens on the phone.
nonisolated enum ReceiptReader {

    struct Result: Sendable {
        var details: ReceiptDetails
        /// The mileage came from a PDF's own text, not from a picture of it.
        var isMileageExact = false
        /// Every word the phone could read, to check numbers against.
        var text = ""
        var doubts = ReceiptDoubts()
        /// A different date that the phone read, when OpenAI read this one.
        var otherDate: Date?
    }

    enum ReadError: Error { case noText }

    /// The most pages one visit can have.
    static let maxPages = 6

    /// A visit's paperwork, for either reader.
    enum Source: Sendable {
        case photos([CGImage], CGImagePropertyOrientation = .up)
        case pdf(Data)
    }

    /// What the phone finds with fixed rules. Quick, and enough to check OpenAI's answer against.
    struct Draft: Sendable {
        var rows: [ReceiptRow]
        var result: Result
    }

    static func read(photos: [CGImage], usesModel: Bool = true) async throws -> Result {
        try await read(.photos(photos), usesModel: usesModel)
    }

    static func read(pdf data: Data, usesModel: Bool = true) async throws -> Result {
        try await read(.pdf(data), usesModel: usesModel)
    }

    private static func read(_ source: Source, usesModel: Bool) async throws -> Result {
        let draft = try await draft(of: source)
        return usesModel ? try await finish(draft) : draft.result
    }

    static func draft(of source: Source) async throws -> Draft {
        var rows: [ReceiptRow] = []
        var ownText = ""
        switch source {
        case .photos(let photos, let orientation):
            for photo in photos {
                try Task.checkCancellation()
                rows += try await self.rows(in: photo, orientation: orientation)
            }
        case .pdf(let data):
            guard let document = PDFDocument(data: data) else { throw ReadError.noText }
            for index in 0..<min(document.pageCount, maxPages) {
                try Task.checkCancellation()
                guard let page = document.page(at: index), let image = picture(of: page) else { continue }
                rows += try await self.rows(in: image, orientation: .up)
                ownText += (page.string ?? "") + "\n"
            }
        }
        guard !rows.isEmpty else { throw ReadError.noText }
        var result = Result(details: ReceiptParser.parse(rows), text: text(of: rows))
        if let mileage = result.details.mileage {
            let numbers = ownText.replacing(",", with: "").split { !$0.isNumber }
            result.isMileageExact = numbers.contains { $0 == String(mileage) }
        }
        return Draft(rows: rows, result: result)
    }

    /// Shops word and split work in endless ways, so the phone's own model sorts that part when it's
    /// available. The rules stand for anything it leaves out or that isn't on the receipt.
    static func finish(_ draft: Draft) async throws -> Result {
        var result = draft.result
        try Task.checkCancellation()
        if let sorted = try? await ReceiptModel.sort(draft.rows) {
            result.details = ReceiptModel.merge(sorted, into: result.details, rows: draft.rows)
        }
        try Task.checkCancellation()
        return result
    }

    private static func text(of rows: [ReceiptRow]) -> String { rows.map(\.text).joined(separator: "\n") }

    static func picture(of page: PDFPage) -> CGImage? {
        let bounds = page.bounds(for: .cropBox)
        let scale = 2200 / max(bounds.width, bounds.height, 1)
        let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        let turned = page.rotation % 180 != 0
        let image = page.thumbnail(of: turned ? CGSize(width: size.height, height: size.width) : size, for: .cropBox)
        #if canImport(UIKit)
        return image.cgImage
        #else
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        #endif
    }

    // MARK: - Text

    private static func rows(in image: CGImage, orientation: CGImagePropertyOrientation) async throws -> [ReceiptRow] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false // it "fixes" part names and numbers
        request.recognitionLanguages = [Locale.Language(identifier: "en-US")]
        let found = try await request.perform(on: image, orientation: orientation)
        let turned = [.left, .right, .leftMirrored, .rightMirrored].contains(orientation)
        let size = turned ? CGSize(width: image.height, height: image.width) : CGSize(width: image.width, height: image.height)

        return group(found.compactMap { item in
            guard let text = item.topCandidates(1).first?.string else { return nil }
            // Measured from the top of the picture, in pixels.
            func point(_ p: NormalizedPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: (1 - p.y) * size.height) }
            return Piece(text: ReceiptParser.latin(text), start: point(item.topLeft), end: point(item.topRight), foot: point(item.bottomLeft))
        })
    }

    struct Piece {
        var text: String
        /// Top left, top right and bottom left corners.
        var start, end, foot: CGPoint
    }

    /// Puts text back into lines. A photo is rarely straight, so it's leveled first: otherwise the
    /// price on the right lines up with the wrong service on the left.
    static func group(_ pieces: [Piece]) -> [ReceiptRow] {
        guard !pieces.isEmpty else { return [] }
        // The longest pieces give the steadiest angle.
        let longest = pieces.sorted { hypot($0.end.x - $0.start.x, $0.end.y - $0.start.y) > hypot($1.end.x - $1.start.x, $1.end.y - $1.start.y) }
            .prefix(max(3, pieces.count / 3))
        let angles = longest.map { atan2($0.end.y - $0.start.y, $0.end.x - $0.start.x) }.sorted()
        let angle = angles[angles.count / 2]
        func level(_ p: CGPoint) -> CGPoint {
            CGPoint(x: p.x * cos(angle) + p.y * sin(angle), y: p.y * cos(angle) - p.x * sin(angle))
        }

        struct Placed { var cell: ReceiptRow.Cell; var midY: Double }
        let placed = pieces.map { piece -> Placed in
            let start = level(piece.start), end = level(piece.end), foot = level(piece.foot)
            return Placed(
                cell: .init(text: piece.text, midX: (start.x + end.x) / 2, height: abs(foot.y - start.y)),
                midY: (start.y + end.y) / 2 + (foot.y - start.y) / 2
            )
        }.sorted { $0.midY < $1.midY }

        var lines: [[Placed]] = []
        for piece in placed {
            if let line = lines.last {
                let middle = line.map(\.midY).reduce(0, +) / Double(line.count)
                let height = min(piece.cell.height, line.map(\.cell.height).min() ?? piece.cell.height)
                if abs(piece.midY - middle) < height * 0.6 {
                    lines[lines.count - 1].append(piece)
                    continue
                }
            }
            lines.append([piece])
        }
        return lines.map { ReceiptRow(cells: $0.map(\.cell).sorted { $0.midX < $1.midX }) }
    }
}

// MARK: - On-device model

@Generable
nonisolated struct SortedReceipt {
    @Generable
    struct Work {
        @Guide(description: "Short plain name of the job, such as Oil & filter change")
        var name: String
        @Guide(description: "Amount charged for the whole job, parts and labor added together. 0 if free. Leave out if no amount is shown.")
        var price: Double?
    }

    @Guide(description: "Name of the repair shop or dealer")
    var shop: String?
    @Guide(description: "Jobs that were done on the car. Never tax, fees, shop supplies, discounts or payments.")
    var completed: [Work]
    @Guide(description: "Jobs the shop recommended, or the customer declined, that were not done")
    var recommended: [String]
}

nonisolated enum ReceiptModel {

    static func sort(_ rows: [ReceiptRow]) async throws -> SortedReceipt? {
        guard case .available = SystemLanguageModel.default.availability else { return nil }
        let session = LanguageModelSession(instructions: """
            You sort the text of a car repair receipt. Use only what is written on it. \
            List a job once, even when its parts and labor are on separate lines. \
            Keep the receipt's own wording for each job where it is clear.
            """)
        let text = String(rows.map(\.text).joined(separator: "\n").prefix(6000))
        return try await session.respond(
            to: "Receipt:\n\(text)", generating: SortedReceipt.self, options: GenerationOptions(samplingMode: .greedy)
        ).content
    }

    /// Uses the model's list of work only where the receipt backs it up.
    static func merge(_ sorted: SortedReceipt, into rules: ReceiptDetails, rows: [ReceiptRow]) -> ReceiptDetails {
        var details = rules
        let text = rows.map(\.text).joined(separator: "\n").lowercased()
        let words = Set(text.split { !$0.isLetter }.map(String.init))
        /// Most of the name's words are on the receipt.
        func isWritten(_ name: String) -> Bool {
            let parts = name.lowercased().split { !$0.isLetter }.map(String.init).filter { $0.count > 2 }
            return !parts.isEmpty && Double(parts.count { words.contains($0) }) >= Double(parts.count) * 0.5
        }

        if let shop = sorted.shop.map(ReceiptParser.tidied), text.contains(shop.lowercased()), rules.shop == nil { details.shop = shop }

        let amounts = rows.compactMap { ReceiptParser.price(in: $0.text) }
        var seen = Set<String>()
        var completed = sorted.completed.compactMap { work -> ReceiptDetails.Service? in
            let name = ReceiptParser.tidied(work.name)
            guard isWritten(name), seen.insert(name.lowercased()).inserted else { return nil }
            let line = rows.first { $0.text.localizedCaseInsensitiveContains(name) }?.text
            return .init(
                name: name,
                cost: work.price.flatMap { isSum($0, of: amounts) ? $0 : nil } ?? line.flatMap(ReceiptParser.price),
                passed: line.flatMap(ReceiptParser.inspectionResult)
            )
        }
        completed = ReceiptParser.mergingOil(completed)
        // The model tends to skip free inspections. Put back what it missed, unless that adds up to more
        // than was paid, which means it's already counted in one of the jobs.
        for service in rules.services where !completed.contains(where: { isSameJob($0.name, service.name) }) {
            let sum = completed.compactMap(\.cost).reduce(0, +) + (service.cost ?? 0)
            if service.cost == 0 || rules.total.map({ sum <= $0 + 0.01 }) == true { completed.append(service) }
        }
        let sum = completed.compactMap(\.cost).reduce(0, +)
        // More than was paid means something was counted twice.
        if !completed.isEmpty, rules.total.map({ sum <= $0 + 0.01 }) ?? true || rules.services.isEmpty {
            details.services = completed
        }
        let recommended = sorted.recommended.map(ReceiptParser.tidied).filter(isWritten)
        if ReceiptParser.matches(text, ReceiptParser.recommendedPattern), !recommended.isEmpty { details.recommended = recommended }

        // Work the shop only suggested must never be logged as done.
        let suggested = Set((details.recommended + rules.recommended).map { $0.lowercased() })
        details.services.removeAll { suggested.contains($0.name.lowercased()) }
        if details.services.count == 1, details.services[0].cost == nil { details.services[0].cost = details.total }
        return details
    }

    private static func isSameJob(_ a: String, _ b: String) -> Bool {
        func words(_ name: String) -> Set<String> {
            Set(name.lowercased().split { !$0.isLetter }.map(String.init).filter { $0.count > 2 && $0 != "service" && $0 != "replace" && $0 != "replacement" })
        }
        let a = words(a), b = words(b)
        return !a.isEmpty && !b.isEmpty && (a.isSubset(of: b) || b.isSubset(of: a))
    }

    /// True when `price` is on the receipt, or is two or three of its amounts added together.
    private static func isSum(_ price: Double, of amounts: [Double]) -> Bool {
        func same(_ a: Double) -> Bool { abs(a - price) < 0.005 }
        if price == 0 || amounts.contains(where: same) { return true }
        let amounts = Array(amounts.prefix(30))
        for i in amounts.indices {
            for j in amounts.indices.dropFirst(i + 1) {
                if same(amounts[i] + amounts[j]) { return true }
                for k in amounts.indices.dropFirst(j + 1) where same(amounts[i] + amounts[j] + amounts[k]) { return true }
            }
        }
        return false
    }
}
