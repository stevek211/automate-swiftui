import SwiftUI

struct MileageUpdaterSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(AuthState.self) private var authState
    @Environment(\.dismiss) private var dismiss
    @State private var mileageText = ""
    @FocusState private var mileageFocused: Bool

    private var vehicle: Vehicle? { appState.selectedVehicle ?? appState.vehicles.first }

    var body: some View {
        FormSheetScaffold(
            eyebrow: "Update mileage",
            title: vehicle?.displayName ?? "Your car",
            canSave: parsedMileage != nil,
            onClose: { dismiss() },
            onSave: save
        ) {
            if let vehicle {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .top, spacing: 16) {
                        FormSheetField(label: "Current odometer") {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(vehicle.mileage.formatted())
                                    .font(.quicksand(.regular, size: 17))
                                    .foregroundStyle(ServicePlanPalette.textSecondary)
                                    .monospacedDigit()
                                Text("mi")
                                    .font(.quicksand(.regular, size: 15))
                                    .foregroundStyle(FormSheetStyle.labelColor)
                            }
                        }

                        FormSheetField(label: "New odometer *") {
                            FormSheetTextField(
                                placeholder: MileageReminder.estimatedMileage(for: vehicle)
                                    .map { "~\($0.formatted())" } ?? "",
                                text: $mileageText,
                                suffix: "mi",
                                keyboard: .numberPad
                            )
                                .mileageCommas($mileageText)
                            .monospacedDigit()
                            .focused($mileageFocused)
                        }
                    }

                    FormSheetHint(text: lastUpdatedHint(vehicle))
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear { mileageFocused = true }
        .tracksScreen("Update Mileage")
    }

    private func lastUpdatedHint(_ vehicle: Vehicle) -> String {
        guard let when = vehicle.mileageUpdatedAgo() else {
            return "Check the number on your dashboard. Keeping it current keeps your service plan accurate."
        }
        return "Last updated \(when). Check the number on your dashboard — keeping it current keeps your service plan accurate."
    }

    private var parsedMileage: Int? {
        Int(mileageText.filter(\.isNumber))
    }

    private func save() {
        guard let mileage = parsedMileage else { return }
        appState.updateMileage(mileage)
        AnalyticsService.shared.track(.mileageUpdated(how: .typed))
        if !appState.isDemo,
           let userId = authState.currentUser?.id,
           let saved = appState.selectedVehicle {
            Task { await SupabaseManager.upsertVehicle(saved, userId: userId) }
        }
        dismiss()
    }
}

#Preview {
    MileageUpdaterSheet()
        .environment(AppState())
        .environment(AuthState())
}
