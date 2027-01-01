import SwiftUI
import QuickLook

/// One logged visit, as shown on its receipt.
struct ServiceReceipt: Identifiable, Hashable {
    /// The scheduled visit this was for (20,000), however early or late it was done.
    /// nil when it wasn't logged from one.
    let scheduledMileage: Int?
    let date: Date
    let mileage: Int
    /// nil when the owner left the shop blank.
    let shop: String?
    /// In the order they're listed.
    let services: [ServiceLog]

    var id: String { "\(scheduledMileage ?? 0)|\(date.timeIntervalSince1970)|\(shop ?? "")" }

    var total: Double { services.reduce(0) { $0 + $1.cost } }
    var completedCount: Int { services.filter { $0.notes != ServiceLog.notCheckedNote }.count }
    var documentId: UUID? { services.lazy.compactMap(\.receiptDocumentId).first }
    var title: String { shop ?? scheduledMileage.map { "\($0.formatted()) mi service" } ?? "Service" }
    var isFromScan: Bool { services.contains { $0.isFromReceiptScan == true } }
    /// Tax, fees or a discount, shown on its own line.
    var otherCharges: Double { services.reduce(0) { $0 + ($1.otherCharges ?? 0) } }

    init?(scheduledMileage: Int? = nil, services: [ServiceLog]) {
        guard let first = services.first else { return nil }
        self.scheduledMileage = scheduledMileage
        self.date = first.date
        self.mileage = services.map(\.mileage).max() ?? first.mileage
        let shop = first.shop?.trimmingCharacters(in: .whitespaces) ?? ""
        self.shop = shop.isEmpty ? nil : shop
        self.services = services
    }

    /// The receipts for a scheduled visit, newest first. Usually one, but its services can
    /// have been done on different days or at different shops.
    static func receipts(for milestone: ServicePlanMilestone, logs: [ServiceLog]) -> [ServiceReceipt] {
        let order = milestone.itemsByAction.map(\.name)
        func rank(_ log: ServiceLog) -> Int { order.firstIndex(of: log.planName) ?? order.count }
        return ServiceVisit.group(logs).compactMap { visit in
            ServiceReceipt(
                scheduledMileage: milestone.mileage,
                services: visit.services.sorted { (rank($0), $0.name) < (rank($1), $1.name) }
            )
        }
    }
}

/// Colors from the receipt design that no app color matches.
private enum ReceiptStyle {
    static let background = Color(hex: "F1F0EC")
    static let ink = Color(hex: "202531")
    static let muted = Color(hex: "596274")
    static let green = Color(hex: "206F64")
    static let amber = Color(hex: "874B1C")
    static let dash = Color(hex: "B9BAB7")
    static let thumbnail = Color(hex: "E8EAE7")
}

// MARK: - Screen

/// A logged visit as an itemized receipt (Figma: Service saved, node 323:3080).
struct ServiceReceiptView: View {
    let receipt: ServiceReceipt
    let vehicle: Vehicle
    /// Runs instead of going back a screen, when the receipt is the first screen shown.
    var onBack: (() -> Void)?
    let onViewPlan: () -> Void

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var previewURL: URL?
    @State private var pictureURL: URL?

    /// The shop's own receipt, saved with the visit.
    private var document: VehicleDocument? {
        guard let id = receipt.documentId else { return nil }
        return appState.documents.first { $0.id == id }
    }

