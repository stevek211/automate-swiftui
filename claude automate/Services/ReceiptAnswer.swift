import Foundation

/// What OpenAI read from a visit's paperwork. The shape is set in supabase/functions/receipt-read/prompt.json.
nonisolated struct ReceiptAnswer: Codable, Sendable {
    struct Service: Codable, Sendable {
        var name: String
        var cost: Double?
        var passed: Bool?
    }

    struct Car: Codable, Sendable {
        var year: Int?
        var make: String?
        var model: String?
    }

    var shop: String?
    var date: String?
    var mileage: Int?
    /// The words printed beside the number, such as "Mileage in".
    var mileageLabel: String?
    var vehicle: Car
    var services: [Service]
    var recommended: [String]
    var tax: Double?
    var fees: Double?
    var discount: Double?
    var total: Double?
    var totalLabel: String?

    enum CodingKeys: String, CodingKey {
        case shop, date, mileage, vehicle, services, recommended, tax, fees, discount, total
        case mileageLabel = "mileage_label", totalLabel = "total_label"
    }
}

/// What looks wrong, in words for the person checking. nil when nothing does.
nonisolated struct ReceiptDoubts: Equatable, Sendable {
    var total: String?
    var mileage: String?
    var date: String?
    var car: String?
    /// The phone had to read it, though OpenAI was meant to.
    var reader: String?
}

/// The car the receipt is being saved to, and what's already known about its mileage.
nonisolated struct ReceiptCar: Sendable {
    var year: Int
    var make: String
    var model: String
    var mileage: Int
    /// Services already saved for it.
    var visits: [(date: Date, mileage: Int)] = []
}

nonisolated extension ReceiptAnswer {

    /// Puts OpenAI's answer together with the phone's own reading, which fills in what OpenAI missed
    /// and shows up numbers that the two don't agree on.
    func result(checkedAgainst phone: ReceiptReader.Result?, today: Date = .now) -> ReceiptReader.Result {
        var details = ReceiptDetails()
        details.shop = shop.map { $0.trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty ? nil : $0 }
        details.date = date.flatMap(Self.day)
        details.mileage = mileage.flatMap { (1...999_999).contains($0) ? $0 : nil }
        details.total = total.flatMap { $0 >= 0 ? $0 : nil }
        details.recommended = recommended
        let suggested = Set(recommended.map { $0.lowercased() })
        details.services = services.compactMap { service in
            let name = service.name.trimmingCharacters(in: .whitespaces)
            // Work the shop only suggested must never be logged as done.
            guard !name.isEmpty, !suggested.contains(name.lowercased()) else { return nil }
            return .init(name: name, cost: service.cost.map { max(0, $0) }, passed: service.passed)
        }
        if details.services.count == 1, details.services[0].cost == nil, (tax ?? 0) + (fees ?? 0) + (discount ?? 0) == 0 {
            details.services[0].cost = details.total
        }

        var result = ReceiptReader.Result(details: details, text: phone?.text ?? "")
        result.doubts.total = totalDoubt(details, text: result.text)
        if let found = phone?.details {
            // The phone's shop isn't used: it misreads logos, and a blank is easier to notice than a wrong name.

            // Dealers print the day the car was sold too. If the phone saw this date anywhere, the two agree.
            if let date = details.date, let other = found.date, date != other, !ReceiptParser.dates(in: result.text, today: today).contains(date) {
                result.otherDate = other
            }
            details.date = details.date ?? found.date
            if let mileage = details.mileage {
                if let other = found.mileage, other != mileage, !result.text.isEmpty {
                    result.doubts.mileage = "This could also be \(other.formatted()) mi. Compare it with the receipt."
                }
                result.isMileageExact = phone?.isMileageExact == true && found.mileage == mileage
            } else if let mileage = found.mileage {
                details.mileage = mileage
                result.doubts.mileage = "This number was hard to read. Compare it with the receipt."
            }
            result.details = details
        }
        return result
    }

    /// Number labels that aren't money paid: "PO NO.", "Invoice #", "Authorized amount", "Estimate".
    private static let notTotal = #"\bp\.? ?o\.?\b|purchase order|\b(no|num|number|nbr)\b\.?|#|estimat|authori[sz]|sub ?-?total|stock|tag\b"#

    private func totalDoubt(_ details: ReceiptDetails, text: String) -> String? {
        guard let total = details.total else { return nil }
        if let label = totalLabel, ReceiptParser.matches(label, Self.notTotal) { return "This may not be the total. Compare it with the receipt." }
        let costs = services.compactMap(\.cost)
        let extras = (tax ?? 0) + (fees ?? 0) - abs(discount ?? 0)
        let sum = costs.reduce(0, +) + extras
        let isComplete = costs.count == services.count
        // With a price missing, the services can add up to less than the total but never to more.
        if !costs.isEmpty, isComplete ? abs(sum - total) > 0.02 : sum - total > 0.02 {
            return "The services and fees add up to \(Self.money(sum)). Compare it with the receipt."
        }
        // With no prices to add up, the phone has to have seen the number too.
        if costs.isEmpty, total > 0, !text.isEmpty, !Self.isWritten(total, in: text) { return "This number was hard to read. Compare it with the receipt." }
        return nil
    }

    private static func isWritten(_ amount: Double, in text: String) -> Bool {
        text.replacing(",", with: "").contains(String(format: "%.2f", amount))
    }

    fileprivate static func money(_ amount: Double) -> String {
        "$" + amount.formatted(.number.precision(.fractionLength(2)))
    }

    /// "2026-07-31", at noon so no time zone moves it to another day.
    static func day(_ text: String) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let day = DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)
        let calendar = Calendar(identifier: .gregorian)
        return day.isValidDate(in: calendar) ? calendar.date(from: day) : nil
    }
}

