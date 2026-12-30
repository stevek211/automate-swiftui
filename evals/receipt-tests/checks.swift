import Foundation

/// The app's checks on what was read: each mistake must be pointed out, and a correct receipt left alone.
func runChecks() -> Int {
    func answer(shop: String? = "Main Street Auto", date: String? = "2026-07-31", mileage: Int? = 19_300, mileageLabel: String? = "Mileage in",
                car: ReceiptAnswer.Car = .init(year: 2025, make: "Toyota", model: "Camry"),
                services: [ReceiptAnswer.Service] = [.init(name: "Oil & filter change", cost: 60), .init(name: "Tire rotation", cost: 25)],
                recommended: [String] = [], tax: Double? = 5, fees: Double? = 3, discount: Double? = 10, total: Double? = 83, totalLabel: String? = "Total") -> ReceiptAnswer {
        .init(shop: shop, date: date, mileage: mileage, mileageLabel: mileageLabel, vehicle: car, services: services, recommended: recommended,
              tax: tax, fees: fees, discount: discount, total: total, totalLabel: totalLabel)
    }
    let today = ReceiptAnswer.day("2026-12-29")!
    let camry = ReceiptCar(year: 2025, make: "Toyota", model: "Camry", mileage: 24_000)
    let accord = ReceiptCar(year: 2012, make: "Honda", model: "Accord", mileage: 141_891)
    func phone(_ text: String = "", mileage: Int? = nil, date: String? = nil) -> ReceiptReader.Result {
        .init(details: ReceiptDetails(date: date.flatMap(ReceiptAnswer.day), mileage: mileage), text: text)
    }
    func doubts(_ answer: ReceiptAnswer, car: ReceiptCar, phone: ReceiptReader.Result? = nil) -> ReceiptDoubts {
        ReceiptCheck.doubts(in: answer.result(checkedAgainst: phone, today: today), answer: answer, car: car, today: today)
    }
    var failed = 0
    func expect(_ ok: Bool, _ name: String) {
        if !ok { failed += 1 }
        print("\(ok ? "ok   " : "FAIL ") check: \(name)")
    }

    let none = ReceiptDoubts()
    expect(doubts(answer(), car: camry) == none, "a correct receipt has no warnings")
    expect(doubts(answer(), car: camry, phone: phone("Total 83.00", mileage: 19_300, date: "2026-07-31")) == none, "nor when the phone agrees")

    let free = [ReceiptAnswer.Service(name: "Oil & filter change", cost: 0)]
    expect(doubts(answer(services: free, tax: nil, fees: nil, discount: nil, total: 274, totalLabel: "PO NO."), car: camry).total != nil, "a PO number as the total")
    expect(doubts(answer(services: free, tax: nil, fees: nil, discount: nil, total: 274, totalLabel: "Total"), car: camry).total != nil, "a total that the prices don't add up to")
    expect(doubts(answer(services: free, tax: nil, fees: nil, discount: nil, total: 0), car: camry) == none, "a free visit has no warnings")
    expect(doubts(answer(totalLabel: "Total estimate"), car: camry).total != nil, "an estimate as the total")
    expect(doubts(answer(totalLabel: "Total due"), car: camry).total == nil, "\"Total due\" is a total")
    let unpriced = [ReceiptAnswer.Service(name: "Spark plugs", cost: 129.96), .init(name: "Coolant flush", cost: nil)]
    expect(doubts(answer(services: unpriced, tax: 21, fees: nil, discount: 20, total: 555.92), car: camry).total == nil, "a job without a price isn't a mistake")
    expect(doubts(answer(services: unpriced, tax: 21, fees: nil, discount: 20, total: 55.92), car: camry).total != nil, "but prices above the total are")
    let blank = [ReceiptAnswer.Service(name: "Smog test", cost: nil), .init(name: "Oil change", cost: nil)]
    expect(doubts(answer(services: blank, tax: nil, fees: nil, discount: nil, total: 49.75), car: camry, phone: phone("TOTAL 49.75")).total == nil, "a total the phone saw too")
    expect(doubts(answer(services: blank, tax: nil, fees: nil, discount: nil, total: 49.75), car: camry, phone: phone("TOTAL 19.75")).total != nil, "a total the phone didn't see")

    expect(doubts(answer(date: "2026-01-27", mileage: 111, car: .init(year: 2012, make: "Honda", model: "Accord")), car: accord).mileage != nil, "111 miles on a car with 141,891")
    expect(doubts(answer(date: "2000-01-27", mileage: 111, car: .init(year: 2012, make: "Honda", model: "Accord")), car: accord).mileage != nil, "a wrong date doesn't hide a wrong mileage")
    expect(doubts(answer(date: "2016-01-27", mileage: 41_891, car: .init(year: 2012, make: "Honda", model: "Accord")), car: accord).mileage == nil, "an old receipt with fewer miles is fine")
    expect(doubts(answer(), car: camry, phone: phone("x", mileage: 19_800)).mileage != nil, "the two readers disagree on the mileage")
    var logged = camry
    logged.visits = [(ReceiptAnswer.day("2026-03-01")!, 21_500)]
    expect(doubts(answer(), car: logged).mileage?.contains("21,500") == true, "fewer miles than an earlier visit")
    logged.visits = [(ReceiptAnswer.day("2026-09-01")!, 18_000)]
    expect(doubts(answer(), car: logged).mileage?.contains("18,000") == true, "more miles than a later visit")
    logged.visits = [(ReceiptAnswer.day("2026-03-01")!, 12_000), (ReceiptAnswer.day("2026-07-31")!, 19_300), (ReceiptAnswer.day("2026-10-01")!, 22_000)]
    expect(doubts(answer(), car: logged) == none, "mileage that fits between other visits")
    let filled = answer(mileage: nil).result(checkedAgainst: phone("x", mileage: 19_300), today: today)
    expect(filled.details.mileage == 19_300 && filled.doubts.mileage != nil, "a mileage only the phone found is used, with a warning")

    expect(doubts(answer(mileageLabel: "km-Stand"), car: camry).mileage?.contains("kilometers") == true, "an odometer in kilometers")
    expect(doubts(answer(), car: camry, phone: phone("Odometer 19,300 Km")).mileage?.contains("kilometers") == true, "kilometers only the phone noticed")
    expect(doubts(answer(total: nil), car: camry).total?.contains("added up") == true, "no total, so the services are added up")
    expect(doubts(answer(services: free, tax: nil, fees: nil, discount: nil, total: nil), car: camry) == none, "no total on a free visit is fine")
    expect(doubts(answer(date: "2026-07-31"), car: camry, phone: phone("04JUN25 DD  13:22 31JUL26", date: "2025-06-04")).date == nil, "the phone picked the day it was sold, but saw this date too")

    expect(doubts(answer(date: "2000-01-27"), car: accord).date != nil, "a date before the car was made")
    expect(doubts(answer(date: "2027-07-31"), car: camry).date != nil, "a date in the future")
    expect(doubts(answer(date: "2025-06-04"), car: camry, phone: phone("x", date: "2026-07-31")).date != nil, "the two readers disagree on the date")
    expect(doubts(answer(date: "2026-01-27"), car: accord, phone: phone("x", date: "2000-01-27")).date?.contains("hard to read") == true, "the phone read an impossible date, so this one was hard to read")

    expect(doubts(answer(car: .init(year: 2012, make: "Honda", model: "Accord")), car: camry).car?.contains("2012 Honda Accord") == true, "a receipt for another car")
    expect(doubts(answer(car: .init(year: 2015, make: "Toyota", model: "Camry")), car: camry).car != nil, "the same model from another year")
    for car in [ReceiptAnswer.Car(year: 25, make: "TOYOTA", model: "CAMRY LE"), .init(year: nil, make: "Toyota/Scion", model: nil), .init(year: 2024, make: "TOYT", model: "Camry"), .init()] {
        expect(doubts(answer(car: car), car: camry).car == nil, "the same car, written \(car.year.map(String.init) ?? "-") \(car.make ?? "-") \(car.model ?? "-")")
    }
    expect(doubts(answer(car: .init(year: nil, make: "Toyota", model: "Supra 22")), car: .init(year: 2022, make: "Toyota", model: "GR Supra", mileage: 0)).car == nil, "\"Supra 22\" is a GR Supra")
    let chevy = ReceiptCar(year: 2020, make: "Chevrolet", model: "Silverado 1500", mileage: 24_000)
    expect(doubts(answer(car: .init(year: 2020, make: "Chevy", model: "SILVERADO 15")), car: chevy).car == nil, "\"Chevy\" is a Chevrolet")
    expect(doubts(answer(car: .init(year: 2020, make: "VW", model: "Golf")), car: .init(year: 2020, make: "Volkswagen", model: "Golf GTI", mileage: 0)).car == nil, "\"VW\" is a Volkswagen")

    func onPhone(_ costs: [Double?], total: Double) -> String? {
        let read = ReceiptReader.Result(details: ReceiptDetails(services: costs.map { .init(name: "Job", cost: $0) }, total: total))
        return ReceiptCheck.doubts(in: read, answer: nil, car: camry, today: today).total
    }
    expect(onPhone([217, 25, 120], total: 89)?.contains("$362.00") == true, "the phone's prices are far above the total")
    expect(onPhone([120, 164], total: 264) == nil && onPhone([0, nil], total: 0) == nil && onPhone([50], total: 120) == nil, "but a discount, a free visit or a missing price is fine")

    expect(ReceiptParser.latin("De\u{0441} 27, 2026") == "Dec 27, 2026" && ReceiptParser.latin("\u{041C}\u{0410}\u{0420}") == "MAP" && ReceiptParser.latin("Ñandú 5 × 3") == "Ñandú 5 × 3", "letters that only look Latin are put right")

    let suggested = answer(services: [.init(name: "Air filter", cost: nil), .init(name: "Oil change", cost: 83)], recommended: ["Air Filter"], tax: nil, fees: nil, discount: nil)
    expect(suggested.result(checkedAgainst: nil, today: today).details.services.map(\.name) == ["Oil change"], "suggested work is never listed as done")
    return failed
}
