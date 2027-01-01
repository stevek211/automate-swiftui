import AmplitudeSessionReplay
import PDFKit
import SwiftUI

/// "Review service": what was read from the receipt, to check before saving (Figma: Review service).
struct ReceiptReviewView: View {
    let document: PendingDocument
    let vehicle: Vehicle
    let onClose: () -> Void
    let onSaved: (ServiceReceipt) -> Void

    struct Item: Identifiable, Equatable {
        let id = UUID()
        var name: String
        var cost: Double?
        var passed: Bool?
    }

    private enum Field: Equatable {
        case shop, total
        /// nil adds a service.
        case service(Item?)
    }

    @Environment(AppState.self) private var appState
    @State private var shop: String
    @State private var date: Date?
    @State private var mileage: Int?
    @State private var isMileageChecked: Bool
    @State private var items: [Item]
    /// The receipt's total. It stays put when services are corrected; nil means add them up.
    @State private var paid: Double?
    /// What looked wrong. Each goes away once it's been checked.
    @State private var doubts: ReceiptDoubts
    private let recommended: [String]

    @State private var page: UIImage?
    @State private var editing: Field?
    @State private var nameText = ""
    @State private var amountText = ""
    @State private var showMileage = false
    @State private var showDate = false
    @State private var showOriginal = false
    @State private var showDiscard = false
    @State private var showSaveFailed = false

    init(
        document: PendingDocument, vehicle: Vehicle, result: ReceiptReader.Result,
        onClose: @escaping () -> Void, onSaved: @escaping (ServiceReceipt) -> Void
    ) {
        self.document = document
        self.vehicle = vehicle
        self.onClose = onClose
        self.onSaved = onSaved
        let details = result.details
        _shop = State(initialValue: details.shop ?? "")
        _date = State(initialValue: details.date)
        _mileage = State(initialValue: details.mileage)
        // A picture can be misread, and the whole plan follows from this number.
        let isFarOff = details.mileage.map { MileageCheckSheet.isFarAhead($0, of: vehicle) } ?? true
        _isMileageChecked = State(initialValue: result.isMileageExact && !isFarOff && result.doubts.mileage == nil)
        _doubts = State(initialValue: result.doubts)
        _items = State(initialValue: details.services.map { Item(name: $0.name, cost: $0.cost, passed: $0.passed) })
        _paid = State(initialValue: details.total)
        recommended = details.recommended
    }

    private var servicesTotal: Double { items.compactMap(\.cost).reduce(0, +) }
    private var total: Double { paid ?? servicesTotal }
    /// What was paid beyond the services listed: tax, fees or a discount.
    private var otherCharges: Double { total - servicesTotal }
    private var hasOtherCharges: Bool { abs(otherCharges) >= 0.005 }

    // MARK: - What's left to do

    private enum Step { case mileage, date, total, service, save }

    private var nextStep: Step {
        if mileage == nil || !isMileageChecked { return .mileage }
        if date == nil || doubts.date != nil { return .date }
        if doubts.total != nil { return .total }
        return items.isEmpty ? .service : .save
    }

    private var nextStepText: (note: String, button: String) {
        switch nextStep {
        case .mileage where mileage == nil: ("We scanned your receipt but couldn’t find the mileage at the time of service. Please enter it manually.", "Add mileage")
        case .mileage: ("Please check the mileage before saving.", "Check mileage")
        case .date where date == nil: ("We couldn’t find the date on this receipt.", "Add date")
        case .date: ("Please check the date before saving.", "Check date")
        case .total: (doubts.total ?? "", "Check total")
        case .service: ("Add at least one service before saving.", "Add a service")
        case .save: ("We’ll save the receipt and update your plan.", "Save service")
        }
    }

    private func takeNextStep() {
        switch nextStep {
        case .mileage: showMileage = true
        case .date: showDate = true
        case .total: edit(.total)
        case .service: edit(.service(nil))
        case .save: save()
        }
    }

