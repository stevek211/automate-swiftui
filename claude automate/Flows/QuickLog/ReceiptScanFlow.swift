import PDFKit
import SwiftUI

/// Reads a photo or PDF of a receipt, lets the user check it, saves it and shows the saved receipt
/// (Figma: 03 Photo · Scan, check mileage and confirm; 04 PDF · Scan and review).
struct ReceiptScanFlow: View {
    let document: PendingDocument
    let vehicle: Vehicle
    /// Back to choosing how to log the service.
    let onCancel: () -> Void
    let onManual: () -> Void
    /// Leaves logging altogether.
    let onClose: () -> Void

    private enum Phase {
        case reading, failed
        case review(ReceiptReader.Result)
        case saved(ServiceReceipt)
    }

    @Environment(AppState.self) private var appState
    @State private var phase: Phase = .reading

    /// Nothing is sent, or read, until they've chosen.
    private var mustAsk: Bool { appState.canSendReceiptsToOpenAI && appState.sendsReceiptsToOpenAI == nil }

    var body: some View {
        ZStack {
            if case .saved(let receipt) = phase {
                SavedReceiptView(receipt: receipt, vehicle: vehicle, onDone: onClose)
            } else {
                // Opened from a short sheet, a plain view is laid out under the status bar.
                // A navigation stack gets the right safe area.
                NavigationStack {
                    steps
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(ScanStyle.background.ignoresSafeArea())
                        .toolbar(.hidden, for: .navigationBar)
                }
            }
        }
        .task(id: mustAsk) { if !mustAsk { await read() } }
    }

    @ViewBuilder
    private var steps: some View {
        switch phase {
        case .reading where mustAsk:
            ReceiptPermissionView(onChoice: {
                appState.sendsReceiptsToOpenAI = $0
                AnalyticsService.shared.track(.receiptPermissionChosen(allowed: $0))
            }, onClose: onClose)
        case .reading:
            ReceiptReadingView(document: document, hasFailed: false, onCancel: onCancel, onManual: onManual, onClose: onClose)
        case .failed:
            ReceiptReadingView(document: document, hasFailed: true, onCancel: onCancel, onManual: onManual, onClose: onClose)
        case .review(let result):
            ReceiptReviewView(document: document, vehicle: vehicle, result: result, onClose: onClose) { receipt in
                withAnimation(.easeInOut(duration: 0.25)) { phase = .saved(receipt) }
            }
        case .saved:
            EmptyView()
        }
    }

    private var car: ReceiptCar {
        ReceiptCar(
            year: vehicle.year, make: vehicle.make, model: vehicle.model, mileage: vehicle.mileage,
            visits: appState.serviceLogs.filter { $0.vehicleId == vehicle.id }.map { ($0.date, $0.mileage) }
        )
    }

    private func read() async {
        guard case .reading = phase else { return }
        // Long enough to see what's happening when a receipt reads almost at once.
        async let pause: Void? = try? Task.sleep(for: .seconds(1.2))
        let kind = document.kind == .pdf ? "PDF" : "photo"
        AnalyticsService.shared.track(.receiptScanStarted(kind: kind))
        let source = document.source, usesOpenAI = appState.canSendReceiptsToOpenAI && appState.sendsReceiptsToOpenAI == true
        let openAI: ReceiptService.OpenAI? = usesOpenAI ? { @Sendable pages in try await EdgeFunctions.readReceipt(pages: pages) } : nil
        EdgeFunctions.forgetReceiptProblem()
        let result = await ReceiptService.read(source, car: car, openAI: openAI)
        let serverProblem = EdgeFunctions.receiptProblem
        _ = await pause
        guard !Task.isCancelled else { return }
        if let result, !result.details.isEmpty { appState.countReceiptScan() }
        if let serverProblem {
            ErrorReporter.problem("The server couldn't read a receipt, so the phone had to", feature: .receipts, details: ["why": serverProblem, "kind": kind])
        }
        if let details = result?.details, !details.isEmpty {
            AnalyticsService.shared.track(.receiptRead(
                kind: kind, readBy: usesOpenAI && serverProblem == nil ? "server" : "phone", services: details.services.count,
                missing: [("shop", details.shop == nil), ("date", details.date == nil), ("mileage", details.mileage == nil),
                          ("services", details.services.isEmpty), ("total", details.total == nil)].filter(\.1).map(\.0)
            ))
        } else {
            AnalyticsService.shared.track(.receiptReadFailed(kind: kind, triedServer: usesOpenAI))
            ErrorReporter.problem("A receipt couldn't be read at all", feature: .receipts, details: [
                "kind": kind, "tried the server": usesOpenAI ? "yes" : "no"
            ])
        }
        withAnimation(.easeInOut(duration: 0.25)) {
            if let result, !result.details.isEmpty { phase = .review(result) } else { phase = .failed }
        }
    }
}