    var body: some View {
        VStack(spacing: 0) {
            navBar

            ScrollView {
                VStack(spacing: 8) {
                    ReceiptPaperView(receipt: receipt, vehicleName: vehicle.fullDisplayName)
                        .padding(.bottom, 6)
                    if let document {
                        linkRow("View shop receipt") { previewURL = appState.fileURL(for: document) }
                    }
                    linkRow("View service plan", action: onViewPlan)
                }
                .padding(.horizontal, 20)
                .padding(.top, 31)
                .padding(.bottom, 32)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(ReceiptStyle.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .swipeBack(action: goBack)
        .privateQuickLookPreview($previewURL)
        .task { pictureURL = ReceiptPaperView.pictureFile(of: receipt, vehicleName: vehicle.fullDisplayName) }
    }

    private func goBack() {
        if let onBack { onBack() } else { dismiss() }
    }

    private var navBar: some View {
        ZStack {
            Text("Service receipt")
                .font(.quicksand(.bold, size: 18))
                .foregroundStyle(ReceiptStyle.ink)
                .accessibilityAddTraits(.isHeader)

            HStack {
                BackButton(action: goBack)
                Spacer()
                if let pictureURL {
                    ShareLink(item: pictureURL) {
                        Image(icon: "square.and.arrow.up")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(ReceiptStyle.ink)
                            .offset(y: -1)
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityLabel("Share receipt")
                }
            }
            .padding(.horizontal, 18)
        }
        .frame(height: 50)
    }

    private func linkRow(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.quicksand(.semibold, size: 15))
                Spacer()
                Image(icon: "chevron.right")
                    .font(.system(size: 16, weight: .semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(ReceiptStyle.ink)
            .padding(.leading, 17)
            .padding(.trailing, 16)
            .frame(minHeight: 52)
            .background(.white, in: RoundedRectangle(cornerRadius: 14))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Paper

/// The receipt itself, also what gets shared.
private struct ReceiptPaperView: View {
    let receipt: ServiceReceipt
    let vehicleName: String

    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    private static func money(_ amount: Double) -> String {
        (amount < 0 ? "-$" : "$") + abs(amount).formatted(.number.precision(.fractionLength(2)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 5) {
                Text(receipt.title)
                    .font(.quicksand(.bold, size: 24))
                    .foregroundStyle(ReceiptStyle.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(Self.day(receipt.date))
                    .font(.quicksand(.medium, size: 15))
                    .foregroundStyle(ReceiptStyle.muted)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 43)
            .padding(.bottom, 21)

            perforation

            VStack(spacing: 15) {
                detailRow("Vehicle", vehicleName)
                detailRow("Actual mileage", "\(receipt.mileage.formatted()) mi")
                detailRow("Logged via", receipt.isFromScan ? "Receipt scan" : "Manual entry")
            }
            .padding(.top, 18)
            .padding(.bottom, 28)

            // The paper is notched where this line meets its edges.
            perforation
                .anchorPreference(key: NotchAnchorKey.self, value: .center) { $0 }

            HStack {
                Text("WORK COMPLETED")
                Spacer()
                Text("AMOUNT")
            }
            .font(.plexMono(.medium, size: 13))
            .foregroundStyle(ReceiptStyle.muted)
            .padding(.top, 21)
            .padding(.bottom, 20)

            VStack(spacing: 24) {
                ForEach(receipt.services) { serviceRow($0) }
                if abs(receipt.otherCharges) >= 0.005 {
                    amountRow(receipt.otherCharges > 0 ? "Tax and other charges" : "Discount", receipt.otherCharges)
                }
            }
            .padding(.bottom, 23)

            perforation

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("Total cost")
                        .font(.quicksand(.bold, size: 19))
                        .fixedSize()
                    Spacer(minLength: 0)
                    Text(Self.money(receipt.total))
                        .font(.plexMono(.semibold, size: 28))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .foregroundStyle(ReceiptStyle.ink)
                Text("\(receipt.completedCount) service\(receipt.completedCount == 1 ? "" : "s") completed")
                    .font(.quicksand(.medium, size: 14))
                    .foregroundStyle(ReceiptStyle.muted)
            }
            .padding(.top, 20)
            .padding(.bottom, 44)
        }
        .padding(.horizontal, 22)
        .backgroundPreferenceValue(NotchAnchorKey.self) { anchor in
            GeometryReader { proxy in
                ReceiptPaperShape(notchY: anchor.map { proxy[$0].y })
                    .fill(.white)
                    .shadow(color: .black.opacity(0.09), radius: 7.5, y: 5)
            }
        }
        .overlay(alignment: .top) {
            Image(icon: "checkmark")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(ReceiptStyle.green, in: Circle())
                .padding(4)
                .background(ReceiptStyle.background, in: Circle())
                .offset(y: -26)
                .accessibilityHidden(true)
        }
    }

    private var perforation: some View {
        Line()
            .stroke(ReceiptStyle.dash, style: StrokeStyle(lineWidth: 1, dash: [4, 5]))
            .frame(height: 1)
            .accessibilityHidden(true)
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.quicksand(.medium, size: 14))
                .foregroundStyle(ReceiptStyle.muted)
                .fixedSize()
            Text(value)
                .font(.quicksand(.semibold, size: 15))
                .foregroundStyle(ReceiptStyle.ink)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private func amountRow(_ name: String, _ amount: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(name)
                .font(.quicksand(.semibold, size: 15))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text(Self.money(amount))
                .font(.plexMono(.medium, size: 15))
                .fixedSize()
        }
        .foregroundStyle(ReceiptStyle.ink)
    }

    private func serviceRow(_ service: ServiceLog) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            amountRow(service.name, service.cost - (service.otherCharges ?? 0))

            if let state = InspectionState.allCases.first(where: { $0.label == service.notes }) {
                HStack(spacing: 6) {
                    Image(icon: state == .allGood ? "checkmark" : state == .notChecked ? "minus" : "exclamationmark.triangle")
                        .font(.system(size: 11, weight: .semibold))
                        .accessibilityHidden(true)
                    Text(state.choiceTitle)
                        .font(.quicksand(.semibold, size: 14))
                }
                .foregroundStyle(state == .allGood ? ReceiptStyle.green : ReceiptStyle.amber)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct NotchAnchorKey: PreferenceKey {
    static let defaultValue: Anchor<CGPoint>? = nil
    static func reduce(value: inout Anchor<CGPoint>?, nextValue: () -> Anchor<CGPoint>?) {
        value = value ?? nextValue()
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.minX, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

/// Paper with rounded top corners, a notch on each side, and a torn bottom edge.
private struct ReceiptPaperShape: Shape {
    let notchY: CGFloat?

    func path(in rect: CGRect) -> Path {
        let corner: CGFloat = 12, tooth: CGFloat = 8
        let base = rect.maxY - tooth
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + corner))
        path.addQuadCurve(to: CGPoint(x: rect.minX + corner, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - corner, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + corner), control: CGPoint(x: rect.maxX, y: rect.minY))
        if let notchY {
            path.addLine(to: CGPoint(x: rect.maxX, y: notchY - 12))
            path.addCurve(
                to: CGPoint(x: rect.maxX, y: notchY + 12),
                control1: CGPoint(x: rect.maxX - 16, y: notchY - 12),
                control2: CGPoint(x: rect.maxX - 16, y: notchY + 12)
            )
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: base))

        // An even number of steps, so both edges end at the same height.
        let steps = max(2, Int((rect.width / 15.74).rounded()) * 2)
        let step = rect.width / CGFloat(steps)
        for i in 1...steps {
            path.addLine(to: CGPoint(x: rect.maxX - CGFloat(i) * step, y: i.isMultiple(of: 2) ? base : rect.maxY))
        }
        if let notchY {
            path.addLine(to: CGPoint(x: rect.minX, y: notchY + 12))
            path.addCurve(
                to: CGPoint(x: rect.minX, y: notchY - 12),
                control1: CGPoint(x: rect.minX + 16, y: notchY + 12),
                control2: CGPoint(x: rect.minX + 16, y: notchY - 12)
            )
        }
        path.closeSubpath()
        return path
    }
}

// MARK: - Sharing

extension ReceiptPaperView {
    /// Saves the receipt as a picture to share. Returns nil if it couldn't be drawn or saved.
    @MainActor
    static func pictureFile(of receipt: ServiceReceipt, vehicleName: String) -> URL? {
        let renderer = ImageRenderer(
            content: ReceiptPaperView(receipt: receipt, vehicleName: vehicleName)
                .frame(width: 362)
                .padding(EdgeInsets(top: 46, leading: 20, bottom: 32, trailing: 20))
                .background(ReceiptStyle.background)
        )
        renderer.scale = 3
        let url = URL.temporaryDirectory.appending(path: "Service receipt.png")
        guard let data = renderer.uiImage?.pngData(), (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        return url
    }
}
