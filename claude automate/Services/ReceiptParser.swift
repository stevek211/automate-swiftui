import Foundation

/// What a shop receipt says. Anything that couldn't be read is nil or empty, never a guess.
nonisolated struct ReceiptDetails: Equatable, Sendable {
    struct Service: Equatable, Sendable {
        var name: String
        /// nil when the receipt gives no price for it.
        var cost: Double?
        /// What the receipt says an inspection found; nil when it doesn't say.
        var passed: Bool?
    }

    var shop: String?
    var date: Date?
    var mileage: Int?
    var services: [Service] = []
    /// Work the shop suggested but didn't do.
    var recommended: [String] = []
    var total: Double?

    var isEmpty: Bool { services.isEmpty && mileage == nil && total == nil }
}

/// One line of the receipt, split where there are wide gaps, left to right.
nonisolated struct ReceiptRow: Sendable {
    struct Cell: Sendable {
        var text: String
        var midX: Double
        var height: Double
    }

    var cells: [Cell]
    var text: String { cells.map(\.text).joined(separator: "  ") }
}

/// Finds the details in a receipt's text with fixed rules.
nonisolated enum ReceiptParser {

    /// Text recognition sometimes answers with a Cyrillic or Greek letter that looks the same, and "De\u{0441} 27" isn't a date.
    static func latin(_ text: String) -> String {
        guard !text.allSatisfy(\.isASCII) else { return text }
        return String(text.map { lookalikes[$0] ?? $0 })
    }

    private static let lookalikes = Dictionary(uniqueKeysWithValues: zip(
        "\u{0430}\u{0435}\u{043E}\u{0440}\u{0441}\u{0443}\u{0445}\u{0456}\u{0458}\u{0455}\u{0410}\u{0412}\u{0415}\u{041A}\u{041C}\u{041D}\u{041E}\u{0420}\u{0421}\u{0422}\u{0425}\u{0406}\u{0408}\u{0405}"
            + "\u{0391}\u{0392}\u{0395}\u{0396}\u{0397}\u{0399}\u{039A}\u{039C}\u{039D}\u{039F}\u{03A1}\u{03A4}\u{03A5}\u{03A7}\u{03BF}",
        "aeopcyxijsABEKMHOPCTXIJS" + "ABEZHIKMNOPTYXo"
    ))

    static func parse(_ rows: [ReceiptRow], today: Date = .now) -> ReceiptDetails {
        var details = ReceiptDetails()
        details.shop = shop(in: rows)
        details.date = date(in: rows, today: today)
        details.mileage = mileage(in: rows)
        details.total = total(in: rows)
        (details.services, details.recommended) = work(in: rows)
        // With one service and no price beside it, the total is its price.
        if details.services.count == 1, details.services[0].cost == nil { details.services[0].cost = details.total }
        // Nothing was paid, so everything done was free.
        if details.total == 0 { for index in details.services.indices { details.services[index].cost = 0 } }
        return details
    }

    // MARK: - Shop

    private static func shop(in rows: [ReceiptRow]) -> String? {
        let top = rows.prefix(8).flatMap(\.cells).filter { cell in
            cell.text.filter(\.isLetter).count >= 3
                && !cell.text.contains(#/^\s*\d/#)
                && !matches(cell.text, #"\b(invoice|receipt|repair order|work order|estimate|date|time|phone|tel|fax|page|paid|customer|vehicle|bill to|sold to|thank|welcome|www|http|street|st|ave|blvd|road|rd|suite|vin|mileage|miles|odometer|license|cashier|order|report|inspection|requests)\b|@|\.com|, ?[A-Z]{2}\b"#)
        }
        // The name is the biggest text at the top; the first one wins a near tie.
        guard let tallest = top.map(\.height).max() else { return nil }
        guard let biggest = top.first(where: { $0.height >= tallest * 0.85 }) else { return nil }
        // A logo often holds only part of the name, with the whole name in smaller text nearby.
        let whole = top.first { $0.text.count > biggest.text.count && $0.text.localizedCaseInsensitiveContains(biggest.text) }
        let text = (whole ?? biggest).text
        let name = tidied(text)
        let isAllCapitals = !text.contains(where: \.isLowercase)
        return isAllCapitals ? name.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ") : name
    }

    // MARK: - Date

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    static func date(in rows: [ReceiptRow], today: Date) -> Date? {
        var scores: [Date: Int] = [:]
        for (index, row) in rows.enumerated() {
            guard let date = firstDate(in: row.text, today: today) else { continue }
            let context = (index > 0 ? rows[index - 1].text + " " : "") + row.text
            var score = 1
            if matches(context, #"\b(date|invoiced?|completed|closed|serviced?)\b"#) { score = 2 }
            if matches(row.text, #"\b(next|due|expir\w*|warranty|birth|dob|prod|last)\b"#) { score = 0 }
            guard score > 0 else { continue }
            // Invoices repeat the visit's date, so seeing it again counts for it.
            scores[date] = scores[date].map { max($0, score) + 1 } ?? score
        }
        // Dealers also print when the car was first sold, which is older than the visit.
        return scores.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key
    }

    static func firstDate(in text: String, today: Date) -> Date? { dates(in: text, today: today).first }

    /// Every date in the text, past or present.
    static func dates(in text: String, today: Date) -> [Date] {
        var found: [(Int, Int, Int)] = []
        for m in text.matches(of: #/\b(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})\b/#) {
            found.append((Int(m.1)!, Int(m.2)!, Int(m.3)!))
        }
        for m in text.matches(of: #/\b(\d{1,2})[-/.](\d{1,2})[-/.](\d{4}|\d{2})\b/#) {
            let a = Int(m.1)!, b = Int(m.2)!
            found.append(a > 12 ? (Int(m.3)!, b, a) : (Int(m.3)!, a, b))
        }
        let lower = text.lowercased()
        for m in lower.matches(of: #/\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?\s*(\d{1,2})(?:st|nd|rd|th)?[\s,.]+(\d{4})\b/#) {
            found.append((Int(m.3)!, months.firstIndex(of: String(m.1))! + 1, Int(m.2)!))
        }
        for m in lower.matches(of: #/\b(\d{1,2})[\s-]?(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*[\s,-]*(\d{4}|\d{2})\b/#) {
            found.append((Int(m.3)!, months.firstIndex(of: String(m.2))! + 1, Int(m.1)!))
        }
        let calendar = Calendar(identifier: .gregorian)
        return found.compactMap { year, month, day in
            let parts = DateComponents(year: year < 100 ? 2000 + year : year, month: month, day: day, hour: 12)
            guard parts.isValidDate(in: calendar), let date = calendar.date(from: parts),
                  parts.year! >= 1990, calendar.startOfDay(for: date) <= today else { return nil }
            return date
        }
    }

    // MARK: - Mileage

    /// Miles that aren't the car's odometer: the next visit, a warranty, an interval.
    private static let otherMiles = #"\b(next|due|every|warranty|interval|recommend\w*|return|until|within|whichever|months?|per)\b"#

    static func mileage(in rows: [ReceiptRow]) -> Int? {
        for (index, row) in rows.enumerated() where !matches(row.text, otherMiles) {
            guard matches(row.text, #"\b(mileage|odometer|odo|miles)\b"#) else { continue }
            if let m = row.text.firstMatch(of: #/(?i)\b(?:mileage|odometer|odo|miles)\b[^\d]{0,20}(\d{1,3}(?:[,. ]\d{3})+|\d{3,6})\b/#), let miles = miles(String(m.1)) {
                return miles
            }
            // A table: the number sits under its heading.
            if let heading = row.cells.first(where: { matches($0.text, #"\b(mileage|odometer|odo|miles)\b"#) }), index + 1 < rows.count {
                let below = rows[index + 1].cells.compactMap { cell -> (Double, Int)? in
                    guard let m = cell.text.firstMatch(of: #/^\s*(\d{1,3}(?:,\d{3})+|\d{3,6})(?:\s*(?:mi|miles)?\b|\s*\/)/#),
                          let value = miles(String(m.1)) else { return nil }
                    return (abs(cell.midX - heading.midX), value)
                }
                if let nearest = below.min(by: { $0.0 < $1.0 }) { return nearest.1 }
            }
        }
        // Dealers print it as in/out, such as 19300/19302, sometimes far from its heading.
        if rows.contains(where: { matches($0.text, #"\b(mileage|odometer)\b"#) }) {
            for row in rows {
                guard let m = row.text.firstMatch(of: #/\b(\d{3,6})\s*\/\s*(\d{3,6})\b/#),
                      let arrived = miles(String(m.1)), let left = miles(String(m.2)), (0...200).contains(left - arrived) else { continue }
                return arrived
            }
        }
        for row in rows where !matches(row.text, otherMiles) {
            if let m = row.text.firstMatch(of: #/(?i)\b(\d{1,3}(?:,\d{3})+|\d{4,6})\s*(?:mi|miles)\b/#) { return miles(String(m.1)) }
        }
        return nil
    }

    private static func miles(_ text: String) -> Int? {
        guard let value = Int(text.filter(\.isNumber)), (100...999_999).contains(value) else { return nil }
        return value
    }

    // MARK: - Money

    /// The last amount on a line, which is the line's total when it also lists quantity and unit price.
    static func price(in text: String) -> Double? {
        if matches(text, #"\b(no charge|n/c|complimentary|free)\b"#), text.firstMatch(of: moneyPattern) == nil { return 0 }
        return text.matches(of: moneyPattern).last.flatMap { Double($0.output.1.replacing(",", with: "")) }
    }

    private static var moneyPattern: Regex<(Substring, Substring)> { #/(?:^|[\s$])(\d{1,3}(?:,\d{3})+\.\d{2}|\d+\.\d{2})(?![\d%])/# }

    static func total(in rows: [ReceiptRow]) -> Double? {
        var best: (rank: Int, amount: Double)?
        var isFree = false
        for row in rows {
            let text = row.text
            guard let amount = price(in: text), !matches(text, #"sub ?-?total|\bestimate\b|\b(tax|parts|labou?r|savings?|discounts?|fees?|supplies|change|tendered)\b"#) else { continue }
            let rank: Int
            if matches(text, #"\b(grand total|total paid|amount paid|invoice total|total amount)\b"#) { rank = 3 }
            else if matches(text, #"\b(total due|amount due|balance due|total)\b"#) { rank = 2 }
            // On a dealer's form, "cash" can share a line with dates and order numbers, so that's no proof of a payment.
            else if matches(text, #"\b(paid|visa|mastercard|amex|debit|credit card|cash)\b"#), firstDate(in: text, today: .distantFuture) == nil { rank = 1 }
            else { continue }
            guard amount > 0 else { isFree = isFree || rank >= 2; continue }
            if rank >= (best?.rank ?? 0) { best = (rank, amount) }
        }
        // $0.00 counts only when no other total is shown: a paid bill also says "balance due $0.00".
        return best?.amount ?? (isFree ? 0 : nil)
    }

    // MARK: - Work

    static let recommendedPattern = #"\b(recommend\w*|not performed|not done|declined|deferred|suggested|future (service|work)|upcoming)\b"#
    private static let donePattern = #"\b(work (performed|completed|done)|services? (performed|completed|rendered)|completed work|labou?r|description)\b"#
    private static let endPattern = #"\b(sub ?-?total|total|tax|amount due|balance|payment|visa|mastercard|cash|warranty|thank you|signature)\b"#
    private static let notWork = #"\b(sub ?-?total|total|tax|fees?|supplies|disposal|hazardous|environmental|discount|coupon|savings?|deposit|payment|paid|visa|mastercard|amex|debit|credit|cash|change due|balance|tip|vin|phone|invoice|license|plate|mileage|odometer|technician|advisor|next service|due|qty|description|approval|auth\w*|amounts?|amounti|charges|estimate|adjustments?|gas, oil,? (and |& )?lube)\b"#
    private static let serviceWords = #"\b(oil|lof|lube|filters?|brakes?|rotors?|pads?|tires?|tyres?|wheels?|rotat\w*|balanc\w*|align\w*|battery|batteries|coolant|antifreeze|radiator|transmission|cvt|atf|differential|transfer case|spark ?plugs?|belts?|wipers?|blades?|a/?c|air conditioning|refrigerant|flush|fluids?|inspect\w*|diagnos\w*|check|tune ?-?up|alternator|starter|suspension|struts?|shocks?|steering|exhaust|muffler|catalytic|sensors?|bulbs?|headlights?|smog|emissions?|water pump|thermostat|hoses?|gaskets?|fuel|injectors?|bearings?|axles?|joints?|service|repair|replac\w*|install\w*)\b"#

    private static func work(in rows: [ReceiptRow]) -> ([ReceiptDetails.Service], [String]) {
        var known: [ReceiptDetails.Service] = []
        var other: [ReceiptDetails.Service] = []
        var recommended: [String] = []
        var inRecommended = false

        for row in rows {
            let text = row.text
            if matches(text, recommendedPattern) {
                // "Recommended: replace cabin air filter" is an item; "RECOMMENDED / NOT PERFORMED" is a heading.
                let rest = tidied(removing(recommendedPattern, from: withoutPrices(text)))
                if matches(rest, serviceWords), !matches(rest, #"^(services?|repairs?|work)$"#) {
                    recommended += rest.split(separator: ",").map { tidied(String($0)) }.filter { !$0.isEmpty }
                } else {
                    inRecommended = true
                }
                continue
            }
            if inRecommended {
                if matches(text, endPattern) || matches(text, donePattern) {
                    inRecommended = false
                } else {
                    let name = tidied(withoutPrices(text))
                    if matches(name, serviceWords) { recommended.append(name) }
                    continue
                }
            }
            guard !matches(text, notWork) else { continue }
            // A technician's note: "19300 COMPLETED MULTI POINT INSPECTION SERVICE."
            if matches(text, #"^[\d\s]*(performed|completed)\b"#), price(in: text) == nil {
                let note = removing(#"^[\d\s]*((performed|completed|and)\b\s*)+"#, from: text)
                let name = tidied(String(note.split(separator: ".").first ?? ""))
                if matches(name, serviceWords), !matches(name, #"^(services?|repairs?|work)$"#) { known.append(.init(name: name, cost: nil)) }
                continue
            }
            let name = tidied(withoutPrices(text))
            guard name.filter(\.isLetter).count >= 3, let cost = price(in: text) else { continue }
            let service = ReceiptDetails.Service(name: name, cost: cost, passed: inspectionResult(in: text))
            if matches(name, serviceWords) { known.append(service) } else if cost > 0 { other.append(service) }
        }
        return (mergingOil(known.isEmpty ? other : known), recommended)
    }

    /// An oil change is often billed as labor, oil and filter. It's one service.
    static func mergingOil(_ services: [ReceiptDetails.Service]) -> [ReceiptDetails.Service] {
        func isOil(_ name: String) -> Bool {
            matches(name, #"\b(engine|motor|synthetic|syn|conventional)\b.*\boil\b|\boil\b.*\b(change|filter|service)\b|\blof\b|\bfilter,? oil\b|\b[\dO]{1,2}w-?\d{2}\b"#)
        }
        let oil = services.filter { isOil($0.name) }
        guard oil.count > 1 else { return services }
        var merged = oil.first { matches($0.name, #"\b(change|service|lof)\b"#) } ?? oil[0]
        if !matches(merged.name, #"\b(change|service|lof)\b"#) { merged.name = "Oil change" }
        merged.cost = oil.compactMap(\.cost).reduce(0, +)
        var result = services.filter { !isOil($0.name) }
        result.insert(merged, at: min(services.firstIndex { isOil($0.name) } ?? 0, result.count))
        return result
    }

    /// Only what the receipt itself says about an inspection.
    static func inspectionResult(in text: String) -> Bool? {
        guard matches(text, #"\b(inspect\w*|check\w*)\b"#) else { return nil }
        if matches(text, #"\b(failed|worn|needs?|attention|bad|poor|leak\w*|replace soon)\b"#) { return false }
        if matches(text, #"\b(good|ok|okay|pass(ed)?)\b"#) { return true }
        return nil
    }

    // MARK: - Text

    static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func removing(_ pattern: String, from text: String) -> String {
        text.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
    }

    private static func withoutPrices(_ text: String) -> String {
        removing(#"-?\$ ?[\d,]+(\.\d{2})?|(?<![\w.])[\d,]+\.\d{2}(?![\d%])|\b(no charge|n/c)\b"#, from: text)
    }

    /// Drops item numbers, quantities and stray punctuation, and calms text that's all capitals.
    static func tidied(_ text: String) -> String {
        var name = removing(#"^\s*(\d+[.)]?\s+|#\d+\s*|qty:?\s*\d+\s*)+|\s{2,}\d+(\.\d+)?\s*(ea|qty|hrs?)?\s*$"#, from: text)
        name = removing(#"\s+-+\s*(good|ok|okay|pass|passed)\s*$|(?<=inspection)\s+(passed|ok|good)\s*$|^\s*labou?r\b[\s:-]*(?=\w)"#, from: name)
        // "Oil" is easily read as "0il".
        name = name.replacingOccurrences(of: #"\b0(?=[A-Za-z]{2})"#, with: "O", options: .regularExpression)
        name = removing(#"\s+"#, from: name).trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "-–—:;/.,*•|")))
        let letters = name.filter(\.isLetter)
        guard !letters.isEmpty, letters.allSatisfy(\.isUppercase), letters.count > 3 else {
            return name.prefix(1).uppercased() + name.dropFirst()
        }
        let keep: Set<String> = ["AC", "A/C", "CVT", "ATF", "LOF", "ABS", "EGR", "PCV", "LLC", "LF", "RF", "LR", "RR"]
        return name.split(separator: " ").enumerated().map { index, word in
            if keep.contains(String(word)) || word.contains(where: \.isNumber) { return String(word) }
            return index == 0 ? word.prefix(1) + word.dropFirst().lowercased() : word.lowercased()
        }.joined(separator: " ")
    }
}
