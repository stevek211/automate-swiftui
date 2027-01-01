import SwiftUI
import PhotosUI

// MARK: - Inspection State

enum InspectionState: CaseIterable, Equatable {
    case notChecked, allGood, needsAttention

    var label: String {
        switch self {
        case .notChecked:    return ServiceLog.notCheckedNote
        case .allGood:       return ServiceLog.checkedNotePrefix + "all good"
        case .needsAttention: return ServiceLog.checkedNotePrefix + "needs attention"
        }
    }

    /// Short name on the choice button.
    var choiceTitle: String {
        switch self {
        case .notChecked:     return "Not checked"
        case .allGood:        return "All good"
        case .needsAttention: return "Needs attention"
        }
    }
}

/// Colors for the Log Service sheet (Figma: Log Service).
private enum LogSheetStyle {
    static var label: Color { Color.theme.mutedText }
    static var placeholder: Color { Color.theme.mutedText.opacity(0.85) }
    static var outline: Color { Color.theme.border }
    static var itemFill: Color { Color(hex: "F7F7F5") }
    static var disabledFill: Color { Color.theme.surfaceAlt }
    static var green: Color { Color.theme.brandDeep }
    static var greenFill: Color { Color.theme.success.opacity(0.13) }
    // No palette token matches these, so they're fixed design colors.
    static let inspectionFill = Color(hex: "EFF6F3")
    static let attention = Color(hex: "955714")
}

private struct PendingServiceItemRemoval: Identifiable, Equatable {
    enum Source: Equatable {
        case milestone(UUID)
        case custom(String)
    }

    let id = UUID()
    let name: String
    let source: Source
}

// MARK: - Log Milestone Sheet

/// The "Log Service" sheet (Figma: Log Service).
/// Each service has its own cost; Total Cost is their running sum. Parts that were only looked at
/// sit together under "Multi-point inspection" and have a result instead of a cost.
struct LogMilestoneSheet: View {
    let milestone: ServicePlanMilestone
    let vehicle: Vehicle
    /// Replaces "10,000 mi service" for a service that isn't tied to a mileage.
    var title: String?
    var onSave: ([ServiceLog], [String]) -> Void = { _, _ in }

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var selectedDate = Date()
    @State private var showDatePicker = false
    @State private var shop: String = ""
    @State private var serviceMileageText: String
    @State private var inspectionStates: [UUID: InspectionState] = [:]
    @State private var removedItemIDs: Set<UUID> = []
    /// "If needed" items the user says were done. They start out, so nobody logs one by accident.
    @State private var addedConditionalIDs: Set<UUID> = []
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var inspectionsOpen = false
    @State private var customItems: [String] = []
    /// Cost typed for each service item, keyed by `costKey(for:)`.
    @State private var itemCostTexts: [String: String] = [:]
    @State private var showAddItem = false
    @State private var newItemDraft = ""
    @State private var pendingRemoval: PendingServiceItemRemoval?
    /// The field being edited. While set, a Done bar sits above the keyboard and the field is scrolled into view.
    @FocusState private var focusedField: LogSheetField?
    @State private var keyboardVisible = false
    /// Measured heights of the handle + header, the whole form, and the total + Save bar.
    /// The sheet is sized from these.
    @State private var topHeight: CGFloat = 0
    @State private var formHeight: CGFloat = 0
    @State private var footerHeight: CGFloat = 0
    /// Photo or PDF of the receipt. Only stored once the user taps Save.
    @State private var receipt: PendingDocument?
    @State private var showReceiptSources = false
    @State private var showPhotoPicker = false
    @State private var showFileImporter = false
    @State private var showCamera = false
    @State private var photoItem: PhotosPickerItem?
    @State private var receiptError: String?

    init(
        milestone: ServicePlanMilestone,
        vehicle: Vehicle,
        title: String? = nil,
        onSave: @escaping ([ServiceLog], [String]) -> Void = { _, _ in }
    ) {
        self.milestone = milestone
        self.vehicle = vehicle
        self.title = title
        self.onSave = onSave
        self._serviceMileageText = State(initialValue: "")
    }