/// Checks a reading against the car it's being saved to. Used for both readers.
nonisolated enum ReceiptCheck {

    static func doubts(in result: ReceiptReader.Result, answer: ReceiptAnswer?, car: ReceiptCar, today: Date = .now) -> ReceiptDoubts {
        var doubts = result.doubts
        if let date = result.details.date {
            doubts.date = dateDoubt(date, car: car, today: today)
            if doubts.date == nil, let other = result.otherDate {
                doubts.date = dateDoubt(other, car: car, today: today) == nil
                    ? "This could also be \(other.formatted(date: .abbreviated, time: .omitted)). Compare it with the receipt."
                    : "This date was hard to read. Compare it with the receipt."
            }
        }
        if let mileage = result.details.mileage {
            // A wrong date would make a wrong mileage look right, so it isn't relied on here.
            doubts.mileage = isKilometers(mileage, label: answer?.mileageLabel, text: result.text)
                ? "This looks like kilometers. Enter it in miles."
                : mileageDoubt(mileage, on: doubts.date == nil ? result.details.date : nil, car: car, today: today) ?? doubts.mileage
        }
        // Without a total the review screen adds up the services, which leaves out tax and anything on a missing page.
        if result.details.total == nil, result.details.services.contains(where: { ($0.cost ?? 0) > 0 }) {
            doubts.total = "We couldn’t find the total, so this is the services added up. Compare it with the receipt."
        }
        // The phone doesn't say what the discount was, so only a gap too big to be one is pointed out.
        if answer == nil, let total = result.details.total {
            let sum = result.details.services.compactMap(\.cost).reduce(0, +)
            if sum > total * 1.5 + 1 { doubts.total = "The services add up to \(ReceiptAnswer.money(sum)). Compare it with the receipt." }
        }
        if let found = answer?.vehicle { doubts.car = carDoubt(found, car: car) }
        return doubts
    }

    private static func isKilometers(_ mileage: Int, label: String?, text: String) -> Bool {
        if let label, ReceiptParser.matches(label, #"\bkms?\b|kilom"#) { return true }
        return ReceiptParser.matches(text.replacing(",", with: ""), #"\b\#(mileage) ?km\b"#)
    }

    private static func dateDoubt(_ date: Date, car: ReceiptCar, today: Date) -> String? {
        let calendar = Calendar(identifier: .gregorian)
        if calendar.startOfDay(for: date) > today { return "This date hasn’t happened yet. Compare it with the receipt." }
        // Next year's cars are sold this year.
        if car.year > 0, calendar.component(.year, from: date) < car.year - 1 { return "This is before your car was made. Compare it with the receipt." }
        return nil
    }

    /// More than people drive in a year, so a lower number than this allows is a misread one.
    private static let mostPerYear = 40_000.0

    private static func mileageDoubt(_ mileage: Int, on date: Date?, car: ReceiptCar, today: Date) -> String? {
        let day = date ?? today
        let calendar = Calendar.current, start = calendar.startOfDay(for: day)
        let visits = car.visits.filter { $0.mileage > 0 }.map { (day: calendar.startOfDay(for: $0.date), mileage: $0.mileage) }
        if let before = visits.filter({ $0.day < start && $0.mileage > mileage + 100 }).map(\.mileage).max() {
            return "An earlier visit was at \(before.formatted()) mi. Compare it with the receipt."
        }
        if let after = visits.filter({ $0.day > start && $0.mileage < mileage - 100 }).map(\.mileage).min() {
            return "A later visit was at \(after.formatted()) mi. Compare it with the receipt."
        }
        let years = max(0, today.timeIntervalSince(day) / (365.25 * 86_400))
        if car.mileage > 0, Double(mileage) < Double(car.mileage) - 5_000 - years * mostPerYear {
            return "That’s far less than the \(car.mileage.formatted()) mi saved for this car. Check for a missing digit."
        }
        return nil
    }

    private static func carDoubt(_ found: ReceiptAnswer.Car, car: ReceiptCar) -> String? {
        func words(_ text: String) -> [String] { text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        func differ(_ a: String, _ b: String) -> Bool {
            // Receipts shorten and reorder names: "Chevy", "F150 SUPERCREW", "Supra 22".
            if words(a).contains(where: { $0.count > 2 && words(b).contains($0) }) { return false }
            let a = words(a).joined(), b = words(b).joined()
            return !a.isEmpty && !b.isEmpty && !a.contains(b) && !b.contains(a) && a.prefix(3) != b.prefix(3)
        }
        let short = ["vw": "volkswagen", "mb": "mercedes-benz", "benz": "mercedes-benz"]
        let make = found.make.map { short[$0.lowercased()] ?? $0 }
        let isOther = make.map { differ($0, car.make) } == true
            || found.model.map { differ($0, car.model) } == true
            || found.year.map { car.year > 0 && $0 > 1950 && abs($0 - car.year) > 1 } == true
        guard isOther else { return nil }
        let name = [found.year.map(String.init), found.make, found.model].compactMap { $0 }.joined(separator: " ")
        return "This receipt looks like it’s for a \(name)."
    }
}