/// The saved receipt as the end of logging a service, with the service plan one step away.
struct SavedReceiptView: View {
    let receipt: ServiceReceipt
    let vehicle: Vehicle
    let onDone: () -> Void

    @Environment(AppState.self) private var appState
    @State private var showPlan = false

    var body: some View {
        NavigationStack {
            ServiceReceiptView(receipt: receipt, vehicle: vehicle, onBack: onDone, onViewPlan: { showPlan = true })
                .navigationDestination(isPresented: $showPlan) {
                    // Looked up again, since saving can raise the car's mileage.
                    ServicePlanScreen(vehicle: appState.vehicles.first { $0.id == vehicle.id } ?? vehicle)
                }
        }
    }
}

/// Colors from the scanning design that no app color matches.
enum ScanStyle {
    static let background = Color(hex: "F8F7F4")
    static let ink = Color(hex: "1F2430")
    static let muted = Color(hex: "586278")
    static let green = Color(hex: "216D63")
    static let border = Color(hex: "E3E0DA")
    static let track = Color(hex: "DADFD9")
    static let photoTable = Color(hex: "D6D5CF")
    static let pdfTable = Color(hex: "EAE8E3")
    static let amber = Color(hex: "915511")
    static let amberFill = Color(hex: "FFF1D7")
}

extension PendingDocument {
    var displayName: String { fileName ?? (kind == .pdf ? "Receipt.pdf" : "Receipt photo") }

    var table: Color { kind == .pdf ? ScanStyle.pdfTable : ScanStyle.photoTable }

    /// "Photo · JPG" or "PDF · 2 pages".
    var typeLabel: String {
        guard kind == .pdf else {
            let type = fileName.map { ($0 as NSString).pathExtension.uppercased() } ?? ""
            return type.isEmpty ? "Photo" : "Photo · \(type == "JPEG" ? "JPG" : type)"
        }
        let pages = PDFDocument(data: data)?.pageCount ?? 1
        return "PDF · \(pages) page\(pages == 1 ? "" : "s")"
    }

    /// The photo, or a PDF's first page.
    func firstPage() -> UIImage? {
        if kind != .pdf { return preview ?? UIImage(data: data) }
        guard let page = PDFDocument(data: data)?.page(at: 0) else { return nil }
        let size = page.bounds(for: .cropBox).size
        let scale = 1400 / max(size.width, size.height, 1)
        return page.thumbnail(of: CGSize(width: size.width * scale, height: size.height * scale), for: .cropBox)
    }

    var source: ReceiptReader.Source {
        if kind == .pdf { return .pdf(data) }
        guard let image = preview ?? UIImage(data: data), let picture = image.cgImage else { return .photos([]) }
        return .photos([picture], .init(image.imageOrientation))
    }
}

private extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        self = switch orientation {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .upMirrored: .upMirrored
        case .downMirrored: .downMirrored
        case .leftMirrored: .leftMirrored
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }
}
