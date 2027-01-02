import SwiftUI

/// Asks when a service was last done, for one we have no record of or only a rough answer about.
struct LastDoneSheet: View {
    let item: MaintenanceItem
    let vehicle: Vehicle

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var mileageText = ""
    @State private var choice: Choice?

    private enum Choice: String, CaseIterable, Identifiable {
        case months6 = "In the last 6 months"
        case year1 = "6–12 months ago"
        case years2 = "1–2 years ago"
        case longer = "More than 2 years ago"
        case never = "It hasn't been done"

        var id: String { rawValue }

        var monthsAgo: Int {
            switch self {
            case .months6: return 3
            case .year1: return 9
            case .years2: return 18
            case .longer: return 30
            case .never: return 0
            }
        }
    }

    private var typedMileage: Int? {
        Int(mileageText.filter(\.isNumber)).flatMap { $0 > 0 ? $0 : nil }
    }

    /// A past service can't be at more miles than the car has now.
    private var isTooHigh: Bool { (typedMileage ?? 0) > vehicle.mileage }

    var body: some View {
        FormSheetScaffold(
            eyebrow: "Last done",
            title: item.name,
            canSave: !isTooHigh && (typedMileage != nil || choice != nil),
            onClose: { dismiss() },
            onSave: save
        ) {
            VStack(alignment: .leading, spacing: 20) {
                FormSheetField(label: "Mileage when it was done") {
                    FormSheetTextField(
                        placeholder: "e.g. \(max(0, vehicle.mileage - 3_000).formatted())",
                        text: $mileageText, suffix: "mi", keyboard: .numberPad
                    )
                    .mileageCommas($mileageText)
                    .monospacedDigit()
                }

                if isTooHigh {
                    Text("That's more than your car's current \(vehicle.mileage.formatted()) miles.")
                        .font(.quicksand(.medium, size: 13))
                        .foregroundStyle(Color.agDestructive)
                } else {
                    FormSheetHint(text: "Check your receipt or the sticker on your windshield. If you don't have the mileage, pick the closest time.")
                }

                VStack(spacing: 0) {
                    ForEach(Choice.allCases) { option in
                        Button {
                            choice = option
                            mileageText = ""
                            dismissKeyboard()
                        } label: {
                            HStack {
                                Text(option.rawValue)
                                    .font(.quicksand(.medium, size: 15))
                                    .foregroundStyle(ServicePlanPalette.textPrimary)
                                Spacer()
                                if choice == option {
                                    Image(icon: "checkmark")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(Color.agPrimary)
                                }
                            }
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(choice == option ? .isSelected : [])
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(ServicePlanPalette.borderLight).frame(height: 0.75)
                        }
                    }
                }
            }
        }
        .onChange(of: mileageText) { _, text in
            if !text.isEmpty { choice = nil }
        }
    }

    private func save() {
        let milesPerYear = max(1, MileageReminder.annualMiles(for: vehicle))
        let mileage: Int, monthsAgo: Int, note: String
        if let typedMileage {
            mileage = typedMileage
            monthsAgo = (vehicle.mileage - typedMileage) * 12 / milesPerYear
            note = ServiceLog.exactAnswerNote
        } else if let choice {
            mileage = choice == .never ? 0 : max(0, vehicle.mileage - milesPerYear * choice.monthsAgo / 12)
            monthsAgo = choice.monthsAgo
            note = choice == .never ? ServiceLog.neverDoneNote : ServiceLog.roughAnswerNote
        } else { return }

        appState.storeAnswer(ServiceLog(
            id: UUID(), vehicleId: vehicle.id, name: "[Baseline] \(item.historyName ?? item.name)",
            date: Calendar.current.date(byAdding: .month, value: -monthsAgo, to: .now) ?? .now,
            mileage: mileage, cost: 0, shop: ServiceLog.baselineShop, notes: note,
            category: ServiceCategory.fromPlanCategory(item.category) ?? .inferred(from: item.name)
        ))
        // A typed mileage wins over a picked answer, as above.
        let answer = typedMileage == nil ? choice?.rawValue : nil
        AnalyticsService.shared.track(.lastDoneAnswered(category: item.category, answer: answer ?? "exact mileage"))
        dismiss()
    }
}
