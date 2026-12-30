import CoreGraphics
import Foundation

/// Which reader's answer is used, and how long it takes to give up on OpenAI. The stand-ins never touch the network.
func runServiceChecks(receipt: CGImage, blank: CGImage) async -> Int {
    var failed = 0
    func expect(_ ok: Bool, _ name: String) {
        if !ok { failed += 1 }
        print("\(ok ? "ok   " : "FAIL ") service: \(name)")
    }
    struct Down: Error {}
    // Not what's on the page, so it's clear whose answer came back.
    let answer = ReceiptAnswer(shop: "Read by OpenAI", date: "2026-12-27", mileage: 47_230, mileageLabel: "Miles", vehicle: .init(year: 2022, make: "Honda", model: "CR-V"),
                               services: [.init(name: "Oil & filter change", cost: 89)], recommended: [], tax: nil, fees: nil, discount: nil, total: 89, totalLabel: "Total paid")
    let car = ReceiptCar(year: 2022, make: "Honda", model: "CR-V", mileage: 47_000)
    func read(_ page: CGImage, patience: Duration = .seconds(20), _ openAI: ReceiptService.OpenAI?) async -> (ReceiptReader.Result?, Double) {
        let start = Date.now
        let result = await ReceiptService.read(.photos([page, page]), car: car, openAI: openAI, patience: patience)
        return (result, Date.now.timeIntervalSince(start))
    }

    final class Sent: @unchecked Sendable { var pages: [Data] = [] }
    let sent = Sent()
    let (good, _) = await read(receipt) { sent.pages = $0; return answer }
    expect(good?.details.shop == "Read by OpenAI" && good?.doubts == ReceiptDoubts(), "OpenAI's answer is used, with no warnings")
    expect(good?.text.contains("47,230") == true, "and was checked against what the phone saw")
    expect(sent.pages.count == 2 && sent.pages.allSatisfy { $0.starts(with: [0xFF, 0xD8]) && $0.count < 4_000_000 }, "every page is sent, as a JPEG the server takes")

    let (declined, _) = await read(receipt, nil)
    expect(declined?.details.shop == "Mission Auto" && declined?.doubts.reader == nil, "the phone reads it when OpenAI isn't allowed, without remark")
    for (name, openAI) in [("fails", { _ in throw Down() }), ("is over its limit or off", { _ in nil })] as [(String, ReceiptService.OpenAI)] {
        let (result, _) = await read(receipt, openAI)
        expect(result?.details.shop == "Mission Auto" && result?.doubts.reader != nil, "the phone reads it when OpenAI \(name), and says so")
    }
    let (_, usual) = await read(receipt, nil)
    let (slow, seconds) = await read(receipt, patience: .seconds(1)) { _ in try await Task.sleep(for: .seconds(60)); return answer }
    expect(slow?.details.shop == "Mission Auto" && seconds < usual + 5, "a slow OpenAI is given up on, and the phone's answer is ready by then")

    let (nothing, _) = await read(blank) { _ in throw Down() }
    expect(nothing == nil, "a page with no text gives nothing")

    let reading = Task { await read(receipt) { _ in try await Task.sleep(for: .seconds(60)); return answer }.1 }
    try? await Task.sleep(for: .seconds(0.3))
    reading.cancel()
    let stopped = await reading.value
    expect(stopped < 10, "cancelling stops both readers (\(String(format: "%.1f", stopped)) s)")
    return failed
}
