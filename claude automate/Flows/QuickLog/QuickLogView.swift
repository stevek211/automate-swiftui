import SwiftUI
import PhotosUI

enum QuickLogStep {
    case choose, services, details
}

struct QuickLogView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var step: QuickLogStep = .choose
    @State private var selectedServices: [String] = []
    /// Services typed in with "Add another service".
    @State private var customServices: [String] = []
    @State private var newService = ""
    @State private var showAddService = false
    @State private var date = Date.now
    @State private var showDatePicker = false
    @State private var mileageText = ""
    /// Cost typed for each selected service, keyed by service name.
    @State private var serviceCostTexts: [String: String] = [:]
    /// How each inspection turned out. None means "Not sure".
    @State private var inspectionResults: [String: InspectionState] = [:]
    @State private var shop = ""
    /// Photo or PDF of the receipt. Only stored once the user saves.
    @State private var receipt: PendingDocument?
    @State private var showReceiptSources = false
    @State private var showPhotoPicker = false
    @State private var showFileImporter = false
    @State private var showCamera = false
    @State private var photoItem: PhotosPickerItem?
    @State private var receiptError: String?
    @State private var showSaveFailed = false
    /// The receipt being scanned.
    @State private var scan: PendingDocument?
    /// The finished service, shown as its receipt.
    @State private var saved: ServiceReceipt?
    /// Measured, so the first step's short sheet hugs its content at any text size.
    @State private var chooseHeight: CGFloat = 340
    @State private var showDiscardConfirm = false
    /// The text field being edited, if any. While set, the bottom bar is hidden so it can't cover the field.
    @FocusState private var focusedField: QuickLogField?

    var vehicle: Vehicle? { appState.selectedVehicle }

    var body: some View {
        ZStack(alignment: .top) {
            if let saved, let vehicle {
                SavedReceiptView(receipt: saved, vehicle: vehicle, onDone: { dismiss() })
            } else if step == .choose {
                ScrollView {
                    LogServiceMethodSheet(
                        onClose: { dismiss() },
                        onManual: startEntry,
                        onReceipt: { scan = $0 }
                    )
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { chooseHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
            } else {
                entryFlow
            }
        }
        .onAppear {
            mileageText = vehicle.map { $0.mileage > 0 ? $0.mileage.formatted() : "" } ?? ""
        }
        #if DEBUG
        .task {
            let args = ProcessInfo.processInfo.arguments
            guard let index = args.firstIndex(of: "-scanReceipt"), index + 1 < args.count else { return }
            try? await Task.sleep(for: .seconds(1)) // let this sheet finish opening
            // Several photos of one visit are separated by commas.
            let paths = args[index + 1].split(separator: ",").map(String.init)
            scan = paths.count > 1
                ? PendingDocument(pages: paths.compactMap(UIImage.init(contentsOfFile:)), category: .receipts)
                : try? PendingDocument(fileURL: URL(filePath: paths[0]), category: .receipts)
        }
        #endif
        .presentationDetents(step == .choose ? [.height(chooseHeight)] : [.large])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(step == .choose ? 30 : 38)
        .presentationBackground(Color.agBackground)
        .tracksScreen("Log Service")
        .fullScreenCover(item: $scan) { document in
            if let vehicle {
                ReceiptScanFlow(
                    document: document,
                    vehicle: vehicle,
                    onCancel: { scan = nil },
                    onManual: {
                        receipt = document
                        startEntry()
                        scan = nil
                    },
                    onClose: { dismiss() }
                )
            }
        }
    }

    private func startEntry() {
        withAnimation(.spring(duration: 0.25)) { step = .services }
    }

    // MARK: - Manual Entry (Figma: Manual · Choose services, enter details and save, nodes 323:1394 and 323:3769)

    private var entryFlow: some View {
        NavigationStack {
            VStack(spacing: 0) {
                entryHeader

                ScrollViewReader { proxy in
                    ScrollView {
                        Group {
                            if step == .details { detailsView } else { servicesView }
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 6)
                        .padding(.bottom, 18)
                        // Tapping empty space closes the keyboard. The gesture is on the background
                        // because on the form it swallows taps meant for the calendar.
                        .background {
                            Color.agBackground
                                .contentShape(Rectangle())
                                .onTapGesture { focusedField = nil }
                        }
                    }
                    .id(step) // each step starts at the top
                    .scrollBounceBehavior(.basedOnSize)
                    // Bring the field being edited above the keyboard once it has opened.
                    .onChange(of: focusedField) { oldField, field in
                        // "89" becomes "89.00" once the cost is left.
                        if case .serviceCost(let service) = oldField, let cost = serviceCostTexts[service].flatMap(parsedCostInput) {
                            serviceCostTexts[service] = cost.formatted(.number.precision(.fractionLength(2)))
                        }
                        guard let field else { return }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(field) }
                        }
                    }
                }

                // Hidden while typing so the keyboard doesn't push it over the field.
                if focusedField == nil {
                    if step == .details { saveBar } else { continueBar }
                }
            }
            .background(Color.agBackground)
            .navigationBarHidden(true)
            .swipeBack(isEnabled: true, action: goBack)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                // Number pads have no return key, so give them a way to close the keyboard.
                ToolbarItemGroup(placement: .keyboard) {
                    if focusedField?.isNumberPad == true {
                        Spacer()
                        Button("Done") { focusedField = nil }
                            .font(.quicksandScaled(.semibold, size: 16))
                    }
                }
            }
        }
        .confirmationDialog("Discard changes?", isPresented: $showDiscardConfirm) {
            Button("Discard", role: .destructive) { dismiss() }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text("Your service log hasn't been saved yet.")
        }
    }

    private var entryHeader: some View {
        VStack(spacing: 3) {
            Text("Log service")
                .font(.quicksandScaled(.bold, size: 17))
                .foregroundStyle(ScanStyle.ink)
                .accessibilityAddTraits(.isHeader)
            Text(step == .details ? "Step 2 of 2" : "Step 1 of 2")
                .font(.quicksandScaled(.semibold, size: 12))
                .foregroundStyle(ScanStyle.muted)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .overlay(alignment: .leading) { BackButton(action: goBack) }
        .overlay(alignment: .trailing) {
            Button { showDiscardConfirm = true } label: {
                Image(icon: "xmark")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(ScanStyle.muted)
                    .frame(width: 36, height: 36)
                    .background(Color.theme.surfaceAlt, in: Circle())
                    .contentShape(Rectangle().inset(by: -4))
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, 16)
        .padding(.top, 20)
        .padding(.bottom, 12)
    }

    private func stepTitle(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.quicksandScaled(.bold, size: 22))
                .foregroundStyle(ScanStyle.ink)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(.quicksandScaled(.medium, size: 15))
                .foregroundStyle(ScanStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// One step back in the flow. Shared by the Back button and swipe-back.
    private func goBack() {
        focusedField = nil
        withAnimation(.spring(duration: 0.25)) { step = step == .details ? .services : .choose }
    }

    // MARK: - Step 1: What was done?

    private var servicesView: some View {
        VStack(alignment: .leading, spacing: 11) {
            stepTitle("What was done?", "Select all services for your \(vehicle?.displayName ?? "car").")

            if receipt != nil {
                Label("Receipt added. It’ll be saved with this service.", icon: "checkmark.circle")
                    .font(.quicksandScaled(.semibold, size: 13))
                    .foregroundStyle(ScanStyle.green)
            }

            VStack(alignment: .leading, spacing: 11) {
                ForEach(VehicleDatabase.serviceGroups, id: \.title) { group in
                    let isLast = group.title == VehicleDatabase.serviceGroups.last?.title
                    serviceGroup(group.title, group.services + (isLast ? customServices : []))
                }
            }
            .padding(.top, 20)

            Button {
                newService = ""
                showAddService = true
            } label: {
                HStack(spacing: 10) {
                    Image(icon: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 15)
                    Text("Add another service")
                        .font(.quicksandScaled(.bold, size: 15))
                }
                .foregroundStyle(ScanStyle.green)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                .outlinedBox(radius: 13)
            }
            .buttonStyle(ScaleButtonStyle())
            .padding(.top, 4)
            .alert("Add a service", isPresented: $showAddService) {
                TextField("Service", text: $newService)
                Button("Cancel", role: .cancel) {}
                Button("Add", action: addCustomService)
            }
        }
    }

    private func serviceGroup(_ title: String, _ services: [String]) -> some View {
        let columns = typeSize.isAccessibilitySize ? 1 : 2
        return VStack(alignment: .leading, spacing: 11) {
            Text(title)
                .font(.quicksandScaled(.bold, size: 16))
                .foregroundStyle(ScanStyle.ink)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 7) {
                ForEach(Array(stride(from: 0, to: services.count, by: columns)), id: \.self) { start in
                    HStack(spacing: 10) {
                        ForEach(services[start..<min(start + columns, services.count)], id: \.self) { serviceCheckbox($0) }
                        if services.count - start < columns { Color.clear }
                    }
                    // Both boxes in a row are as tall as the taller one.
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.bottom, 1)
    }

    private func serviceCheckbox(_ service: String) -> some View {
        let isSelected = selectedServices.contains(service)
        return Button {
            if isSelected { selectedServices.removeAll { $0 == service } } else { selectedServices.append(service) }
        } label: {
            HStack(spacing: 9) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected ? ScanStyle.green : .white)
                    .strokeBorder(isSelected ? ScanStyle.green : Color(hex: "B9BDBB"), lineWidth: 1)
                    .overlay {
                        if isSelected {
                            Image(icon: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(width: 19, height: 19)
                    .accessibilityHidden(true)
                Text(service)
                    .font(.quicksandScaled(isSelected ? .bold : .semibold, size: 14))
                    .foregroundStyle(isSelected ? ScanStyle.green : ScanStyle.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 12)
            .padding(.trailing, 8)
            .padding(.vertical, 6)
            .frame(minHeight: 49, maxHeight: .infinity)
            .outlinedBox(radius: 13, isSelected: isSelected)
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func addCustomService() {
        let name = newService.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let known = VehicleDatabase.serviceGroups.flatMap(\.services) + customServices
        // Typing one that's already listed just ticks it.
        let service = known.first { $0.caseInsensitiveCompare(name) == .orderedSame } ?? name
        withAnimation {
            if !known.contains(service) { customServices.append(service) }
            if !selectedServices.contains(service) { selectedServices.append(service) }
        }
    }

    private var continueBar: some View {
        let count = selectedServices.count
        return bottomBar {
            bottomButton(count == 0 ? "Continue" : "Continue · \(count) selected", isEnabled: count > 0) {
                withAnimation(.spring(duration: 0.25)) { step = .details }
            }
            .padding(.top, 19)
        }
    }

    // MARK: - Step 2: Service details

    private var detailsView: some View {
        VStack(alignment: .leading, spacing: 0) {
            stepTitle(
                "Service details",
                [vehicle?.displayName ?? "", vehicle?.trim ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
            )

            // Side by side, or stacked when the text is large.
            let dateAndMileage = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 13))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            dateAndMileage {
                field("Date") {
                    Button {
                        focusedField = nil
                        withAnimation(.easeInOut(duration: 0.25)) { showDatePicker.toggle() }
                    } label: {
                        Text(date.formatted(.dateTime.month(.abbreviated).day().year()))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fieldBox(isActive: showDatePicker)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Date, \(date.formatted(date: .long, time: .omitted))")
                }
                field("Mileage") {
                    HStack(spacing: 6) {
                        TextField("", text: $mileageText, prompt: Text("Enter miles").foregroundStyle(ScanStyle.muted))
                            .mileageCommas($mileageText)
                            .keyboardType(.numberPad)
                            .focused($focusedField, equals: .mileage)
                            .accessibilityLabel("Mileage")
                        Text("mi")
                            .font(.quicksandScaled(.bold, size: 14))
                            .foregroundStyle(ScanStyle.muted)
                    }
                    .fieldBox(isActive: focusedField == .mileage)
                    .id(QuickLogField.mileage)
                }
            }
            .padding(.top, 23)

            if showDatePicker {
                DatePicker("", selection: $date, in: ...Date.now, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .tint(ScanStyle.green)
                    .onChange(of: date) { _, _ in
                        withAnimation(.easeInOut(duration: 0.25)) { showDatePicker = false }
                    }
                    .padding(.top, 8)
            }

            // Required, so every receipt has a name. Figma has it as optional.
            field("Shop *") {
                TextField("", text: $shop, prompt: Text("e.g. Jiffy Lube").foregroundStyle(ScanStyle.muted))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    .focused($focusedField, equals: .shop)
                    .accessibilityLabel("Shop, required")
                    .fieldBox(isActive: focusedField == .shop)
                    .id(QuickLogField.shop)
            }
            .padding(.top, 13)

            HStack(alignment: .firstTextBaseline) {
                Text("Services completed")
                    .font(.quicksandScaled(.bold, size: 18))
                    .foregroundStyle(ScanStyle.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: goBack) {
                    Text("Edit")
                        .font(.quicksandScaled(.bold, size: 15))
                        .foregroundStyle(ScanStyle.green)
                        .padding(12)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(-12)
                .accessibilityLabel("Edit services")
            }
            .padding(.top, 25)

            VStack(spacing: 8) {
                ForEach(selectedServices, id: \.self) { serviceCard($0) }
            }
            .padding(.top, 14)

            receiptRow
                .padding(.top, 14)
        }
    }

    private func field(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.quicksandScaled(.semibold, size: 14))
                .foregroundStyle(ScanStyle.muted)
                .accessibilityHidden(true)
            content()
                .font(.quicksandScaled(.semibold, size: 16))
                .foregroundStyle(ScanStyle.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// One service with its cost, and how it turned out when it's an inspection.
    private func serviceCard(_ service: String) -> some View {
        let isInspection = ServiceStatus.saysInspection(service)
        return VStack(spacing: 9) {
            HStack(spacing: 4) {
                Image(ServiceCategoryIcon.asset(for: service))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(isInspection ? "Inspection" : VehicleDatabase.isReplacement(service) ? "Replacement" : "Maintenance")
                        .font(.quicksandScaled(.medium, size: 12))
                        .foregroundStyle(ScanStyle.muted)
                    Text(service)
                        .font(.quicksandScaled(.semibold, size: 15))
                        .foregroundStyle(ScanStyle.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                costField(service)
            }
            .padding(.leading, 7)
            .padding(.trailing, 11)

            if isInspection {
                resultChoices(for: service)
                    .padding(.horizontal, 10)
                .padding(.bottom, 2)
            }
        }
        .padding(.vertical, 9)
        .frame(minHeight: 56)
        .outlinedBox(radius: 15)
    }

    private func costField(_ service: String) -> some View {
        let text = Binding(
            get: { serviceCostTexts[service] ?? "" },
            set: { serviceCostTexts[service] = $0.isEmpty ? nil : $0 }
        )
        let focus = QuickLogField.serviceCost(service)
        return HStack(spacing: 4) {
            Text("$")
                .font(.quicksandScaled(.semibold, size: 14))
                .foregroundStyle(ScanStyle.muted)
            TextField("", text: text, prompt: Text("0.00").foregroundStyle(ScanStyle.ink))
                .font(.quicksandScaled(.bold, size: 15))
                .foregroundStyle(ScanStyle.ink)
                .multilineTextAlignment(.trailing)
                .keyboardType(.decimalPad)
                .monospacedDigit()
                .focused($focusedField, equals: focus)
                .costCommas(text)
        }
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .frame(width: typeSize.isAccessibilitySize ? 140 : 96)
        .frame(minHeight: 36)
        .background(Color(hex: "FAF9F6"), in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(focusedField == focus ? ScanStyle.green : ScanStyle.border, lineWidth: 1)
        }
        .contentShape(Rectangle())
        .onTapGesture { focusedField = focus }
        .id(focus)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(service) cost")
    }

    @ViewBuilder
    private func resultChoices(for service: String) -> some View {
        let notSure = resultButton("Not sure", nil, for: service)
        let allGood = resultButton("All good", .allGood, for: service)
        let needsAttention = resultButton("Needs attention", .needsAttention, for: service)
        if typeSize >= .xxLarge {
            VStack(spacing: 7) { notSure; allGood; needsAttention }
        } else {
            // The design's widths, scaled to the card so all three fit on any phone.
            GeometryReader { proxy in
                let unit = (proxy.size.width - 14) / 328
                HStack(spacing: 7) {
                    notSure.frame(width: 103 * unit)
                    allGood.frame(width: 85 * unit)
                    needsAttention.frame(width: 140 * unit)
                }
            }
            .frame(height: 36)
        }
    }

    private func resultButton(_ title: String, _ result: InspectionState?, for service: String) -> some View {
        let isSelected = inspectionResults[service] == result
        return Button { inspectionResults[service] = result } label: {
            Text(title)
                .font(.quicksandScaled(.semibold, size: 13))
                .foregroundStyle(isSelected ? ScanStyle.green : ScanStyle.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 36)
                .outlinedBox(radius: 10, isSelected: isSelected)
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityLabel("\(service), \(title)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Receipt

    /// Optional photo or PDF. Tapping it again swaps the file; the x takes it off.
    private var receiptRow: some View {
        HStack(spacing: 0) {
            Button {
                focusedField = nil
                showReceiptSources = true
            } label: {
                HStack(spacing: 15) {
                    Image("logservice-icon-receipt")
                        .foregroundStyle(receipt == nil ? ScanStyle.ink : ScanStyle.green)
                        .frame(width: 14, height: 18)
                        .accessibilityHidden(true)
                    Text(receipt.map { $0.fileName ?? $0.suggestedTitle ?? "Photo added" } ?? "Add receipt")
                        .font(.quicksandScaled(.semibold, size: 15))
                        .foregroundStyle(ScanStyle.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if receipt == nil, !typeSize.isAccessibilitySize { // no room beside large text
                        Text("Photo or PDF")
                            .font(.quicksandScaled(.medium, size: 14))
                            .foregroundStyle(ScanStyle.muted)
                            .lineLimit(1)
                    }
                }
                .padding(.leading, 15)
                .padding(.trailing, receipt == nil ? 15 : 0)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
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
                        .foregroundStyle(ScanStyle.muted)
                        .frame(width: 46, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove receipt")
            }
        }
        .outlinedBox(radius: 13)
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            Task { await attachPhoto(item) }
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.pdf, .image]) { result in
            do {
                receipt = try PendingDocument(fileURL: result.get(), category: .receipts)
            } catch {
                receiptError = error.localizedDescription
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraCapture { image in
                if let image { receipt = PendingDocument(image: image, category: .receipts) }
            }
            .ignoresSafeArea()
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

    private func attachPhoto(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            receiptError = "That photo couldn’t be loaded. Try another one."
            ErrorReporter.problem("A chosen photo couldn't be loaded", feature: .documents, details: ["from": "logging a service"])
            return
        }
        receipt = PendingDocument(image: image, category: .receipts)
    }

    // MARK: - Bottom Bars

    private var saveBar: some View {
        bottomBar {
            HStack {
                Text("Total cost")
                    .font(.quicksandScaled(.semibold, size: 16))
                Spacer()
                Text("$" + totalCost.formatted(.number.precision(.fractionLength(2))))
                    .font(.quicksandScaled(.bold, size: 20))
                    .monospacedDigit()
            }
            .foregroundStyle(ScanStyle.ink)
            .accessibilityElement(children: .combine)
            .padding(.top, 9)
            .padding(.bottom, 13)
            bottomButton("Save service", isEnabled: canSave) { saveLog() }
        }
        .alert("Couldn’t save the receipt", isPresented: $showSaveFailed) {
            Button("Cancel", role: .cancel) {}
            Button("Save Without It") { saveLog(keepsReceipt: false) }
        } message: {
            Text("There may not be enough free space on this phone.")
        }
    }

    private func bottomBar(@ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0) { content() }
            .padding(.horizontal, 20)
            .padding(.bottom, 4)
            .background(Color.white.ignoresSafeArea(edges: .bottom))
            .overlay(alignment: .top) { ScanStyle.border.frame(height: 1) }
    }

    private func bottomButton(_ title: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.quicksandScaled(.bold, size: 17))
                .foregroundStyle(isEnabled ? .white : Color(hex: "7A7F87"))
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(isEnabled ? ScanStyle.green : Color(hex: "EAEAE6"), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(ScaleButtonStyle())
        .disabled(!isEnabled)
    }

    // MARK: - Saving

    private var enteredMileage: Int? {
        Int(mileageText.filter(\.isNumber)).flatMap { $0 > 0 ? $0 : nil }
    }

    private var trimmedShop: String { shop.trimmingCharacters(in: .whitespaces) }

    private var canSave: Bool { !selectedServices.isEmpty && enteredMileage != nil && !trimmedShop.isEmpty }

    private func cost(for service: String) -> Double {
        serviceCostTexts[service].flatMap(parsedCostInput) ?? 0
    }

    /// Sum of the selected services' costs; removed services drop out.
    private var totalCost: Double { selectedServices.reduce(0) { $0 + cost(for: $1) } }

    /// Saves one log per selected service, each with its own cost, so the
    /// Cost section lists them as separate lines under one visit (same day
    /// and shop) whose total is their sum.
    private func saveLog(keepsReceipt: Bool = true) {
        guard canSave, let vehicleId = appState.selectedVehicleId, let mileage = enteredMileage else { return }
        var receiptId: UUID?
        if keepsReceipt, let receipt {
            receiptId = appState.addDocument(
                vehicleId: vehicleId, title: trimmedShop, category: .receipts,
                kind: receipt.kind, data: receipt.data, serviceDate: date
            )?.id
            if receiptId == nil {
                showSaveFailed = true
                return
            }
        }
        let logs = selectedServices.map { service in
            ServiceLog(
                id: UUID(),
                vehicleId: vehicleId,
                name: service,
                date: date,
                mileage: mileage,
                cost: cost(for: service),
                shop: trimmedShop,
                notes: ServiceStatus.saysInspection(service) ? inspectionResults[service]?.label : nil,
                category: .inferred(from: service),
                receiptDocumentId: receiptId
            )
        }
        appState.addVisit(logs, how: .manual)
        withAnimation(.easeInOut(duration: 0.25)) { saved = ServiceReceipt(services: logs) }
    }
}

private extension View {
    /// White box with a thin outline, or green when it's picked.
    func outlinedBox(radius: CGFloat, isSelected: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        return background(isSelected ? Color(hex: "E3F1EB") : .white, in: shape)
            .overlay(shape.strokeBorder(isSelected ? ScanStyle.green : ScanStyle.border, lineWidth: 1))
            .contentShape(shape)
    }

    func fieldBox(isActive: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 13)
        return padding(.horizontal, 14)
            .frame(minHeight: 46)
            .background(.white, in: shape)
            .overlay(shape.strokeBorder(isActive ? ScanStyle.green : ScanStyle.border, lineWidth: 1))
            .contentShape(shape)
    }
}

#Preview {
    QuickLogView()
        .environment(AppState())
}

private enum QuickLogField: Hashable {
    case shop, mileage
    case serviceCost(String)

    /// Number and decimal pads have no return key and need a Done button.
    var isNumberPad: Bool {
        switch self {
        case .mileage, .serviceCost: return true
        case .shop: return false
        }
    }
}