    var body: some View {
        ZStack {
            editContent

            if let pendingRemoval {
                Color.black.opacity(0.22)
                    .ignoresSafeArea()
                    .transition(.opacity)

                removeConfirmationPopup(pendingRemoval)
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
            }
        }
        .animation(Self.resizeAnimation, value: pendingRemoval)
        .modifier(AnimatedSheetHeight(height: sheetHeight))
        .presentationDragIndicator(.hidden)
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            Task { await attachPhoto(item) }
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.pdf, .image]) { result in
            guard case .success(let url) = result else { return }
            do {
                receipt = try PendingDocument(fileURL: url, category: .receipts)
            } catch {
                receiptError = error.localizedDescription
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraCapture { image in
                if let image { receipt = PendingDocument(image: image, category: .receipts) }
            }
            .ignoresSafeArea()
            .hiddenFromReplay()
        }
        .alert(
            "Couldn’t add the receipt",
            isPresented: Binding(get: { receiptError != nil }, set: { if !$0 { receiptError = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(receiptError ?? "")
        }
    }

    /// One curve for the rows and the sheet, so they move together.
    private static let resizeAnimation = Animation.easeInOut(duration: 0.25)

    /// Hugs the content, up to 90% of the screen; past that the form scrolls.
    /// Zero until the content has been measured.
    private var sheetHeight: CGFloat {
        guard topHeight > 0, formHeight > 0, footerHeight > 0 else { return 0 }
        let contentHeight = topHeight + formHeight + footerHeight
        guard let window else { return contentHeight }
        // A detent's height leaves out the bottom safe area, so take it off the cap too.
        return min(contentHeight, window.bounds.height * 0.9 - window.safeAreaInsets.bottom)
    }

    private var window: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first
    }

    private var editContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                dragHandle
                header
            }
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { topHeight = $0 }
            ScrollViewReader { proxy in
                ScrollView {
                    formContent
                        .padding(.horizontal, 20)
                        .padding(.top, 20)
                        .padding(.bottom, 44)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { newHeight in
                            // The first measurement sets the opening size, so it isn't animated.
                            withAnimation(formHeight == 0 ? nil : Self.resizeAnimation) { formHeight = newHeight }
                        }
                        // Tapping empty space closes the keyboard. The gesture sits
                        // on the background, not the form: on the form it swallowed
                        // taps meant for the calendar (a UIKit view underneath).
                        .background {
                            Color.white
                                .contentShape(Rectangle())
                                .onTapGesture { focusedField = nil }
                        }
                }
                .scrollDismissesKeyboard(.interactively)
                // Only scrolls once the form is taller than the sheet can get.
                .scrollBounceBehavior(.basedOnSize)
                // Opening the inspections brings them up, so their choices are on screen.
                .onChange(of: inspectionsOpen) { _, open in
                    guard open == true else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(Self.inspectionsID, anchor: UnitPoint(x: 0.5, y: 0.027)) }
                    }
                }
                .onChange(of: focusedField) { _, field in
                    guard let field else { return }
                    // Wait for the keyboard, then scroll only if the field is hidden
                    // (nil anchor), so hopping between visible fields doesn't move
                    // the form under the next tap.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(field)
                        }
                    }
                }
            }
            if !keyboardVisible {
                totalAndSaveBar
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
            } else if focusedField != nil {
                // Sits just above the keyboard: number pads have no return key.
                keyboardDoneBar
            }
        }
        .background(.white)
        // Focus can stay set after its field is removed (e.g. closing "Add
        // another item"), so the Done bar follows the keyboard itself.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
        }
    }

    // MARK: - Header

    private var dragHandle: some View {
        Capsule()
            .fill(Color.theme.borderStrong)
            .frame(width: 38, height: 4)
            .frame(maxWidth: .infinity)
            .frame(height: 24)
    }

    private var visitName: String { title ?? "\(milestone.mileage.formatted()) mi service" }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("LOG SERVICE")
                    .font(.quicksand(.bold, size: 11))
                                        .foregroundStyle(LogSheetStyle.label)
                Text(visitName)
                    .font(.quicksand(.bold, size: 21))
                    .foregroundStyle(ServicePlanPalette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button { dismiss() } label: {
                Image("logbook-icon-close")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // A 44pt tap area around the 34pt circle.
            .padding(-5)
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, 20)
        .frame(minHeight: 60)
        .overlay(alignment: .bottom) { divider }
    }

    private var divider: some View {
        Rectangle()
            .fill(LogSheetStyle.outline)
            .frame(height: 1)
    }

    // MARK: - Form Content

    private var formContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 14) {
                dateAndMileageRow
                if showDatePicker { datePicker }
                shopField
            }
            servicesCompletedSection
            receiptField
        }
    }

    // MARK: Date + Mileage

    private var dateAndMileageRow: some View {
        HStack(alignment: .top, spacing: 14) {
            labeledField("Date") {
                Button {
                    focusedField = nil
                    withAnimation(Self.resizeAnimation) { showDatePicker.toggle() }
                } label: {
                    Text(selectedDate.formatted(.dateTime.month(.abbreviated).day().year()))
                        .font(.quicksand(.medium, size: 15))
                        .foregroundStyle(ServicePlanPalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .outlinedInput(active: showDatePicker)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Date, \(selectedDate.formatted(date: .long, time: .omitted))")
            }

            labeledField("Mileage *", focusing: .mileage) {
                HStack(spacing: 4) {
                    TextField(
                        "",
                        text: $serviceMileageText,
                        prompt: Text(serviceMileageText.isEmpty ? "Enter miles" : "") // a hidden hint would still take its width
                            .font(.quicksand(.regular, size: 15))
                            .foregroundStyle(LogSheetStyle.placeholder)
                    )
                    .mileageCommas($serviceMileageText)
                    .font(.quicksand(.medium, size: 15))
                    .foregroundStyle(ServicePlanPalette.textPrimary)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.plain)
                    .monospacedDigit()
                    .focused($focusedField, equals: .mileage)
                    .accessibilityLabel("Mileage, required")
                    // "80,000 mi": the unit follows the number once there is one.
                    .fixedSize(horizontal: !serviceMileageText.isEmpty, vertical: false)
                    if !serviceMileageText.isEmpty {
                        Text("mi")
                            .font(.quicksand(.medium, size: 15))
                            .foregroundStyle(ServicePlanPalette.textPrimary)
                    }
                }
                .outlinedInput(active: focusedField == .mileage)
                .id(LogSheetField.mileage)
            }
        }
    }

    private var datePicker: some View {
        DatePicker("", selection: $selectedDate, in: ...Date(), displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
            .tint(ServicePlanPalette.teal)
            .onChange(of: selectedDate) { _, _ in
                withAnimation(Self.resizeAnimation) { showDatePicker = false }
            }
            .transition(.opacity.combined(with: .move(edge: .top)))
    }

    // MARK: Shop

    private var shopField: some View {
        labeledField("Shop *", focusing: .shop) {
            TextField(
                "",
                text: $shop,
                prompt: Text("Enter shop name")
                    .font(.quicksand(.regular, size: 15))
                    .foregroundStyle(LogSheetStyle.placeholder)
            )
            .font(.quicksand(.medium, size: 15))
            .foregroundStyle(ServicePlanPalette.textPrimary)
            // Shop names are proper nouns: autocorrect flags them and its
            // replacement popovers swallow the next tap.
            .autocorrectionDisabled()
            .textInputAutocapitalization(.words)
            .submitLabel(.next)
            .onSubmit { focusedField = firstCostField }
            .focused($focusedField, equals: .shop)
            .accessibilityLabel("Shop, required")
            .outlinedInput(active: focusedField == .shop)
            .id(LogSheetField.shop)
        }
    }

    // MARK: Receipt

    /// Optional photo or PDF. Tapping it again swaps the file; the x takes it off.
    private var receiptField: some View {
        HStack(spacing: 0) {
            Button {
                focusedField = nil
                showReceiptSources = true
            } label: {
                HStack(spacing: 12) {
                    Image("logservice-icon-receipt")
                        .foregroundStyle(receipt == nil ? ServicePlanPalette.textPrimary : LogSheetStyle.green)
                        .frame(width: 14, height: 18)
                    Text(receiptLabel)
                        .font(.quicksand(.semibold, size: 15))
                        .foregroundStyle(ServicePlanPalette.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if receipt == nil {
                        Text("Photo or PDF")
                            .font(.quicksand(.medium, size: 13))
                            .foregroundStyle(LogSheetStyle.label)
                            .lineLimit(1)
                        Image("logservice-icon-arrow")
                            .foregroundStyle(LogSheetStyle.label)
                            .frame(width: 5, height: 10)
                    }
                }
                .padding(.leading, 17)
                .padding(.trailing, receipt == nil ? 17 : 0)
                .frame(minHeight: 58)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(receipt == nil ? "Add a receipt photo or PDF" : "Receipt, \(receiptLabel)")
            .confirmationDialog("Add a receipt", isPresented: $showReceiptSources, titleVisibility: .visible) {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button("Take Photo") { showCamera = true }
                }
                Button("Choose from Photos") { showPhotoPicker = true }
                Button("Choose File") { showFileImporter = true }
            }

            if receipt != nil {
                Button { receipt = nil } label: {
                    Image("logservice-icon-receipt-remove")
                        .foregroundStyle(LogSheetStyle.label)
                        // 12pt x, 17pt in from the edge.
                        .frame(width: 46, height: 58)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove receipt")
            }
        }
        .outlined(radius: 14)
    }

    private var receiptLabel: String {
        guard let receipt else { return "Add receipt" }
        return receipt.suggestedTitle ?? "Photo added"
    }

    private func attachPhoto(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else {
            receiptError = "That photo couldn’t be loaded. Try another one."
            return
        }
        receipt = PendingDocument(image: image, category: .receipts)
    }

    // MARK: - Total + Save

    /// Stays put under the form, so the total and Save are always in view.
    private var totalAndSaveBar: some View {
        VStack(spacing: 9) {
            totalRow
            saveButton
        }
        .padding(.horizontal, 20)
        .padding(.top, 11)
        // The home indicator's space is already enough room under Save.
        .padding(.bottom, (window?.safeAreaInsets.bottom ?? 0) > 0 ? 0 : 18)
        .background(.white)
        .overlay(alignment: .top) { divider }
    }

    /// The running sum of every item's cost. Tapping it goes to the costs that make it up.
    private var totalRow: some View {
        Button(action: editCosts) {
            HStack(spacing: 10) {
                Text("Total cost")
                    .font(.quicksand(.semibold, size: 17))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("$\(formattedAmount(totalCost))")
                    .font(.quicksand(.bold, size: 19))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.15), value: totalCost)
            }
            .foregroundStyle(ServicePlanPalette.textPrimary)
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Total cost, $\(formattedAmount(totalCost))")
        .accessibilityHint("Edits the item costs")
    }

    /// Puts the cursor in the first item without a cost, or the first item if they all
    /// have one. With no items left, opens the row for adding one.
    private func editCosts() {
        let keys = visibleCostKeys
        if let key = keys.first(where: { itemCostTexts[$0] == nil }) ?? keys.first {
            focusedField = .itemCost(key)
        } else {
            withAnimation(Self.resizeAnimation) { showAddItem = true }
            focusedField = .newItem
        }
    }

    private var saveButton: some View {
        Button { save() } label: {
            Text("Save service")
                .font(.quicksand(.bold, size: 17))
                .foregroundStyle(canSave ? .white : LogSheetStyle.label)
                .frame(maxWidth: .infinity)
                .frame(height: 47)
                .background(canSave ? LogSheetStyle.green : LogSheetStyle.disabledFill)
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        // Not .plain: that fades a disabled button on top of its grey.
        .buttonStyle(ScaleButtonStyle())
        .disabled(!canSave)
    }

    // MARK: - Services Completed

    private static let inspectionsID = "inspections"

    private var hasWork: Bool { !visibleServices.isEmpty || !customItems.isEmpty }

    private var servicesCompletedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Services completed")
                    .font(.quicksand(.bold, size: 18))
                    .foregroundStyle(ServicePlanPalette.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                Text(hasWork ? "Remove any work that wasn’t done."
                     : listedInspections.isEmpty ? "You can save this visit without any items." : "Mark what was checked.")
                    .font(.quicksand(.medium, size: 14))
                    .foregroundStyle(LogSheetStyle.label)
            }
            .padding(.bottom, 5)

            // Listed as done; the user removes any that weren't.
            ForEach(visibleServices) { item in
                itemCard(item.name, kind: item.action.kind, category: item.category, action: item.action, costKey: costKey(for: item)) {
                    pendingRemoval = PendingServiceItemRemoval(name: item.name, source: .milestone(item.id))
                }
            }
            ForEach(customItems, id: \.self) { name in
                itemCard(name, kind: "Other", category: "", action: nil, costKey: customCostKey(name)) {
                    pendingRemoval = PendingServiceItemRemoval(name: name, source: .custom(name))
                }
            }
            if !listedInspections.isEmpty { inspectionSection }
            ForEach(openConditionals) { conditionalCard($0) }

            addAnotherItem
        }
    }

    // MARK: Item Cards

    /// One service: icon, kind and name, its cost, and the remove button.
    private func itemCard(
        _ name: String, kind: String, category: String, action: ServiceAction?, costKey: String, onRemove: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            ServiceItemIconView(name: name, category: category, action: action)
            VStack(alignment: .leading, spacing: 1) {
                Text(kind)
                    .font(.quicksand(.medium, size: 12))
                    .foregroundStyle(LogSheetStyle.label)
                Text(name)
                    .font(.quicksand(.bold, size: 14))
                    .foregroundStyle(ServicePlanPalette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            costField(key: costKey, name: name)
            removeButton(name: name, action: onRemove)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minHeight: 57)
        .background(LogSheetStyle.itemFill, in: RoundedRectangle(cornerRadius: 14))
    }

    /// "$ 0.00" cost input for one item. The box widens for amounts over "999.99".
    private func costField(key: String, name: String) -> some View {
        let text = Binding(
            get: { itemCostTexts[key] ?? "" },
            set: { itemCostTexts[key] = $0.isEmpty ? nil : $0 }
        )
        let field = LogSheetField.itemCost(key)

        return HStack(spacing: 4) {
            Text("$")
                .font(.quicksand(.medium, size: 14))
                .foregroundStyle(ServicePlanPalette.textPrimary)
                .fixedSize()
            TextField("", text: text, prompt: Text("0.00").foregroundStyle(ServicePlanPalette.textPrimary))
                .font(.quicksand(.semibold, size: 14))
                .foregroundStyle(ServicePlanPalette.textPrimary)
                .multilineTextAlignment(.trailing)
                .keyboardType(.decimalPad)
                .monospacedDigit()
                .focused($focusedField, equals: field)
                .costCommas(text)
        }
        .padding(.horizontal, 14)
        .frame(width: text.wrappedValue.count > 6 ? 108 : 84, height: 37)
        .outlined(radius: 10, active: focusedField == field)
        .contentShape(Rectangle())
        .onTapGesture { focusedField = field }
        .id(field)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name) cost")
    }

    private func removeButton(name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image("logbook-icon-remove")
                .foregroundStyle(LogSheetStyle.label)
                .padding(.trailing, 13)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The tap area runs to the edge of the card.
        .padding(.trailing, -12)
        .padding(.vertical, -4)
        .accessibilityLabel("Remove \(name)")
    }

    // MARK: Multi-point Inspection

    private var showsInspections: Bool { listedInspections.count == 1 || inspectionsOpen }

    /// "3 of 7 checked · 1 needs attention"
    private var inspectionSummary: String {
        let states = listedInspections.map { inspectionStates[$0.id] ?? .notChecked }
        let checked = states.filter { $0 != .notChecked }.count
        let attention = states.filter { $0 == .needsAttention }.count
        if checked == states.count && attention == 0 { return "\(checked) of \(checked) checked · All good" }
        return "\(checked) of \(states.count) checked" + (attention == 0 ? "" : " · \(attention) need\(attention == 1 ? "s" : "") attention")
    }

    private var inspectionSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            if listedInspections.count > 1 {
                Button {
                    focusedField = nil
                    withAnimation(Self.resizeAnimation) { inspectionsOpen = !showsInspections }
                } label: {
                    HStack(spacing: 10) {
                        Image("logbook-icon-checklist")
                            .frame(width: 22)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Multi-point inspection")
                                .font(.quicksand(.bold, size: 15))
                                .foregroundStyle(ServicePlanPalette.textPrimary)
                            Text(inspectionSummary)
                                .font(.quicksand(.semibold, size: 13))
                                .foregroundStyle(LogSheetStyle.green)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(showsInspections ? "logbook-icon-up" : "logbook-icon-down")
                            .padding(.trailing, 3)
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(ServicePlanPalette.teal)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 62)
                    .background(LogSheetStyle.inspectionFill, in: RoundedRectangle(cornerRadius: 14))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(showsInspections ? "Hides the list" : "Shows the list")
                .id(Self.inspectionsID)
            }

            if showsInspections {
                VStack(alignment: .leading, spacing: 13) {
                    ForEach(listedInspections) { item in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.name)
                                .font(.quicksand(.bold, size: 14))
                                .foregroundStyle(ServicePlanPalette.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                            if let note = item.note { ServiceItemNote(text: note) }
                            inspectionChoices(for: item)
                        }
                    }
                }
                .padding(.bottom, 6)
                .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    private func inspectionChoices(for item: ServicePlanItem) -> some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: 6) {
                ForEach(InspectionState.allCases, id: \.choiceTitle) { inspectionChoice($0, for: item) }
            }
        } else {
            // The design's widths, scaled so all three fit on narrower phones.
            GeometryReader { proxy in
                let unit = proxy.size.width / 346
                HStack(spacing: 0) {
                    inspectionChoice(.notChecked, for: item).frame(width: 111 * unit)
                    inspectionChoice(.allGood, for: item).frame(width: 96 * unit)
                    inspectionChoice(.needsAttention, for: item).frame(width: 139 * unit)
                }
            }
            .frame(height: 34)
            .background(LogSheetStyle.itemFill, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func inspectionChoice(_ option: InspectionState, for item: ServicePlanItem) -> some View {
        let selected = (inspectionStates[item.id] ?? .notChecked) == option
        let fill: Color = switch option {
        case .notChecked: ServicePlanPalette.textPrimary
        case .allGood: LogSheetStyle.green
        case .needsAttention: LogSheetStyle.attention
        }
        return Button {
            inspectionStates[item.id] = option
        } label: {
            Text(option.choiceTitle)
                .font(.quicksand(selected ? .bold : .medium, size: 12))
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(selected ? .white : LogSheetStyle.label)
                .frame(maxWidth: .infinity)
                .frame(minHeight: typeSize.isAccessibilitySize ? 48 : 34)
                .background(selected ? fill : .clear, in: RoundedRectangle(cornerRadius: 10))
                // Taller tap area than the 34pt control, without moving anything.
                .padding(.vertical, 5)
                .contentShape(Rectangle())
                .padding(.vertical, -5)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.name), \(option.choiceTitle)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Only If Needed

    private func conditionalCard(_ item: ServicePlanItem) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.fromGuide ? "If it applies · \(item.action.kind)" : "Only if needed")
                    .font(.quicksand(.semibold, size: 12))
                    .foregroundStyle(LogSheetStyle.label)
                Text(item.name)
                    .font(.quicksand(.semibold, size: 15))
                    .foregroundStyle(ServicePlanPalette.textPrimary)
                if let note = item.note {
                    Text(note)
                        .font(.quicksand(.medium, size: 13))
                        .foregroundStyle(LogSheetStyle.label)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                withAnimation(Self.resizeAnimation) { _ = addedConditionalIDs.insert(item.id) }
            } label: {
                Text("Add")
                    .font(.quicksand(.bold, size: 14))
                    .foregroundStyle(LogSheetStyle.green)
                    .frame(width: 60, height: 36)
                    .background(LogSheetStyle.greenFill, in: RoundedRectangle(cornerRadius: 10))
                    .frame(height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add \(item.name)")
        }
        .padding(.leading, 15)
        .padding(.trailing, 20)
        .padding(.vertical, 14)
        .outlined(radius: 14)
    }

    // MARK: - Add Another Item

    private var canAddItem: Bool {
        !newItemDraft.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var addAnotherItem: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(Self.resizeAnimation) { showAddItem.toggle() }
                // Opening the row puts the cursor straight in the name field.
                focusedField = showAddItem ? .newItem : nil
            } label: {
                HStack(spacing: 10) {
                    Image(showAddItem ? "logservice-icon-cancel" : "logservice-icon-plus")
                        .frame(width: 14, height: 14)
                    Text("Add another item")
                        .font(.quicksand(.bold, size: 15))
                }
                .foregroundStyle(LogSheetStyle.green)
                .padding(.horizontal, 5)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(showAddItem ? "Cancel adding an item" : "Add another item")

            if showAddItem {
                HStack(spacing: 10) {
                    TextField(
                        "",
                        text: $newItemDraft,
                        prompt: Text("Service item name")
                            .font(.quicksand(.regular, size: 15))
                            .foregroundStyle(LogSheetStyle.label)
                    )
                    .font(.quicksand(.medium, size: 15))
                    .foregroundStyle(ServicePlanPalette.textPrimary)
                    .focused($focusedField, equals: .newItem)
                    .submitLabel(.done)
                    .onSubmit { addCustomItem() }
                    .accessibilityLabel("Service item name")
                    .outlinedInput(radius: 12, active: focusedField == .newItem)

                    Button {
                        addCustomItem()
                    } label: {
                        Text("Add")
                            .font(.quicksand(.semibold, size: 15))
                            .foregroundStyle(canAddItem ? LogSheetStyle.green : LogSheetStyle.label)
                            .frame(width: 72, height: 43)
                            .background(
                                canAddItem ? LogSheetStyle.greenFill : LogSheetStyle.itemFill,
                                in: RoundedRectangle(cornerRadius: 12)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ScaleButtonStyle())
                    .disabled(!canAddItem)
                }
                .id(LogSheetField.newItem)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func addCustomItem() {
        let trimmed = newItemDraft.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !customItems.contains(trimmed) else { return }
        withAnimation(Self.resizeAnimation) {
            customItems.append(trimmed)
            showAddItem = false
        }
        newItemDraft = ""
        focusedField = nil
    }

    // MARK: - Keyboard Done Bar

    private var keyboardDoneBar: some View {
        HStack {
            Spacer()
            Button("Done") { focusedField = nil }
                .font(.quicksand(.semibold, size: 16))
                .foregroundStyle(ServicePlanPalette.textPrimary)
                .padding(.horizontal, 20)
                .frame(height: 44)
                .contentShape(Rectangle())
                .buttonStyle(.plain)
        }
        .background(.white)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(ServicePlanPalette.borderLight)
                .frame(height: 0.75)
        }
    }

    // MARK: - Field Helpers

    /// A label above its input. With `focusing`, a tap anywhere in the column
    /// (label, unit, box) focuses that field, not just the text line.
    private func labeledField<Content: View>(
        _ label: String,
        focusing field: LogSheetField? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.quicksand(.semibold, size: 13))
                .foregroundStyle(LogSheetStyle.label)
                .accessibilityHidden(true)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            if let field { focusedField = field }
        }
    }

    private func removeConfirmationPopup(_ removal: PendingServiceItemRemoval) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Remove Item?")
                .font(.quicksand(.semibold, size: 18))
                .foregroundStyle(ServicePlanPalette.textPrimary)
                .lineLimit(1)
                .frame(width: 314.11, height: 28, alignment: .leading)
                .padding(.bottom, 14)

            Text("Are you sure you want to remove \"\(removal.name)\" from your service?")
                .font(.quicksand(.regular, size: 14))
                .foregroundStyle(ServicePlanPalette.textSecondary)
                .lineSpacing(0)
                .frame(width: 314.11, alignment: .leading)
                .frame(minHeight: 40, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 24)

            HStack(alignment: .top, spacing: 12) {
                Button {
                    pendingRemoval = nil
                } label: {
                    Text("Cancel")
                        .font(.quicksand(.semibold, size: 14))
                        .foregroundStyle(ServicePlanPalette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42.99)
                        .overlay {
                            RoundedRectangle(cornerRadius: 14)
                                .inset(by: 0.75)
                                .stroke(Color.theme.borderStrong, lineWidth: 0.75)
                        }
                }
                .buttonStyle(.plain)

                Button {
                    confirmRemoval(removal)
                } label: {
                    Text("Remove")
                        .font(.quicksand(.semibold, size: 14))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42.99)
                        .background(Color.theme.danger)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }
            .frame(width: 314.11, height: 42.99)
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .padding(.bottom, 24)
        .frame(width: 362.11, alignment: .topLeading)
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.25), radius: 50, x: 0, y: 25)
    }

    private func confirmRemoval(_ removal: PendingServiceItemRemoval) {
        withAnimation(Self.resizeAnimation) {
            switch removal.source {
            case .milestone(let id):
                // Removing an "if needed" item just puts it back on offer.
                if addedConditionalIDs.remove(id) == nil { removedItemIDs.insert(id) }
            case .custom(let name):
                customItems.removeAll { $0 == name }
                itemCostTexts[customCostKey(name)] = nil
            }
        }
        pendingRemoval = nil
    }

    // MARK: - Costs

    private func costKey(for item: ServicePlanItem) -> String { "item-\(item.id.uuidString)" }
    private func customCostKey(_ name: String) -> String { "custom-\(name)" }

    /// Keys of every item still in the sheet; removed items drop out of the total.
    private var visibleCostKeys: [String] {
        visibleServices.map(costKey(for:)) + customItems.map(customCostKey)
    }

    private var totalCost: Double {
        visibleCostKeys.reduce(0) { sum, key in
            sum + (itemCostTexts[key].flatMap(parsedCostInput) ?? 0)
        }
    }

    private var firstCostField: LogSheetField? {
        visibleCostKeys.first.map(LogSheetField.itemCost)
    }

    private func formattedAmount(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(2)))
    }

    // MARK: - Save Action

    /// Saves one log per service item, each with the cost the user entered,
    /// so the Cost section lists them as separate lines under one visit
    /// (same day and shop) whose total is their sum.
    private func save() {
        guard let serviceMileage = parsedServiceMileage else { return }
        let trimmedShop = shop.trimmingCharacters(in: .whitespaces)

        // Store the receipt first: if that fails, stay open so nothing is lost.
        var receiptId: UUID?
        if let receipt {
            receiptId = appState.addDocument(
                vehicleId: vehicle.id, title: trimmedShop.isEmpty ? visitName : trimmedShop,
                category: .receipts, kind: receipt.kind, data: receipt.data, serviceDate: selectedDate
            )?.id
            if receiptId == nil {
                receiptError = "There may not be enough free space on this phone. Remove the receipt to save without it."
                return
            }
        }

        func log(_ name: String, cost: Double, category: ServiceCategory, notes: String? = nil) -> ServiceLog {
            ServiceLog(
                id: UUID(),
                vehicleId: vehicle.id,
                name: name,
                date: selectedDate,
                mileage: serviceMileage,
                cost: cost,
                shop: trimmedShop.isEmpty ? nil : trimmedShop,
                notes: notes,
                category: category,
                receiptDocumentId: receiptId,
                // Titled visits are for a service with no scheduled mileage.
                scheduledMileage: title == nil ? milestone.mileage : nil
            )
        }

        func cost(_ key: String) -> Double { itemCostTexts[key].flatMap(parsedCostInput) ?? 0 }
        func category(for item: ServicePlanItem) -> ServiceCategory {
            ServiceCategory.fromPlanCategory(item.category) ?? .inferred(from: item.name)
        }

        var logs: [ServiceLog] = visibleServices.map { item in
            log(item.name, cost: cost(costKey(for: item)), category: category(for: item))
        }
        logs += visibleInspections.map { item in
            // Keep the inspection result with the line, e.g. "Checked — all good".
            let result = (inspectionStates[item.id] ?? .notChecked).label
            return log(item.name, cost: 0, category: category(for: item), notes: result)
        }
        logs += customItems.map { name in
            log(name, cost: cost(customCostKey(name)), category: .inferred(from: name))
        }

        // Every item was removed: still record the visit itself.
        if logs.isEmpty {
            logs = [log(visitName, cost: 0, category: .general)]
        }

        onSave(logs, completedItemNames)
        AnalyticsService.shared.track(.serviceLogged(source: "service_plan", serviceCount: logs.count, hasReceipt: receiptId != nil))
        dismiss()
    }

    private var completedItemNames: [String] {
        visibleServices.map(\.name) + visibleInspections.map(\.name) + customItems
    }

    /// Work done on this visit, including "if needed" work the owner added.
    private var visibleServices: [ServicePlanItem] {
        milestone.services.filter { !removedItemIDs.contains($0.id) }
            + milestone.possibleServices.filter { addedConditionalIDs.contains($0.id) }
    }

    private var openConditionals: [ServicePlanItem] {
        milestone.possibleServices.filter { !addedConditionalIDs.contains($0.id) }
    }

    private var listedInspections: [ServicePlanItem] { milestone.inspections + milestone.possibleInspections }

    /// Logged with their result. One that may not apply to this car counts only once it's been checked.
    private var visibleInspections: [ServicePlanItem] {
        milestone.inspections + milestone.possibleInspections.filter { (inspectionStates[$0.id] ?? .notChecked) != .notChecked }
    }

    private var parsedServiceMileage: Int? {
        let digits = serviceMileageText.filter { $0.isNumber }
        guard !digits.isEmpty else { return nil }
        return Int(digits)
    }

    /// The shop is the title of the visit's receipt.
    private var canSave: Bool {
        parsedServiceMileage != nil && !shop.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

/// Steps the sheet's height through an animation. On its own, changing a
/// `.height` detent snaps the sheet to the new size in one frame.
private struct AnimatedSheetHeight: ViewModifier, Animatable {
    var height: CGFloat

    var animatableData: CGFloat {
        get { height }
        set { height = newValue }
    }

    func body(content: Content) -> some View {
        content.presentationDetents([height > 0 ? .height(height) : .large])
    }
}

private extension View {
    /// A white box with a rounded outline, darker while it's being edited.
    func outlined(radius: CGFloat, active: Bool = false) -> some View {
        background(.white, in: RoundedRectangle(cornerRadius: radius))
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(
                        active ? ServicePlanPalette.textPrimary : LogSheetStyle.outline,
                        lineWidth: active ? 1.7 : 1
                    )
            }
    }

    /// The 43pt outlined box around the date, mileage, shop and item name.
    func outlinedInput(radius: CGFloat = 12, active: Bool = false) -> some View {
        padding(.horizontal, 13)
            .frame(maxWidth: .infinity, minHeight: 43, alignment: .leading)
            .outlined(radius: radius, active: active)
            .contentShape(Rectangle())
    }
}

// MARK: - Preview

#Preview("Log Milestone Sheet") {
    let vehicle = Vehicle(
        id: UUID(),
        year: 2024,
        make: "Audi",
        model: "A4",
        trim: "Premium",
        mileage: 32_500,
        color: "Glacier White",
        vin: nil,
        healthScore: 88,
        lastService: nil,
        nextService: nil,
        maintenanceCurrent: 0,
        maintenanceTotal: 0,
        usage: [],
        conditions: []
    )
    let milestone = ServicePlanBuilder.build(
        items: ServicePlanBuilder.demoItems,
        currentMileage: 32_500
    ).upcomingMilestones.first!
    return Color.gray.sheet(isPresented: .constant(true)) {
        LogMilestoneSheet(milestone: milestone, vehicle: vehicle)
    }
    .environment(AppState())
}

private enum LogSheetField: Hashable {
    case mileage, shop, newItem
    case itemCost(String)
}
