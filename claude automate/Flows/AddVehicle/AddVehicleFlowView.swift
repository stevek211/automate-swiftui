import SwiftUI
import UIKit
import Supabase

/// Adds a car in two steps: which car it is, then how far it's driven.
struct AddVehicleFlowView: View {
    @Environment(AppState.self) private var appState
    @Environment(AuthState.self) private var authState
    @Environment(\.dismiss) private var dismiss

    // Entry-point config
    var allowDismiss: Bool = true
    var title: String = "Add vehicle"
    var primaryCTA: String = "Add vehicle"
    var onComplete: (() -> Void)? = nil

    private enum Step { case vehicle, mileage }
    @State private var step: Step = .vehicle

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

    /// Waits for a VIN lookup, which would otherwise change the car after this step.
    private var canContinue: Bool {
        selectedYear != nil && !selectedMake.isEmpty && !selectedModel.isEmpty &&
        !selectedColor.isEmpty && !lookupManager.isDecodingVIN
    }

    private var canSubmit: Bool {
        canContinue && mileageValue > 0 && !selectedAnnualMileage.isEmpty
    }

    /// The VIN in the box was looked up and matched a car.
    private var vinFound: Bool {
        vinInput.count == 17 && lookupManager.vinResult != nil && !lookupManager.isDecodingVIN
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
            progress
            ZStack {
                switch step {
                case .vehicle: vehicleStep.transition(.opacity)
                case .mileage: mileageStep.transition(.opacity)
                }
            }
            footer
                .hiddenWhileKeyboardShown()
        }
        .background(Color.agBackground)
        .tracksScreen("Add Vehicle")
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

    private func go(to newStep: Step) {
        focus = nil
        withAnimation(.easeInOut(duration: 0.25)) { step = newStep }
    }

    // MARK: - Header and progress

