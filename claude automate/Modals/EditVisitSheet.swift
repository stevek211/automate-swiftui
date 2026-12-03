import SwiftUI

/// Edit a saved service visit from the vehicle's Costs section: change the
/// visit's date, change each service's cost, remove services, or delete the
/// whole visit.
///
/// Changes stay in a local draft until Save, so closing the sheet (or
/// cancelling the delete prompt) leaves the saved visit as it was.
struct EditVisitSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let visit: ServiceVisit

    /// The services still in the visit, in display order.
    @State private var services: [ServiceLog]
    /// Cost text per service id, prefilled from the saved costs.
    @State private var costTexts: [UUID: String]
    /// The visit date; on Save it applies to every service in the visit.
    @State private var date: Date
    @State private var showDatePicker = false
    @State private var showDeleteConfirm = false
    @FocusState private var focusedCost: UUID?

    init(visit: ServiceVisit) {
        self.visit = visit
        _services = State(initialValue: visit.services)
        _date = State(initialValue: visit.date)
        _costTexts = State(initialValue: Dictionary(
            uniqueKeysWithValues: visit.services.map { ($0.id, Self.editableText(for: $0.cost)) }
        ))
    }

    var body: some View {
        FormSheetScaffold(
            eyebrow: "Edit visit",
            title: visit.shop,
            saveTitle: "Save changes",
            canSave: canSave,
            onClose: { dismiss() },
            onSave: save
        ) {
            VStack(alignment: .leading, spacing: 20) {
                dateSection

                servicesSection
                totalRow
                deleteVisitButton
            }
        }
        .presentationDetents([.large])
        .alert("Delete this visit?", isPresented: $showDeleteConfirm) {
            Button("Delete visit", role: .destructive, action: deleteVisit)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(deleteMessage)
        }
    }

    // MARK: - Sections

    private var dateSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("DATE")
                .font(.quicksand(.medium, size: 14))
                .tracking(1.80)
                .foregroundStyle(FormSheetStyle.labelColor)

            HStack(spacing: 12) {
                Button {
                    focusedCost = nil
                    withAnimation(.easeInOut(duration: 0.2)) { showDatePicker.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Text(date.formatted(.dateTime.month(.abbreviated).day().year()))
                            .font(.quicksand(.regular, size: 16))
                            .foregroundStyle(ServicePlanPalette.textPrimary)
                            .padding(.bottom, 4)
                            .overlay(alignment: .bottom) {
                                Rectangle()
                                    .fill(FormSheetStyle.underline)
                                    .frame(height: 0.75)
                            }
                        Image("logservice-icon-calendar")
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Date, \(date.formatted(date: .long, time: .omitted))")
                .accessibilityHint("Opens a calendar to change the visit date")

                Spacer()

                Text("\(visit.mileage.formatted()) mi")
                    .font(.quicksand(.regular, size: 14))
                    .foregroundStyle(FormSheetStyle.labelColor)
            }

            if showDatePicker {
                DatePicker("", selection: $date, in: ...Date(), displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .tint(ServicePlanPalette.teal)
                    .onChange(of: date) { _, _ in
                        withAnimation(.easeInOut(duration: 0.2)) { showDatePicker = false }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var servicesSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("SERVICES")
                .font(.quicksand(.medium, size: 14))
                .tracking(1.80)
                .foregroundStyle(FormSheetStyle.labelColor)

            if services.isEmpty {
                FormSheetHint(text: "No services left. To remove this visit, use Delete visit below.")
                    .padding(.vertical, 8)
            } else {
                ForEach(services) { service in
                    serviceRow(service)
                }
            }
        }
    }

    private func serviceRow(_ service: ServiceLog) -> some View {
        HStack(spacing: 12) {
            Text(service.name)
                .font(.quicksand(.regular, size: 16))
                .foregroundStyle(ServicePlanPalette.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)

            costField(for: service.id)

            Button {
                withAnimation(.snappy(duration: 0.2)) { remove(service) }
            } label: {
                Image(systemName: "minus.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(ServicePlanPalette.textMuted)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(service.name)")
        }
        .frame(minHeight: 48)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(FormSheetStyle.underline)
                .frame(height: 0.75)
        }
    }

    private func costField(for id: UUID) -> some View {
        let text = Binding(
            get: { costTexts[id] ?? "" },
            set: { costTexts[id] = formattedCostInput($0) }
        )
        let hasValue = !(costTexts[id] ?? "").isEmpty
        return HStack(spacing: 2) {
            Spacer(minLength: 0)
            Text("$")
                .font(.quicksand(.regular, size: 16))
                .foregroundStyle(hasValue ? ServicePlanPalette.textPrimary : FormSheetStyle.labelColor)
            TextField("", text: text, prompt: Text("0.00").foregroundStyle(FormSheetStyle.labelColor))
                .font(.quicksand(.regular, size: 16))
                .foregroundStyle(ServicePlanPalette.textPrimary)
                .keyboardType(.decimalPad)
                .monospacedDigit()
                .focused($focusedCost, equals: id)
                .fixedSize()
        }
        .frame(width: 96)
        // The whole slot opens the keyboard, not just the digits.
        .contentShape(Rectangle())
        .onTapGesture { focusedCost = id }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Cost")
    }

    private var totalRow: some View {
        HStack {
            Text("TOTAL")
                .font(.quicksand(.medium, size: 14))
                .tracking(1.80)
                .foregroundStyle(FormSheetStyle.labelColor)
            Spacer()
            Text(VehicleCostPanel.currency(total))
                .font(.quicksand(.bold, size: 18))
                .foregroundStyle(ServicePlanPalette.textPrimary)
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.snappy, value: total)
        }
        .accessibilityElement(children: .combine)
    }

    private var deleteVisitButton: some View {
        Button {
            focusedCost = nil
            showDeleteConfirm = true
        } label: {
            Text("Delete visit")
                .font(.quicksand(.semibold, size: 15))
                .foregroundStyle(Color.agDestructive)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.agDestructive.opacity(0.35), lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }

    // MARK: - State

    private func cost(for id: UUID) -> Double {
        parsedCostInput(costTexts[id] ?? "") ?? 0
    }

    private var total: Double {
        services.reduce(0) { $0 + cost(for: $1.id) }
    }

    private var removedIds: Set<UUID> {
        Set(visit.services.map(\.id)).subtracting(services.map(\.id))
    }

    private var dateChanged: Bool {
        !Calendar.current.isDate(date, inSameDayAs: visit.date)
    }

    private var hasChanges: Bool {
        dateChanged
            || !removedIds.isEmpty
            || services.contains { abs(cost(for: $0.id) - $0.cost) > 0.001 }
    }

    /// A visit needs at least one service; removing them all is a delete.
    private var canSave: Bool { !services.isEmpty && hasChanges }

    private var deleteMessage: String {
        let count = visit.services.count
        let noun = count == 1 ? "service" : "services"
        return "This removes \(count) \(noun) and \(VehicleCostPanel.currency(visit.total)) from your costs. This can't be undone."
    }

    // MARK: - Actions

    private func remove(_ service: ServiceLog) {
        if focusedCost == service.id { focusedCost = nil }
        services.removeAll { $0.id == service.id }
    }

    private func save() {
        guard canSave else { return }
        let updated = services.map { service -> ServiceLog in
            var log = service
            log.cost = cost(for: service.id)
            if dateChanged { log.date = date }
            return log
        }
        appState.updateServiceLogs(updated, removing: removedIds)
        dismiss()
    }

    private func deleteVisit() {
        appState.deleteServiceLogs(ids: Set(visit.services.map(\.id)))
        dismiss()
    }

    /// Prefill text for a saved cost: "80", "1,250", "85.50"; empty for $0.
    private static func editableText(for cost: Double) -> String {
        guard cost > 0 else { return "" }
        let isWhole = cost.rounded() == cost
        return cost.formatted(.number.precision(.fractionLength(isWhole ? 0 : 2)))
    }
}
