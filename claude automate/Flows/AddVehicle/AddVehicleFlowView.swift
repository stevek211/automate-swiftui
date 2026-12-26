import SwiftUI
import UIKit
import Supabase

struct AddVehicleFlowView: View {
    @Environment(AppState.self) private var appState
    @Environment(AuthState.self) private var authState
    @Environment(\.dismiss) private var dismiss

    // Entry-point config
    var allowDismiss: Bool = true
    var title: String = "Add Vehicle"
    var primaryCTA: String = "Add Vehicle"
    var onComplete: (() -> Void)? = nil

    // Vehicle fields
    @State private var vinInput = ""
    @State private var yearInput = ""
    @State private var selectedMake = ""
    @State private var selectedModel = ""
    @State private var selectedTrim = ""
    @State private var selectedBodyStyle = ""
    @State private var selectedColor = ""
    @State private var mileageInput = ""
    @State private var lookupManager = VehicleLookupManager()

    @State private var selectedAnnualMileage = ""

    private enum Field: Hashable { case vin, mileage }
    @FocusState private var focus: Field?

    private enum CarList: String, Identifiable {
        case make = "Make", model = "Model"
        var id: String { rawValue }
    }
    @State private var openList: CarList?

    // Sheet state
    @State private var showDiscardConfirm = false
    @State private var addedVehicle: Vehicle? = nil

    private var mileageValue: Int {
        Int(mileageInput.replacingOccurrences(of: ",", with: "")) ?? 0
    }

    /// The chosen year, if it's one we cover (a VIN can give one we don't).
    private var selectedYear: Int? {
        Int(yearInput).flatMap { VehicleDatabase.years.contains($0) ? $0 : nil }
    }

    private var canSubmit: Bool {
        selectedYear != nil &&
        !selectedMake.isEmpty &&
        !selectedModel.isEmpty &&
        mileageValue > 0 &&
        !selectedAnnualMileage.isEmpty
    }

    var body: some View {
        if let vehicle = addedVehicle {
            PostVehicleServiceSetupFlow(vehicle: vehicle) {
                if let onComplete { onComplete() } else { dismiss() }
            }
            .transition(.move(edge: .trailing))
        } else {
            formBody
                .keyboardDoneBar { focus = nil }
        }
    }