    private var header: some View {
        Text(title)
            .font(.quicksand(.semibold, size: 18))
            .foregroundStyle(Color.agForeground)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity)
            .frame(height: 62)
            .overlay(alignment: .leading) {
                if step == .mileage {
                    Button { go(to: .vehicle) } label: {
                        Image("addvehicle-icon-back")
                            .foregroundStyle(Color.agForeground)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back")
                    .padding(.leading, 12)
                }
            }
            .overlay(alignment: .trailing) {
                if allowDismiss {
                    Button {
                        if hasAnyInput { showDiscardConfirm = true } else { dismiss() }
                    } label: {
                        Image(icon: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.agMutedForeground)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                    .padding(.trailing, 14)
                }
            }
    }

    private var hasAnyInput: Bool {
        !yearInput.isEmpty || !selectedMake.isEmpty || !selectedModel.isEmpty ||
        !selectedBodyStyle.isEmpty || !selectedColor.isEmpty ||
        !mileageInput.isEmpty || !vinInput.isEmpty
    }

    private var progress: some View {
        HStack(spacing: 8) {
            Capsule().fill(Color.agPrimary)
            Capsule().fill(step == .mileage ? Color.agPrimary : Color.agBorder)
        }
        .frame(height: 4)
        .padding(.horizontal, 22)
        .padding(.top, 4)
        .accessibilityHidden(true) // the step label says the same
    }

    private func stepTitle(_ label: String, _ title: String, spacing: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            Text(label)
                .font(.quicksand(.bold, size: 12))
                .tracking(1.2)
                .foregroundStyle(Color.agPrimary)
            Text(title)
                .font(.quicksand(.bold, size: 27))
                .foregroundStyle(Color.agForeground)
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Step 1: the car

    private var vehicleStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                stepTitle("STEP 1 OF 2", vinFound ? "Check your vehicle" : "What do you drive?", spacing: 6)
                vinCard
                    .padding(.top, 17)
                HStack(alignment: .firstTextBaseline) {
                    Text(vinFound ? "Vehicle details" : "Or enter details manually")
                        .font(.quicksand(.bold, size: 16))
                        .foregroundStyle(Color.agForeground)
                    Spacer()
                    Text("\(Text("*").foregroundStyle(Color.agPrimary)) Required")
                        .font(.quicksand(.medium, size: 15))
                        .foregroundStyle(Color.agMutedForeground)
                }
                .padding(.top, 19)
                VStack(spacing: 14) {
                    HStack(alignment: .top, spacing: 12) {
                        yearField.frame(width: 133)
                        makeField
                    }
                    modelField
                    HStack(alignment: .top, spacing: 12) {
                        trimField
                        bodyStyleField
                    }
                    colorField
                }
                .padding(.top, 17)
                Text(vinFound ? "We use this color to create your car’s image." : "We use this color for your car’s image.")
                    .font(.quicksand(.medium, size: 14))
                    .foregroundStyle(Color.agMutedForeground)
                    .padding(.leading, 1)
                    .padding(.top, 9)
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 23)
        }
    }

    private var vinCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(lookupManager.isDecodingVIN ? "Looking up your VIN…" : vinFound ? "Vehicle found" : "Autofill with your VIN")
                .font(.quicksand(.bold, size: 17))
                .foregroundStyle(Color.agPrimary)
                .padding(.leading, 1)
            Text(vinFound
                 ? "Check the details below and select your color."
                 : "Enter your car’s 17-character VIN to fill in the model, trim and other specs.")
                .font(.quicksand(.medium, size: 14))
                .foregroundStyle(Color.agForeground)
                .lineLimit(2, reservesSpace: true) // so the card keeps its height
                .padding(.leading, 1)
                .padding(.top, 5)
            vinBox
                .padding(.top, 7)
            Group {
                if let error = lookupManager.vinError, vinInput.count == 17 {
                    Text(error).foregroundStyle(Color.agDestructive)
                } else {
                    Text("Find it on your registration or dashboard.").foregroundStyle(Color.agMutedForeground)
                }
            }
            .font(.quicksand(.medium, size: 13))
            .padding(.leading, 1)
            .padding(.top, 6)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.agMuted, in: .rect(cornerRadius: 18))
    }

    private var vinBox: some View {
        HStack(spacing: 8) {
            if lookupManager.isDecodingVIN || vinFound {
                Text(String(repeating: "•", count: 13) + vinInput.suffix(4))
                    .font(.quicksand(.regular, size: 16))
                    .foregroundStyle(Color.agForeground)
                    .accessibilityLabel("VIN ending in \(String(vinInput.suffix(4)))")
                Spacer()
                if vinFound {
                    Button("Change", action: changeVIN)
                        .buttonStyle(.plain)
                        .accessibilityLabel("Change VIN")
                } else {
                    Text("17 / 17")
                }
            } else {
                // Standard TextField so the system edit menu (Copy / Paste), Cmd+V and
                // simulator pasteboard sync all work. Pasted text is cleaned below:
                // spaces/dashes dropped, uppercased, capped at 17.
                TextField("VIN", text: $vinInput, prompt: placeholder("Enter VIN"))
                    .font(.quicksand(.regular, size: 16))
                    .foregroundStyle(Color.agForeground)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .submitLabel(.done)
                    .focused($focus, equals: .vin)
                if !vinInput.isEmpty {
                    Text("\(vinInput.count) / 17")
                }
            }
        }
        .font(.quicksand(.semibold, size: 14))
        .foregroundStyle(Color.agPrimary)
        .padding(.leading, 15)
        .padding(.trailing, 24)
        .frame(height: 46)
        .fieldBox()
        .onTapGesture { if !lookupManager.isDecodingVIN && !vinFound { focus = .vin } }
        .onChange(of: vinInput) { oldValue, newValue in
            let capped = sanitizedVIN(newValue)
            if capped != vinInput { vinInput = capped }
            if capped.count == 17, sanitizedVIN(oldValue) != capped {
                Task { await decodeVIN() }
            }
        }
    }

    /// Empties the VIN box for another one. The car's details stay until a new VIN replaces them.
    private func changeVIN() {
        lookupManager.vinResult = nil
        vinInput = ""
        focus = .vin
    }

    // MARK: - Year / Make / Model

    private var yearField: some View {
        labeled("Year", required: true) {
            Menu {
                ForEach(VehicleDatabase.years, id: \.self) { year in
                    Button(String(year)) { chooseYear(year) }
                }
            } label: {
                menuLabel(yearInput, placeholder: "Year")
            }
            .menuOrder(.fixed) // newest first, even if the menu opens upward
            .accessibilityLabel("Year")
            .accessibilityValue(yearInput.isEmpty ? "Not selected" : yearInput)
            if !yearInput.isEmpty, selectedYear == nil,
               let first = VehicleDatabase.years.min(), let last = VehicleDatabase.years.max() {
                Text(verbatim: "Choose a year from \(first) to \(last)")
                    .font(.quicksand(.medium, size: 13))
                    .foregroundStyle(Color.agMutedForeground)
            }
        }
    }

    private var makeField: some View {
        nameMenu(.make, value: selectedMake, options: makeOptions,
                 isLoading: lookupManager.isLoadingMakes, choose: chooseMake)
    }

    private var modelField: some View {
        nameMenu(.model, value: selectedModel, options: modelOptions,
                 isLoading: lookupManager.isLoadingModels, choose: chooseModel)
    }

    /// The same menu as Year. Its first row opens a searchable list, for long lists and cars that aren't on them.
    private func nameMenu(
        _ list: CarList, value: String, options: [String], isLoading: Bool, choose: @escaping (String) -> Void
    ) -> some View {
        labeled(list.rawValue, required: true) {
            Menu {
                if list == .model && selectedMake.isEmpty {
                    Text("Choose a make first")
                } else {
                    Button("Search or type…", icon: "magnifyingglass") {
                        focus = nil
                        openList = list
                    }
                    if isLoading {
                        Label("Loading…", icon: "clock").disabled(true)
                    } else {
                        ForEach(options, id: \.self) { name in
                            Button(name) { choose(name) }
                        }
                    }
                }
            } label: {
                menuLabel(value, placeholder: "Select \(list.rawValue.lowercased())")
            }
            .menuOrder(.fixed) // search row stays on top, even if the menu opens upward
            .accessibilityLabel(list.rawValue)
            .accessibilityValue(value.isEmpty ? "Not selected" : value)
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

    // MARK: - Trim / Body style / Color

    private var trimField: some View {
        labeled("Trim") {
            let trims = lookupManager.trims.isEmpty
                ? VehicleDatabase.trimsFor(make: selectedMake, model: selectedModel)
                : lookupManager.trims
            Menu {
                if selectedModel.isEmpty {
                    Text("Choose a model first")
                } else if lookupManager.isLoadingTrims {
                    Label("Loading…", icon: "clock").disabled(true)
                } else {
                    Button("Skip") { selectedTrim = "" }
                    ForEach(trims, id: \.self) { trim in
                        Button(trim) { selectedTrim = trim }
                    }
                }
            } label: {
                menuLabel(selectedTrim, placeholder: "Select trim")
            }
            .accessibilityLabel("Trim")
            .accessibilityValue(selectedTrim.isEmpty ? "Not selected" : selectedTrim)
        }
    }

    private var bodyStyleField: some View {
        labeled("Body style") {
            Menu {
                Button("Skip") { selectedBodyStyle = "" }
                ForEach(Vehicle.bodyStyleOptions, id: \.self) { style in
                    Button(style) { selectedBodyStyle = style }
                }
            } label: {
                menuLabel(selectedBodyStyle, placeholder: "Select style")
            }
            .accessibilityLabel("Body style")
            .accessibilityValue(selectedBodyStyle.isEmpty ? "Not selected" : selectedBodyStyle)
        }
    }

    private var colorField: some View {
        labeled("Color", required: true) {
            Menu {
                ForEach(factoryColors.isEmpty ? VehicleDatabase.colorOptions : factoryColors.map(\.name), id: \.self) { name in
                    Button { selectedColor = name } label: {
                        Label {
                            Text(name)
                        } icon: {
                            if let rgb = paint(name) { Image(uiImage: swatch(rgb)) }
                        }
                    }
                }
            } label: {
                menuLabel(selectedColor, placeholder: "Select color", dot: paint(selectedColor))
            }
            .accessibilityLabel("Color")
            .accessibilityValue(selectedColor.isEmpty ? "Not selected" : selectedColor)
        }
    }

    /// Red, green and blue for a factory or basic color, if known.
    private func paint(_ name: String) -> [Int]? {
        lookupManager.colors.first { $0.name == name }?.rgb ?? VehicleDatabase.basicColorRGB[name]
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

    // MARK: - Step 2: mileage

    private var mileageStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                stepTitle("STEP 2 OF 2", "How far do you drive?", spacing: 8)
                vehicleCard
                    .padding(.top, 17)
                mileageField
                    .padding(.top, 26)
                Text("How many miles do you drive a year?")
                    .font(.quicksand(.bold, size: 17))
                    .foregroundStyle(Color.agForeground)
                    .padding(.top, 29)
                Text("An estimate helps us time your reminders.")
                    .font(.quicksand(.medium, size: 14))
                    .foregroundStyle(Color.agMutedForeground)
                    .padding(.top, 7)
                annualMilesOptions
                    .padding(.top, 21)
            }
            .padding(.horizontal, 22)
            .padding(.top, 26)
            .padding(.bottom, 24)
        }
    }

    private var vehicleCard: some View {
        Button { go(to: .vehicle) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(yearInput) \(selectedMake) · \(selectedColor)")
                        .font(.quicksand(.medium, size: 14))
                        .foregroundStyle(Color.agMutedForeground)
                    Text(selectedModel)
                        .font(.quicksand(.bold, size: 20))
                        .foregroundStyle(Color.agForeground)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Text("Edit")
                    .font(.quicksand(.bold, size: 15))
                    .foregroundStyle(Color.agPrimary)
            }
            .padding(.leading, 18)
            .padding(.trailing, 20)
            .frame(height: 88)
            .background(Color.agMuted, in: .rect(cornerRadius: 19))
            .contentShape(.rect(cornerRadius: 19))
        }
        .buttonStyle(ScaleButtonStyle())
    }

    private var mileageField: some View {
        labeled("Current mileage") {
            HStack(spacing: 8) {
                TextField("Current mileage", text: $mileageInput, prompt: placeholder("Enter odometer reading"))
                    .font(.quicksand(mileageInput.isEmpty ? .regular : .semibold, size: 16))
                    .foregroundStyle(Color.agForeground)
                    .mileageCommas($mileageInput)
                    .keyboardType(.numberPad)
                    .focused($focus, equals: .mileage)
                    .accessibilityLabel("Current mileage")
                Text("mi")
                    .font(.quicksand(.semibold, size: 15))
                    .foregroundStyle(Color.agMutedForeground)
            }
            .padding(.leading, 15)
            .padding(.trailing, 21)
            .frame(height: 53)
            .fieldBox()
            .onTapGesture { focus = .mileage }
        }
    }

    private var annualMilesOptions: some View {
        VStack(spacing: 0) {
            ForEach(VehicleDatabase.annualMileageOptions) { option in
                let selected = selectedAnnualMileage == option.id
                Button {
                    selectedAnnualMileage = option.id
                } label: {
                    HStack {
                        Text("\(option.label) mi")
                            .font(.quicksand(selected ? .bold : .medium, size: 16))
                            .foregroundStyle(selected ? Color.agPrimary : Color.agForeground)
                        Spacer()
                        Circle()
                            .strokeBorder(selected ? Color.agPrimary : Color(hex: "ADAFB0"), lineWidth: 1.6)
                            .frame(width: 21, height: 21)
                            .overlay {
                                if selected { Circle().fill(Color.agPrimary).frame(width: 11, height: 11) }
                            }
                    }
                    .padding(.horizontal, 17)
                    .frame(height: 56)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .overlay(alignment: .top) {
                    if option.id != VehicleDatabase.annualMileageOptions.first?.id {
                        Rectangle().fill(Color.agBorder).frame(height: 1).padding(.horizontal, 16)
                    }
                }
            }
        }
        .fieldBox(cornerRadius: 19)
    }

    // MARK: - Shared pieces

    private func labeled(
        _ label: String, required: Bool = false, @ViewBuilder content: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Group {
                if required {
                    Text("\(label) \(Text("*").foregroundStyle(Color.agPrimary))")
                } else {
                    Text(label)
                }
            }
            .font(.quicksand(.semibold, size: 14))
            .foregroundStyle(Color.agForeground)
            .padding(.leading, 1)
            .accessibilityHidden(true) // the field itself says its name
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func placeholder(_ text: String) -> Text {
        Text(text).foregroundStyle(Color.agMutedForeground)
    }

    private func menuLabel(_ value: String, placeholder: String, dot: [Int]? = nil) -> some View {
        HStack(spacing: 11) {
            if let dot { Image(uiImage: swatch(dot)) }
            Text(value.isEmpty ? placeholder : value)
                .font(.quicksand(value.isEmpty ? .regular : .semibold, size: 16))
                .foregroundStyle(value.isEmpty ? Color.agMutedForeground : Color.agForeground)
                .lineLimit(1)
            Spacer(minLength: 0)
            Image("addvehicle-icon-chevron")
                .foregroundStyle(Color.agMutedForeground)
        }
        .padding(.leading, 15)
        .padding(.trailing, 18)
        .frame(height: 53)
        .fieldBox()
    }

    // MARK: - Footer

    private var footer: some View {
        let enabled = step == .vehicle ? canContinue : canSubmit
        return Button {
            if step == .vehicle { go(to: .mileage) } else { saveVehicle() }
        } label: {
            Text(step == .vehicle ? "Continue" : primaryCTA)
                .font(.quicksand(.bold, size: 17))
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .overlay(alignment: .trailing) {
                    if step == .vehicle { Image("addvehicle-icon-arrow").padding(.trailing, 23) }
                }
                .foregroundStyle(enabled ? .white : Color.agMutedForeground)
                .background(enabled ? Color.theme.secondary : Color.agMuted, in: .rect(cornerRadius: 16))
        }
        .buttonStyle(ScaleButtonStyle())
        .disabled(!enabled)
        .padding(.horizontal, 22)
        .padding(.top, 15)
        .background(Color.agBackground)
        .overlay(alignment: .top) { Rectangle().fill(Color.agBorder).frame(height: 1) }
    }

    // MARK: - VIN + save

    private func sanitizedVIN(_ value: String) -> String {
        let cleaned = value.uppercased().filter { $0.isLetter || $0.isNumber }
        return String(cleaned.prefix(17))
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
        AnalyticsService.shared.track(.vehicleAdded(
            vehicle, usedVIN: unchangedVINResult != nil, isOnboarding: onComplete != nil, count: appState.vehicles.count
        ))
        withAnimation(.easeInOut(duration: 0.35)) {
            addedVehicle = vehicle
        }
    }
}

private extension View {
    /// The white, outlined box every field on this form sits in.
    func fieldBox(cornerRadius: CGFloat = 15) -> some View {
        background(Color.agCard, in: .rect(cornerRadius: cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(Color.agBorder, lineWidth: 1))
            .contentShape(.rect(cornerRadius: cornerRadius))
    }
}

#Preview {
    AddVehicleFlowView()
        .environment(AppState())
        .environment(AuthState())
}