    // MARK: - Screen

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                originalRow
                    .padding(.top, 18)
                visitCard
                    .padding(.top, 17)
                HStack {
                    Text("Completed work")
                        .font(.quicksandScaled(.bold, size: 18))
                        .foregroundStyle(ScanStyle.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    if !items.isEmpty {
                        Button { edit(.service(nil)) } label: {
                            Text("Add")
                                .font(.quicksandScaled(.bold, size: 15))
                                .foregroundStyle(ScanStyle.green)
                                .padding(.horizontal, 19)
                                .padding(.vertical, 12)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.vertical, -12)
                        .accessibilityLabel("Add a service")
                    }
                }
                .padding(.top, 23)
                servicesCard
                    .padding(.top, 14)
                if !recommended.isEmpty {
                    recommendedNote
                        .padding(.top, 20)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .background(ScanStyle.background.ignoresSafeArea())
        .task { page = document.firstPage() }
        .sheet(isPresented: $showMileage) {
            MileageCheckSheet(document: document, shop: shop, vehicle: vehicle, mileage: mileage, doubt: doubts.mileage) {
                mileage = $0
                doubts.mileage = nil
                isMileageChecked = true
            }
        }
        .sheet(isPresented: $showDate) { ReceiptDateSheet(date: date) { date = $0; doubts.date = nil } }
        .fullScreenCover(isPresented: $showOriginal) { OriginalReceiptView(document: document) }
        .alert(editTitle, isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) { editor }
        .confirmationDialog("Discard this receipt?", isPresented: $showDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive, action: onClose)
            Button("Keep Reviewing", role: .cancel) {}
        } message: {
            Text("This service hasn’t been saved yet.")
        }
        .alert("Couldn’t save the receipt", isPresented: $showSaveFailed) {
            Button("Cancel", role: .cancel) {}
            Button("Save Without It") { save(keepsReceipt: false) }
        } message: {
            Text("There may not be enough free space on this phone.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("Review service")
                    .font(.quicksandScaled(.bold, size: 26))
                    .foregroundStyle(ScanStyle.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                ScanCloseButton { showDiscard = true }
            }
            Text([vehicle.displayName, vehicle.trim ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.quicksandScaled(.semibold, size: 15))
                .foregroundStyle(ScanStyle.muted)
            if let note = doubts.car ?? doubts.reader {
                Text(note)
                    .font(.quicksandScaled(.semibold, size: 14))
                    .foregroundStyle(ScanStyle.amber)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ScanStyle.amberFill, in: RoundedRectangle(cornerRadius: 12))
                    .padding(.top, 8)
            }
        }
    }

    private var originalRow: some View {
        Button { showOriginal = true } label: {
            HStack(spacing: 12) {
                document.table
                    .overlay {
                        if let page {
                            Image(uiImage: page).resizable().scaledToFit().padding(4).amp_setBlocked(true)
                        }
                    }
                    .frame(width: 46, height: 57)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 6) {
                    Text(document.displayName)
                        .font(.quicksandScaled(.bold, size: 15))
                        .foregroundStyle(ScanStyle.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(document.typeLabel)
                        .font(.quicksandScaled(.semibold, size: 13))
                        .foregroundStyle(ScanStyle.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text("View")
                    .font(.quicksandScaled(.bold, size: 15))
                    .foregroundStyle(ScanStyle.green)
            }
            .padding(.leading, 12)
            .padding(.trailing, 19)
            .padding(.vertical, 10)
            .scanCard()
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the original receipt")
    }

    private var visitCard: some View {
        VStack(spacing: 0) {
            detailRow("Shop", shop.isEmpty ? nil : shop) { edit(.shop) }
            divider
            detailRow("Date", date?.formatted(.dateTime.month(.abbreviated).day().year()), needsCheck: date == nil || doubts.date != nil, doubt: doubts.date) { showDate = true }
            divider.opacity(isMileageChecked ? 1 : 0)
            detailRow("Mileage", mileage.map { "\($0.formatted()) mi" }, needsCheck: !isMileageChecked, doubt: doubts.mileage) { showMileage = true }
        }
        .scanCard()
    }

    private func detailRow(_ label: String, _ value: String?, needsCheck: Bool = false, doubt: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) {
                    Text(label)
                        .font(.quicksandScaled(.semibold, size: 15))
                        .foregroundStyle(ScanStyle.muted)
                    if needsCheck, value != nil {
                        Text("Check")
                            .font(.quicksandScaled(.bold, size: 13))
                            .foregroundStyle(ScanStyle.amber)
                            .padding(.leading, 7)
                    }
                    Text(value ?? "Add")
                        .font(.quicksandScaled(.bold, size: 16))
                        .foregroundStyle(value != nil ? ScanStyle.ink : needsCheck ? ScanStyle.amber : ScanStyle.muted)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    Image(icon: "pencil")
                        .font(.system(size: 16))
                        .foregroundStyle(ScanStyle.muted)
                        .accessibilityHidden(true)
                }
                if let doubt { DoubtText(doubt) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 49)
            .background(needsCheck ? ScanStyle.amberFill : .white)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Edits this")
    }

    private var servicesCard: some View {
        VStack(spacing: 0) {
            ForEach(items) { item in
                if item != items.first { divider }
                Button { edit(.service(item)) } label: {
                    HStack(spacing: 9) {
                        Image(ServiceCategoryIcon.asset(for: item.name))
                            .accessibilityHidden(true)
                        Text(item.name)
                            .font(.quicksandScaled(.semibold, size: 15))
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(item.cost.map { Self.money($0) } ?? "Add price")
                            .font(.quicksandScaled(.bold, size: 15))
                            .foregroundStyle(item.cost == nil ? ScanStyle.muted : ScanStyle.ink)
                    }
                    .foregroundStyle(ScanStyle.ink)
                    .padding(.leading, 11)
                    .padding(.trailing, 14)
                    .padding(.vertical, 8)
                    .frame(minHeight: 53)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Edits or removes this service")
            }
            if hasOtherCharges, !items.isEmpty {
                divider
                HStack {
                    Text(otherCharges > 0 ? "Tax and other charges" : "Discount")
                    Spacer()
                    Text(Self.money(otherCharges))
                }
                .font(.quicksandScaled(.semibold, size: 15))
                .foregroundStyle(ScanStyle.muted)
                .padding(.leading, 16)
                .padding(.trailing, 14)
                .frame(minHeight: 49)
                .accessibilityElement(children: .combine)
            }
            if items.isEmpty {
                Button { edit(.service(nil)) } label: {
                    Label("Add a service", icon: "plus")
                        .font(.quicksandScaled(.bold, size: 15))
                        .foregroundStyle(ScanStyle.green)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .scanCard()
    }

    private var recommendedNote: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Recommended only")
                .font(.quicksandScaled(.bold, size: 14))
            Text("\(Self.list(recommended)) won’t be logged.")
                .font(.quicksandScaled(.medium, size: 14))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(ScanStyle.muted)
        .padding(.horizontal, 2)
        .accessibilityElement(children: .combine)
    }

    private var bottomBar: some View {
        VStack(spacing: 14) {
            Button { edit(.total) } label: {
                HStack {
                    Text("Total paid")
                        .font(.quicksandScaled(.semibold, size: 17))
                    Spacer()
                    Text(Self.money(total))
                        .font(.quicksandScaled(.bold, size: 23))
                }
                .foregroundStyle(doubts.total == nil ? ScanStyle.ink : ScanStyle.amber)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Edits the total")
            Text(nextStepText.note)
                .font(.quicksandScaled(.semibold, size: 14))
                .foregroundStyle(nextStep == .save ? ScanStyle.muted : ScanStyle.amber)
                .multilineTextAlignment(.center)
                // The longest note would otherwise fill a small screen at the largest text sizes.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .padding(.vertical, 6)
            ScanButton(title: nextStepText.button, action: takeNextStep)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 8)
        .background(Color.white.ignoresSafeArea())
        .overlay(alignment: .top) { ScanStyle.border.frame(height: 1) }
    }

    private var divider: some View {
        ScanStyle.border.frame(height: 1).padding(.horizontal, 16)
    }

    // MARK: - Editing

    private var editTitle: String {
        switch editing {
        case .shop: "Shop"
        case .total: "Total paid"
        case .service(nil): "Add a service"
        case .service, nil: "Edit service"
        }
    }

    @ViewBuilder
    private var editor: some View {
        switch editing {
        case .shop:
            TextField("Shop name", text: $nameText)
            Button("Cancel", role: .cancel) {}
            Button("Done") { shop = nameText.trimmingCharacters(in: .whitespaces) }
        case .total:
            TextField("Total", text: $amountText).keyboardType(.decimalPad)
            Button("Cancel", role: .cancel) {}
            Button("Done") {
                paid = parsedCostInput(amountText)
                doubts.total = nil
            }
        case .service(let item):
            TextField("Service", text: $nameText)
            TextField("Price", text: $amountText).keyboardType(.decimalPad)
            Button("Cancel", role: .cancel) {}
            Button(item == nil ? "Add" : "Done") { apply(to: item) }
            if let item {
                Button("Remove", role: .destructive) { withAnimation { items.removeAll { $0.id == item.id } } }
            }
        case nil:
            EmptyView()
        }
    }

    private func edit(_ field: Field) {
        switch field {
        case .shop: nameText = shop
        case .total: amountText = formattedCostInput(Self.plain(total))
        case .service(let item):
            nameText = item?.name ?? ""
            amountText = item?.cost.map { formattedCostInput(Self.plain($0)) } ?? ""
        }
        editing = field
    }

    private func apply(to item: Item?) {
        let name = nameText.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let cost = parsedCostInput(amountText)
        if let index = items.firstIndex(where: { $0.id == item?.id }) {
            items[index].name = name
            items[index].cost = cost
        } else {
            withAnimation { items.append(Item(name: name, cost: cost)) }
        }
    }

    // MARK: - Saving

    private func save(keepsReceipt: Bool = true) {
        guard let mileage, let date, !items.isEmpty else { return }
        let place = shop.isEmpty ? nil : shop
        var documentId: UUID?
        if keepsReceipt {
            documentId = appState.addDocument(
                vehicleId: vehicle.id, title: place ?? "Service", category: .receipts,
                kind: document.kind, data: document.data, serviceDate: date
            )?.id
            if documentId == nil {
                showSaveFailed = true
                return
            }
        }

        let shares = Self.split(otherCharges, over: items.map { $0.cost ?? 0 })
        let logs = zip(items, shares).map { item, share in
            ServiceLog(
                id: UUID(), vehicleId: vehicle.id, name: item.name, date: date, mileage: mileage,
                cost: (item.cost ?? 0) + share, shop: place,
                notes: item.passed.map { ($0 ? InspectionState.allGood : .needsAttention).label },
                category: .inferred(from: item.name), receiptDocumentId: documentId,
                isFromReceiptScan: true, otherCharges: share == 0 ? nil : share
            )
        }
        logs.forEach(appState.addServiceLog)
        AnalyticsService.shared.track(.serviceLogged(source: "scan", serviceCount: logs.count, hasReceipt: documentId != nil))
        if let receipt = ServiceReceipt(services: logs) { onSaved(receipt) }
    }

    /// Shares tax or a discount between services by price, to the cent.
    static func split(_ amount: Double, over costs: [Double]) -> [Double] {
        guard abs(amount) >= 0.005, !costs.isEmpty else { return costs.map { _ in 0 } }
        let sum = costs.reduce(0, +)
        var left = (amount * 100).rounded()
        var shares = costs.map { cost -> Double in
            let share = (amount * 100 * (sum > 0 ? cost / sum : 1 / Double(costs.count))).rounded()
            left -= share
            return share
        }
        let biggest = costs.indices.max { costs[$0] < costs[$1] } ?? 0
        shares[biggest] += left
        return shares.map { $0 / 100 }
    }

    // MARK: - Text

    private static func money(_ amount: Double) -> String {
        (amount <= -0.005 ? "-$" : "$") + abs(amount).formatted(.number.precision(.fractionLength(2)))
    }

    private static func plain(_ amount: Double) -> String {
        max(0, amount).formatted(.number.precision(.fractionLength(2)).grouping(.never))
    }

    /// "Replace cabin air filter" → "Cabin air filter replacement".
    private static func list(_ names: [String]) -> String {
        let jobs = names.map { name -> String in
            guard name.lowercased().hasPrefix("replace ") else { return name }
            return name.dropFirst(8) + " replacement"
        }
        let text = jobs.formatted(.list(type: .and))
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

/// Why something needs a second look.
private struct DoubtText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.quicksandScaled(.semibold, size: 13))
            .foregroundStyle(ScanStyle.amber)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension View {
    func scanCard() -> some View {
        background(.white)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(ScanStyle.border, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 16))
    }
}

/// The design's three icons: a drop for oil and fluids, a disc for brakes and tires, tools for the rest.
enum ServiceCategoryIcon {
    static func asset(for name: String) -> String {
        switch ServiceCategory.inferred(from: name) {
        case .oil, .fluids, .cooling: "logservice-icon-category-drop"
        case .brakes, .tires: "logservice-icon-category-disc"
        default: "logservice-icon-category-tools"
        }
    }
}

// MARK: - Mileage

/// Compares the mileage with the receipt (Figma: Check mileage).
struct MileageCheckSheet: View {
    let document: PendingDocument
    let shop: String
    let vehicle: Vehicle
    /// What looked wrong with the mileage that was read, shown until it's changed.
    let doubt: String?
    private let mileageRead: Int?
    let onConfirm: (Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @FocusState private var isFocused: Bool

    init(document: PendingDocument, shop: String, vehicle: Vehicle, mileage: Int?, doubt: String?, onConfirm: @escaping (Int) -> Void) {
        self.document = document
        self.doubt = doubt
        mileageRead = mileage
        self.shop = shop
        self.vehicle = vehicle
        self.onConfirm = onConfirm
        _text = State(initialValue: mileage?.formatted() ?? "")
    }

    /// Far more than the car has, which is usually an extra or misread digit.
    static func isFarAhead(_ mileage: Int, of vehicle: Vehicle) -> Bool {
        vehicle.mileage > 0 && mileage > vehicle.mileage + 25_000
    }

    private var mileage: Int? {
        guard let value = Int(text.filter(\.isNumber)), (1...999_999).contains(value) else { return nil }
        return value
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    if !shop.isEmpty {
                        Text(shop.uppercased())
                            .font(.quicksandScaled(.bold, size: 11))
                            .foregroundStyle(ScanStyle.muted)
                            .lineLimit(1)
                    }
                    Text("Check mileage")
                        .font(.quicksandScaled(.bold, size: 22))
                        .foregroundStyle(ScanStyle.ink)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer()
                ScanCloseButton(fill: ScanStyle.background) { dismiss() }
            }
            .padding(.horizontal, 20)
            .padding(.top, 26)
            .padding(.bottom, 8)
            ScanStyle.border.frame(height: 1)

            ReceiptPages(document: document, background: .white)
                .frame(maxHeight: .infinity)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)

            VStack(alignment: .leading, spacing: 11) {
                Text("Mileage on receipt")
                    .font(.quicksandScaled(.semibold, size: 15))
                    .foregroundStyle(ScanStyle.muted)
                HStack {
                    TextField("e.g. 47,230", text: $text)
                        .mileageCommas($text)
                        .keyboardType(.numberPad)
                        .focused($isFocused)
                        .font(.quicksandScaled(.bold, size: 21))
                        .foregroundStyle(ScanStyle.ink)
                        .tint(ScanStyle.green)
                        .accessibilityLabel("Mileage on receipt")
                    Text("mi")
                        .font(.quicksandScaled(.bold, size: 17))
                        .foregroundStyle(ScanStyle.muted)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 57)
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(ScanStyle.green, lineWidth: 1))
                .contentShape(Rectangle())
                .onTapGesture { isFocused = true }
                if let mileage, Self.isFarAhead(mileage, of: vehicle) {
                    Text("That’s far more than the \(vehicle.mileage.formatted()) mi saved for this car. Check for an extra digit.")
                        .font(.quicksandScaled(.semibold, size: 14))
                        .foregroundStyle(ScanStyle.amber)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let doubt, mileage == mileageRead {
                    Text(doubt)
                        .font(.quicksandScaled(.semibold, size: 14))
                        .foregroundStyle(ScanStyle.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 20)

            ScanButton(title: mileage.map { "Confirm \($0.formatted()) mi" } ?? "Enter the mileage", fill: ScanStyle.ink) {
                guard let mileage else { return }
                onConfirm(mileage)
                dismiss()
            }
            .disabled(mileage == nil)
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 12)
        }
        .background(.white)
        .presentationDetents([.fraction(0.9)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
        .presentationBackground(.white)
    }
}

// MARK: - Date

private struct ReceiptDateSheet: View {
    let onDone: (Date) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date

    init(date: Date?, onDone: @escaping (Date) -> Void) {
        self.onDone = onDone
        _date = State(initialValue: date ?? .now)
    }

    var body: some View {
        VStack(spacing: 12) {
            ScanTitleBar(title: "Service date") { dismiss() }
            DatePicker("Service date", selection: $date, in: ...Date.now, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(ScanStyle.green)
            ScanButton(title: "Done") {
                onDone(date)
                dismiss()
            }
        }
        .padding(20)
        .presentationDetents([.height(530)])
        .presentationBackground(.white)
    }
}

// MARK: - Original file

/// The photo or PDF itself (Figma: Original file).
private struct OriginalReceiptView: View {
    let document: PendingDocument
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ScanTitleBar(title: document.displayName) { dismiss() }
            ReceiptPages(document: document, background: UIColor(document.table))
                .padding(16)
                .background(document.table)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .frame(maxHeight: 501)
                .padding(.top, 40)
            Text(document.typeLabel)
                .font(.quicksandScaled(.bold, size: 15))
                .foregroundStyle(ScanStyle.muted)
                .padding(.top, 22)
            Spacer(minLength: 16)
            ScanButton(title: "Back to review") { dismiss() }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .background(ScanStyle.background.ignoresSafeArea())
    }
}

/// Every page of the receipt, with pinch to zoom.
struct ReceiptPages: View {
    let document: PendingDocument
    let background: UIColor

    var body: some View {
        PagesView(document: document, background: background)
            .amp_setBlocked(true)
            .accessibilityLabel("Your receipt")
    }

    private struct PagesView: UIViewRepresentable {
        let document: PendingDocument
        let background: UIColor

        func makeUIView(context: Context) -> PDFView {
            let view = PDFView()
            view.backgroundColor = background
            view.displayBox = .cropBox
            view.pageShadowsEnabled = false
            if document.kind == .pdf {
                view.document = PDFDocument(data: document.data)
            } else if let image = document.firstPage(), let page = PDFPage(image: image) {
                let pages = PDFDocument()
                pages.insert(page, at: 0)
                view.document = pages
            }
            view.displayMode = (view.document?.pageCount ?? 1) > 1 ? .singlePageContinuous : .singlePage
            view.autoScales = true
            return view
        }

        func updateUIView(_ view: PDFView, context: Context) {}
    }
}