    private var formBody: some View {
        VStack(spacing: 0) {
            header
            Divider().background(Color.agBorder)
            ScrollView {
                VStack(spacing: 16) {
                    sectionDivider("Car Details")
                    vinField
                    yearField
                    makeField
                    modelField
                    // Bottom-aligned: required labels are a little taller than optional ones.
                    HStack(alignment: .bottom, spacing: 12) {
                        mileageField
                        trimPickerField
                    }
                    HStack(alignment: .bottom, spacing: 12) {
                        bodyStylePickerField
                        colorPickerField
                    }
                    sectionDivider("Mileage")
                    annualMilesOptions
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
            bottomCTA
                .hiddenWhileKeyboardShown()
        }
        .background(Color.agBackground)
        .sheet(item: $openList) { list in
            SearchPickerSheet(
                title: list.rawValue,
                options: { list == .make ? makeOptions : modelOptions },
                isLoading: { list == .make ? lookupManager.isLoadingMakes : lookupManager.isLoadingModels },
                selected: list == .make ? selectedMake : selectedModel
            ) { name in
                if list == .make { chooseMake(name) } else { chooseModel(name) }
            }
        }
        .interactiveDismissDisabled(!allowDismiss || addedVehicle != nil)
        .confirmationDialog("Discard vehicle?", isPresented: $showDiscardConfirm) {
            Button("Discard", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text("Your progress won't be saved.")
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            Text(title)
                .font(.quicksand(.semibold, size: 18))
                .foregroundStyle(Color.agForeground)
            Spacer()
            if allowDismiss {
                Button {
                    if hasAnyInput { showDiscardConfirm = true } else { dismiss() }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.agMutedForeground)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .background(Color.agBackground)
    }

    private var hasAnyInput: Bool {
        !yearInput.isEmpty || !selectedMake.isEmpty || !selectedModel.isEmpty ||
        !mileageInput.isEmpty || !vinInput.isEmpty
    }

    // MARK: - VIN

    private var vinField: some View {
        VStack(alignment: .leading, spacing: 4) {
            fieldLabel("VIN", required: false)
            HStack(spacing: 8) {
                // Standard TextField so the system edit menu (Copy / Paste), Cmd+V and
                // simulator pasteboard sync all work. Pasted text is cleaned below:
                // spaces/dashes dropped, uppercased, capped at 17.
                TextField("17-character VIN (optional)", text: $vinInput)
                    .font(.quicksand(.regular, size: 14))
                    .foregroundStyle(Color.agForeground)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .submitLabel(.done)
                    .focused($focus, equals: .vin)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onChange(of: vinInput) { oldValue, newValue in
                        let capped = sanitizedVIN(newValue)
                        if capped != vinInput { vinInput = capped }
                        if capped.count == 17, sanitizedVIN(oldValue) != capped {
                            Task { await decodeVIN() }
                        }
                    }
                if lookupManager.isDecodingVIN {
                    ProgressView().frame(width: 16, height: 16)
                }
                #if DEBUG
                // Testing aid only — not shipped. In release builds users paste through
                // the standard iOS edit menu (long-press → Paste) on the TextField above.
                if !lookupManager.isDecodingVIN && vinInput.isEmpty {
                    PasteButton(payloadType: String.self) { strings in
                        guard let pasted = strings.first else { return }
                        Task { @MainActor in setVINInput(pasted) }
                    }
                    .labelStyle(.titleOnly)
                    .buttonBorderShape(.capsule)
                    .controlSize(.mini)
                    .tint(Color.agPrimary)
                }
                #endif
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(height: 41)
            .background(Color.agCard)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Color.agBorder, lineWidth: 1)
            )

            if let error = lookupManager.vinError, !vinInput.isEmpty {
                Text(error)
                    .font(.quicksandScaled(.regular, size: 11))
                    .foregroundStyle(Color.agMutedForeground)
            }
        }
    }

    // MARK: - Year / Make / Model

    private var yearField: some View {
        VStack(alignment: .leading, spacing: 4) {
            fieldLabel("Year", required: true)
            Menu {
                ForEach(VehicleDatabase.years, id: \.self) { year in
                    Button(String(year)) { chooseYear(year) }
                }
            } label: {
                menuLabel(yearInput.isEmpty ? nil : yearInput, placeholder: "e.g. 2012", disabled: false)
            }
            .menuOrder(.fixed) // newest first, even if the menu opens upward
            .accessibilityLabel("Year")
            .accessibilityValue(yearInput.isEmpty ? "e.g. 2012" : yearInput)
            if !yearInput.isEmpty, selectedYear == nil,
               let first = VehicleDatabase.years.min(), let last = VehicleDatabase.years.max() {
                Text(verbatim: "Choose a year from \(first) to \(last)")
                    .font(.quicksandScaled(.regular, size: 11))
                    .foregroundStyle(Color.agMutedForeground)
            }
        }
    }

    private var makeField: some View {
        listField(.make, value: selectedMake, placeholder: "e.g. Honda", disabled: false)
    }

    private var modelField: some View {
        listField(.model, value: selectedModel, placeholder: "e.g. Civic", disabled: selectedMake.isEmpty)
    }

    /// Looks like the menus, but opens a searchable list.
    private func listField(_ list: CarList, value: String, placeholder: String, disabled: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            fieldLabel(list.rawValue, required: true)
            Button {
                focus = nil
                openList = list
            } label: {
                menuLabel(value.isEmpty ? nil : value, placeholder: placeholder, disabled: disabled)
            }
            .buttonStyle(.plain)
            .disabled(disabled)
            .accessibilityLabel(list.rawValue)
            .accessibilityValue(value.isEmpty ? placeholder : value)
        }
    }

    private var makeOptions: [String] {
        lookupManager.makes.isEmpty ? VehicleDatabase.makes : lookupManager.makes
    }

    private var modelOptions: [String] {
        lookupManager.models.isEmpty ? (VehicleDatabase.models[selectedMake] ?? []) : lookupManager.models
    }

    // Picking goes through these, not onChange, so a VIN lookup can fill every field at once
    // without clearing the ones that follow.
    private func chooseYear(_ year: Int) {
        guard String(year) != yearInput else { return }
        yearInput = String(year)
        selectedTrim = ""
        clearFactoryColors()
        lookupManager.makes = []; lookupManager.models = []; lookupManager.trims = []
        Task { await lookupManager.loadMakes(year: year) }
        loadModels()
        loadTrims()
        loadColors()
    }

    private func chooseMake(_ name: String) {
        guard name != selectedMake else { return }
        selectedMake = name
        selectedModel = ""; selectedTrim = ""
        clearFactoryColors()
        lookupManager.models = []; lookupManager.trims = []
        loadModels()
    }

    private func chooseModel(_ name: String) {
        guard name != selectedModel else { return }
        selectedModel = name
        selectedTrim = ""
        clearFactoryColors()
        lookupManager.trims = []
        loadTrims()
        loadColors()
    }

    private func loadModels() {
        guard let year = selectedYear, !selectedMake.isEmpty else { return }
        let make = selectedMake
        Task { await lookupManager.loadModels(make: make, year: year) }
    }

    private func loadTrims() {
        guard let year = selectedYear, !selectedMake.isEmpty, !selectedModel.isEmpty else { return }
        let make = selectedMake, model = selectedModel
        Task { await lookupManager.loadTrims(make: make, model: model, year: year) }
    }

    private func loadColors() {
        guard let year = selectedYear, !selectedMake.isEmpty, !selectedModel.isEmpty else { return }
        let make = selectedMake, model = selectedModel
        Task { await lookupManager.loadColors(make: make, model: model, year: year) }
    }

    /// The car changed, so its factory colors no longer apply. A basic color ("Black") still does.
    private func clearFactoryColors() {
        lookupManager.clearColors()
        if !VehicleDatabase.colorOptions.contains(selectedColor) { selectedColor = "" }
    }

    /// The colors sold on the chosen trim, or all of the car's colors if we can't tell.
    private var factoryColors: [FactoryColor] {
        let forTrim = lookupManager.colors.filter { $0.trims.contains(selectedTrim) }
        return forTrim.isEmpty ? lookupManager.colors : forTrim
    }

    /// The white rounded box around a typed field.
    private func inputBox(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .font(.quicksand(.regular, size: 14))
            .foregroundStyle(Color.agForeground)
            .padding(.horizontal, 12)
            .frame(height: 41)
            .background(Color.agCard)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Color.agBorder, lineWidth: 1)
            )
    }

    // MARK: - Trim / Body Style / Color menus

    private var trimPickerField: some View {
        VStack(alignment: .leading, spacing: 4) {
            fieldLabel("Trim", required: false)
            let disabled = selectedModel.isEmpty
            let trims = lookupManager.trims.isEmpty
                ? VehicleDatabase.trimsFor(make: selectedMake, model: selectedModel)
                : lookupManager.trims
            Menu {
                if lookupManager.isLoadingTrims {
                    Label("Loading…", systemImage: "clock").disabled(true)
                } else {
                    Button("Skip") { selectedTrim = "" }
                    ForEach(trims, id: \.self) { trim in
                        Button(trim) { selectedTrim = trim }
                    }
                }
            } label: {
                menuLabel(selectedTrim.isEmpty ? nil : selectedTrim, disabled: disabled)
            }
            .disabled(disabled)
        }
    }

    private var bodyStylePickerField: some View {
        VStack(alignment: .leading, spacing: 4) {
            fieldLabel("Body Style", required: false)
            Menu {
                Button("Skip") { selectedBodyStyle = "" }
                ForEach(Vehicle.bodyStyleOptions, id: \.self) { style in
                    Button(style) { selectedBodyStyle = style }
                }
            } label: {
                menuLabel(selectedBodyStyle.isEmpty ? nil : selectedBodyStyle, disabled: false)
            }
        }
    }

    private var colorPickerField: some View {
        VStack(alignment: .leading, spacing: 4) {
            fieldLabel("Color", required: false)
            Menu {
                Button("Skip") { selectedColor = "" }
                if factoryColors.isEmpty {
                    ForEach(VehicleDatabase.colorOptions, id: \.self) { color in
                        Button(color) { selectedColor = color }
                    }
                } else {
                    ForEach(factoryColors, id: \.name) { color in
                        Button { selectedColor = color.name } label: {
                            Label {
                                Text(color.name)
                            } icon: {
                                if let rgb = color.rgb { Image(uiImage: swatch(rgb)) }
                            }
                        }
                    }
                }
            } label: {
                menuLabel(selectedColor.isEmpty ? nil : selectedColor, disabled: false)
            }
        }
    }

    /// A dot of the paint color. Menus only show images, so it's drawn as one.
    private func swatch(_ rgb: [Int]) -> UIImage {
        let size = CGSize(width: 22, height: 22)
        return UIGraphicsImageRenderer(size: size).image { _ in
            let dot = UIBezierPath(ovalIn: CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1))
            UIColor(red: CGFloat(rgb[0]) / 255, green: CGFloat(rgb[1]) / 255, blue: CGFloat(rgb[2]) / 255, alpha: 1).setFill()
            dot.fill()
            UIColor.systemGray3.setStroke() // keeps white visible
            dot.stroke()
        }.withRenderingMode(.alwaysOriginal)
    }

    private func menuLabel(_ value: String?, placeholder: String = "Select", disabled: Bool) -> some View {
        HStack {
            Text(value ?? placeholder)
                .font(Font.custom("Quicksand", size: 14))
                .foregroundStyle(value == nil ? Color.agMutedForeground : Color.agForeground)
                .lineLimit(1)
            Spacer()
            Image(systemName: "chevron.down")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.agMutedForeground)
        }
        .padding(.horizontal, 12)
        .frame(height: 41)
        .background(disabled ? Color.agMuted.opacity(0.4) : Color.agCard)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(disabled ? Color.agBorder.opacity(0.5) : Color.agBorder, lineWidth: 1)
        )
    }

    // MARK: - Mileage

    private var mileageField: some View {
        VStack(alignment: .leading, spacing: 4) {
            fieldLabel("Current Mileage", required: true)
            inputBox {
                TextField("e.g. 47,230", text: $mileageInput)
                    .mileageCommas($mileageInput)
                    .keyboardType(.numberPad)
                    .focused($focus, equals: .mileage)
                    .accessibilityLabel("Current mileage")
            }
        }
    }

    // MARK: - Annual miles

    private func sectionDivider(_ title: String) -> some View {
        HStack(spacing: 12) {
            Rectangle().fill(Color.agBorder).frame(height: 1)
            Text(title)
                .font(.quicksand(.regular, size: 14))
                .foregroundStyle(Color.agMutedForeground)
                .fixedSize()
            Rectangle().fill(Color.agBorder).frame(height: 1)
        }
        .padding(.top, 4)
    }

    private var annualMilesOptions: some View {
        VStack(alignment: .leading, spacing: 8) {
            fieldLabel("Annual miles", required: true, font: .quicksand(.semibold, size: 14))
            ChipFlowLayout(spacing: 8, rowSpacing: 8) {
                ForEach(VehicleDatabase.annualMileageOptions) { opt in
                    let selected = selectedAnnualMileage == opt.id
                    Button {
                        selectedAnnualMileage = opt.id
                    } label: {
                        Text(opt.label)
                            .font(.quicksand(.medium, size: 13))
                            .foregroundStyle(selected ? .white : Color.agForeground)
                            .padding(.horizontal, 14)
                            .frame(height: 33)
                            .background(selected ? Color.agPrimary : Color.agCard)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .strokeBorder(selected ? Color.clear : Color.theme.borderStrong, lineWidth: 1)
                            )
                    }
                    .buttonStyle(ScaleButtonStyle())
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    // MARK: - Label helper

    private func fieldLabel(
        _ text: String, required: Bool, font: Font = .quicksand(.regular, size: 15)
    ) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text(text)
                .font(font)
                .foregroundStyle(Color.agForeground)
            if required {
                Text("*")
                    .font(.quicksand(.semibold, size: 18))
                    .foregroundStyle(Color.agPrimary)
            }
        }
        .lineLimit(1)
    }

    // MARK: - Bottom CTA

    private var bottomCTA: some View {
        Button {
            saveVehicle()
        } label: {
            Text(primaryCTA)
                .font(Font.custom("Quicksand", size: 14).weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(Color.theme.secondary)
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(ScaleButtonStyle())
        .disabled(!canSubmit)
        .opacity(canSubmit ? 1 : 0.3)
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .frame(maxWidth: .infinity)
        .background(Color.agBackground)
        .overlay(
            Rectangle()
                .strokeBorder(Color.theme.surfaceAlt, lineWidth: 0.5)
        )
    }

    // MARK: - VIN + save

    private func sanitizedVIN(_ value: String) -> String {
        let cleaned = value.uppercased().filter { $0.isLetter || $0.isNumber }
        return String(cleaned.prefix(17))
    }

    /// Lookup is triggered by the VIN field's onChange once it reaches 17 characters.
    private func setVINInput(_ value: String) {
        vinInput = sanitizedVIN(value)
    }

    private func decodeVIN() async {
        await lookupManager.decodeVIN(vinInput)
        if let result = lookupManager.vinResult {
            if String(result.year) != yearInput || result.make != selectedMake || result.model != selectedModel {
                clearFactoryColors()
            }
            yearInput = String(result.year)
            selectedMake = result.make
            selectedModel = result.model
            selectedTrim = result.trim ?? ""
            if let style = Vehicle.bodyStyle(fromNHTSA: result.bodyClass) { selectedBodyStyle = style }
            loadModels()
            loadTrims()
            loadColors()
        }
    }

    /// The VIN's engine, unless the car was changed by hand after the VIN lookup.
    private var engineFromVIN: String? { unchangedVINResult?.engine }

    private var unchangedVINResult: CarAPIService.VINDecodeResult? {
        guard vinInput.count == 17, let result = lookupManager.vinResult,
              result.year == selectedYear, result.make == selectedMake, result.model == selectedModel
        else { return nil }
        return result
    }

    private func saveVehicle() {
        let vehicle = Vehicle(
            id: UUID(),
            year: selectedYear ?? 2024,
            make: CarNameSearch.listed(selectedMake, in: makeOptions) ?? selectedMake,
            model: CarNameSearch.listed(selectedModel, in: modelOptions) ?? selectedModel,
            trim: selectedTrim.isEmpty ? nil : selectedTrim,
            mileage: mileageValue,
            color: selectedColor.isEmpty ? "Unknown" : selectedColor,
            vin: vinInput.count == 17 ? vinInput : nil,
            healthScore: 100,
            lastService: nil,
            nextService: nil,
            maintenanceCurrent: 0,
            maintenanceTotal: 0,
            usage: [],
            conditions: [],
            annualMileage: selectedAnnualMileage.isEmpty ? nil : selectedAnnualMileage,
            bodyStyle: selectedBodyStyle.isEmpty ? nil : selectedBodyStyle,
            cab: unchangedVINResult.map { $0.cab ?? "" },
            engine: engineFromVIN
        )
        appState.addVehicle(vehicle)
        if let userId = authState.currentUser?.id {
            Task { await SupabaseManager.upsertVehicle(vehicle, userId: userId) }
        }
        if onComplete != nil {
            AnalyticsService.shared.track(.onboardingVehicleAdded)
        }
        withAnimation(.easeInOut(duration: 0.35)) {
            addedVehicle = vehicle
        }
    }
}

// MARK: - Simple flow layout for chip rows

private struct ChipFlowLayout: Layout {
    var spacing: CGFloat = 8
    var rowSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        let rows = arrange(width: width, subviews: subviews)
        let height = rows.reduce(0) { $0 + $1.height } + CGFloat(max(0, rows.count - 1)) * rowSpacing
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(width: bounds.width, subviews: subviews)
        var y = bounds.minY
        for row in rows {
            var x = bounds.minX
            for item in row.items {
                item.view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(item.size))
                x += item.size.width + spacing
            }
            y += row.height + rowSpacing
        }
    }

    private struct Row {
        var items: [(view: LayoutSubview, size: CGSize)] = []
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        var x: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x + size.width > width && !current.items.isEmpty {
                rows.append(current)
                current = Row()
                x = 0
            }
            current.items.append((sub, size))
            current.height = max(current.height, size.height)
            x += size.width + spacing
        }
        if !current.items.isEmpty { rows.append(current) }
        return rows
    }
}

#Preview {
    AddVehicleFlowView()
        .environment(AppState())
        .environment(AuthState())
}
